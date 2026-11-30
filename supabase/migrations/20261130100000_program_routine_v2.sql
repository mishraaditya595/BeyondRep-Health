-- ADR-0019: programs are stored as an ordered routine (payload v2, `order`
-- instead of seven weekday `days`). No secrets.
-- A v1 upsert (current builds) is still validated as v1, converted and stored
-- as v2; reads return v2 only. Stored v1 rows are converted once below.

-- One explicit transaction (the Supabase CLI does not wrap a migration in
-- one, and LOCK TABLE needs it). Block concurrent program writes while the
-- functions are replaced and the stored rows are converted, so no v1 row
-- can appear between the two steps.
begin;
lock table public.program_records in share row exclusive mode;

-- Shared workouts rules (identical to v1's), so the two validators cannot drift.
create function northstar_private.validate_program_workouts(p_workouts jsonb)
returns void language plpgsql set search_path = ''
as $validate$
declare
 v_w jsonb;
 v_r jsonb;
 v_x jsonb;
 v_m jsonb;
 v_workout_ids text[] := array[]::text[];
 v_row_ids text[] := array[]::text[];
 v_allowed_workout text[] := array['workout_id','name','description','exercises'];
 v_allowed_row text[] := array['row_id','position','target_sets','target_reps_min',
   'target_reps_max','target_duration_seconds','rest_seconds','notes','exercise'];
 v_allowed_exercise text[] := array['exercise_id','name','muscle_group','equipment',
   'movement_category','input_mode','primary_muscles','secondary_muscles','is_built_in'];
begin
 if p_workouts is null or pg_catalog.jsonb_typeof(p_workouts) <> 'array'
    or pg_catalog.jsonb_array_length(p_workouts) not between 0 and 30 then
   raise exception 'invalid program values' using errcode = '22023';
 end if;

 for v_w in select value from pg_catalog.jsonb_array_elements(p_workouts) loop
   if pg_catalog.jsonb_typeof(v_w) <> 'object'
      or not (v_w ?& v_allowed_workout)
      or exists(select 1 from pg_catalog.jsonb_object_keys(v_w) k
                where k <> all(v_allowed_workout)) then
     raise exception 'missing or unsupported workout fields' using errcode = '22023';
   end if;
   if pg_catalog.jsonb_typeof(v_w->'workout_id') <> 'string'
      or pg_catalog.jsonb_typeof(v_w->'name') <> 'string'
      or pg_catalog.length(v_w->>'name') not between 1 and 100
      or pg_catalog.jsonb_typeof(v_w->'description') <> 'string'
      or pg_catalog.length(v_w->>'description') > 1000
      or pg_catalog.jsonb_typeof(v_w->'exercises') <> 'array'
      or pg_catalog.jsonb_array_length(v_w->'exercises') not between 1 and 100
   then
     raise exception 'invalid workout values' using errcode = '22023';
   end if;
   if (v_w->>'workout_id') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
     raise exception 'invalid workout id' using errcode = '22023';
   end if;
   perform (v_w->>'workout_id')::uuid;
   if pg_catalog.lower(v_w->>'workout_id') = any (v_workout_ids) then
     raise exception 'duplicate workout ID' using errcode = '22023';
   end if;
   v_workout_ids := pg_catalog.array_append(v_workout_ids, pg_catalog.lower(v_w->>'workout_id'));

   for v_r in select value from pg_catalog.jsonb_array_elements(v_w->'exercises') loop
     if pg_catalog.jsonb_typeof(v_r) <> 'object'
        or not (v_r ?& v_allowed_row)
        or exists(select 1 from pg_catalog.jsonb_object_keys(v_r) k
                  where k <> all(v_allowed_row)) then
       raise exception 'missing or unsupported exercise row fields' using errcode = '22023';
     end if;
     if pg_catalog.jsonb_typeof(v_r->'row_id') <> 'string'
        or pg_catalog.jsonb_typeof(v_r->'position') <> 'number'
        or (v_r->>'position') !~ '^[0-9]{1,5}$'
        or (v_r->>'position')::integer > 10000
        or pg_catalog.jsonb_typeof(v_r->'target_sets') <> 'number'
        or (v_r->>'target_sets') !~ '^[0-9]{1,2}$'
        or (v_r->>'target_sets')::integer not between 1 and 30
        or pg_catalog.jsonb_typeof(v_r->'notes') <> 'string'
        or pg_catalog.length(v_r->>'notes') > 1000
        or pg_catalog.jsonb_typeof(v_r->'exercise') <> 'object'
     then
       raise exception 'invalid exercise row values' using errcode = '22023';
     end if;
     if (v_r->>'row_id') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
       raise exception 'invalid row id' using errcode = '22023';
     end if;
     perform (v_r->>'row_id')::uuid;
     if pg_catalog.lower(v_r->>'row_id') = any (v_row_ids) then
       raise exception 'duplicate row ID' using errcode = '22023';
     end if;
     v_row_ids := pg_catalog.array_append(v_row_ids, pg_catalog.lower(v_r->>'row_id'));

     -- Nullable bounded integers: present as number or null.
     if (pg_catalog.jsonb_typeof(v_r->'target_reps_min') not in ('number','null')
         or (pg_catalog.jsonb_typeof(v_r->'target_reps_min') = 'number'
             and ((v_r->>'target_reps_min') !~ '^[0-9]{1,5}$'
                  or (v_r->>'target_reps_min')::integer not between 1 and 1000)))
        or (pg_catalog.jsonb_typeof(v_r->'target_reps_max') not in ('number','null')
         or (pg_catalog.jsonb_typeof(v_r->'target_reps_max') = 'number'
             and ((v_r->>'target_reps_max') !~ '^[0-9]{1,5}$'
                  or (v_r->>'target_reps_max')::integer not between 1 and 1000)))
        or (pg_catalog.jsonb_typeof(v_r->'target_duration_seconds') not in ('number','null')
         or (pg_catalog.jsonb_typeof(v_r->'target_duration_seconds') = 'number'
             and ((v_r->>'target_duration_seconds') !~ '^[0-9]{1,5}$'
                  or (v_r->>'target_duration_seconds')::integer not between 1 and 3600)))
        or (pg_catalog.jsonb_typeof(v_r->'rest_seconds') not in ('number','null')
         or (pg_catalog.jsonb_typeof(v_r->'rest_seconds') = 'number'
             and ((v_r->>'rest_seconds') !~ '^[0-9]{1,5}$'
                  or (v_r->>'rest_seconds')::integer > 3600)))
     then
       raise exception 'invalid prescription values' using errcode = '22023';
     end if;
     if pg_catalog.jsonb_typeof(v_r->'target_reps_min') = 'number'
        and pg_catalog.jsonb_typeof(v_r->'target_reps_max') = 'number'
        and (v_r->>'target_reps_max')::integer < (v_r->>'target_reps_min')::integer then
       raise exception 'reps maximum below minimum' using errcode = '22023';
     end if;
     if pg_catalog.jsonb_typeof(v_r->'target_duration_seconds') = 'number'
        and (pg_catalog.jsonb_typeof(v_r->'target_reps_min') = 'number'
             or pg_catalog.jsonb_typeof(v_r->'target_reps_max') = 'number') then
       raise exception 'row has both reps and duration' using errcode = '22023';
     end if;

     v_x := v_r->'exercise';
     if not (v_x ?& v_allowed_exercise)
        or exists(select 1 from pg_catalog.jsonb_object_keys(v_x) k
                  where k <> all(v_allowed_exercise)) then
       raise exception 'missing or unsupported exercise snapshot fields' using errcode = '22023';
     end if;
     if pg_catalog.jsonb_typeof(v_x->'exercise_id') <> 'string'
        or pg_catalog.length(v_x->>'exercise_id') not between 1 and 128
        or pg_catalog.jsonb_typeof(v_x->'name') <> 'string'
        or pg_catalog.length(v_x->>'name') not between 1 and 100
        or pg_catalog.jsonb_typeof(v_x->'muscle_group') <> 'string'
        or pg_catalog.length(v_x->>'muscle_group') > 64
        or pg_catalog.jsonb_typeof(v_x->'equipment') <> 'string'
        or pg_catalog.length(v_x->>'equipment') > 64
        or pg_catalog.jsonb_typeof(v_x->'movement_category') <> 'string'
        or pg_catalog.length(v_x->>'movement_category') > 64
        or pg_catalog.jsonb_typeof(v_x->'input_mode') <> 'string'
        or v_x->>'input_mode' not in ('reps_load','duration')
        or pg_catalog.jsonb_typeof(v_x->'is_built_in') <> 'boolean'
        or pg_catalog.jsonb_typeof(v_x->'primary_muscles') <> 'array'
        or pg_catalog.jsonb_array_length(v_x->'primary_muscles') > 12
        or pg_catalog.jsonb_typeof(v_x->'secondary_muscles') <> 'array'
        or pg_catalog.jsonb_array_length(v_x->'secondary_muscles') > 12
     then
       raise exception 'invalid exercise snapshot values' using errcode = '22023';
     end if;
     for v_m in select value from pg_catalog.jsonb_array_elements(
          (v_x->'primary_muscles') || (v_x->'secondary_muscles')) loop
       if pg_catalog.jsonb_typeof(v_m) <> 'string'
          or pg_catalog.length(v_m #>> '{}') > 64 then
         raise exception 'invalid muscle value' using errcode = '22023';
       end if;
     end loop;
   end loop;
 end loop;
exception
 when invalid_text_representation or numeric_value_out_of_range
      or invalid_datetime_format or datetime_field_overflow
 then
   raise exception 'invalid numeric or UUID value' using errcode = '22023';
end;
$validate$;
revoke all on function northstar_private.validate_program_workouts(jsonb)
 from public, anon, authenticated;

-- v1 validator: unchanged behaviour, now calling the shared workouts rules.
create or replace function northstar_private.validate_program_v1(p_payload jsonb)
returns void language plpgsql set search_path = ''
as $validate$
declare
 v_day jsonb;
 v_workout_ids text[];
 v_day_idx integer[] := array[]::integer[];
 v_allowed_program text[] := array['schema_version','program_id','name','description',
   'source_id','source_release','first_day_weekday','days','workouts'];
 v_allowed_day text[] := array['day_index','workout_id'];
begin
 if p_payload is null or pg_catalog.jsonb_typeof(p_payload) <> 'object' then
   raise exception 'invalid program object' using errcode = '22023';
 end if;
 if pg_catalog.octet_length(p_payload::text) > 524288 then
   raise exception 'program payload exceeds 512 KiB' using errcode = '22023';
 end if;
 if not (p_payload ?& v_allowed_program)
    or exists(select 1 from pg_catalog.jsonb_object_keys(p_payload) k
              where k <> all(v_allowed_program)) then
   raise exception 'missing or unsupported program fields' using errcode = '22023';
 end if;
 if pg_catalog.jsonb_typeof(p_payload->'schema_version') <> 'number'
    or p_payload->'schema_version' <> '1'::jsonb
    or pg_catalog.jsonb_typeof(p_payload->'program_id') <> 'string'
    or pg_catalog.jsonb_typeof(p_payload->'name') <> 'string'
    or pg_catalog.length(p_payload->>'name') not between 1 and 100
    or pg_catalog.jsonb_typeof(p_payload->'description') <> 'string'
    or pg_catalog.length(p_payload->>'description') > 1000
    or pg_catalog.jsonb_typeof(p_payload->'source_id') <> 'string'
    or pg_catalog.length(p_payload->>'source_id') not between 1 and 100
    or pg_catalog.jsonb_typeof(p_payload->'source_release') <> 'number'
    or (p_payload->>'source_release') !~ '^[0-9]{1,6}$'
    or (p_payload->>'source_release')::integer > 100000
    or pg_catalog.jsonb_typeof(p_payload->'first_day_weekday') <> 'number'
    or (p_payload->>'first_day_weekday') !~ '^[1-7]$'
    or pg_catalog.jsonb_typeof(p_payload->'days') <> 'array'
    or pg_catalog.jsonb_array_length(p_payload->'days') <> 7
    or pg_catalog.jsonb_typeof(p_payload->'workouts') <> 'array'
    or pg_catalog.jsonb_array_length(p_payload->'workouts') not between 0 and 30
 then
   raise exception 'invalid program values' using errcode = '22023';
 end if;
 if (p_payload->>'program_id') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
   raise exception 'invalid program id' using errcode = '22023';
 end if;
 perform (p_payload->>'program_id')::uuid;

 -- Workouts first: days refer to their ids.
 perform northstar_private.validate_program_workouts(p_payload->'workouts');
 select coalesce(pg_catalog.array_agg(pg_catalog.lower(w->>'workout_id')), array[]::text[])
   into v_workout_ids
   from pg_catalog.jsonb_array_elements(p_payload->'workouts') w;

 for v_day in select value from pg_catalog.jsonb_array_elements(p_payload->'days') loop
   if pg_catalog.jsonb_typeof(v_day) <> 'object'
      or not (v_day ?& v_allowed_day)
      or exists(select 1 from pg_catalog.jsonb_object_keys(v_day) k
                where k <> all(v_allowed_day)) then
     raise exception 'missing or unsupported day fields' using errcode = '22023';
   end if;
   if pg_catalog.jsonb_typeof(v_day->'day_index') <> 'number'
      or (v_day->>'day_index') !~ '^[0-6]$'
      or pg_catalog.jsonb_typeof(v_day->'workout_id') not in ('string','null')
   then
     raise exception 'invalid day values' using errcode = '22023';
   end if;
   if (v_day->>'day_index')::integer = any (v_day_idx) then
     raise exception 'duplicate day index' using errcode = '22023';
   end if;
   v_day_idx := pg_catalog.array_append(v_day_idx, (v_day->>'day_index')::integer);
   if pg_catalog.jsonb_typeof(v_day->'workout_id') = 'string' then
     if (v_day->>'workout_id') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
       raise exception 'invalid day workout id' using errcode = '22023';
     end if;
     perform (v_day->>'workout_id')::uuid;
     if pg_catalog.lower(v_day->>'workout_id') <> all (v_workout_ids) then
       raise exception 'day refers to an unknown workout' using errcode = '22023';
     end if;
   end if;
 end loop;
exception
 when invalid_text_representation or numeric_value_out_of_range
      or invalid_datetime_format or datetime_field_overflow
 then
   raise exception 'invalid numeric or UUID value' using errcode = '22023';
end;
$validate$;

-- v2 validator. Every violation is SQLSTATE 22023.
create function northstar_private.validate_program_v2(p_payload jsonb)
returns void language plpgsql set search_path = ''
as $validate$
declare
 v_workout_ids text[];
 v_order text[] := array[]::text[];
 v_id jsonb;
 v_allowed_program text[] := array['schema_version','program_id','name','description',
   'source_id','source_release','order','workouts'];
begin
 if p_payload is null or pg_catalog.jsonb_typeof(p_payload) <> 'object' then
   raise exception 'invalid program object' using errcode = '22023';
 end if;
 if pg_catalog.octet_length(p_payload::text) > 524288 then
   raise exception 'program payload exceeds 512 KiB' using errcode = '22023';
 end if;
 if not (p_payload ?& v_allowed_program)
    or exists(select 1 from pg_catalog.jsonb_object_keys(p_payload) k
              where k <> all(v_allowed_program)) then
   raise exception 'missing or unsupported program fields' using errcode = '22023';
 end if;
 if pg_catalog.jsonb_typeof(p_payload->'schema_version') <> 'number'
    or p_payload->'schema_version' <> '2'::jsonb
    or pg_catalog.jsonb_typeof(p_payload->'program_id') <> 'string'
    or pg_catalog.jsonb_typeof(p_payload->'name') <> 'string'
    or pg_catalog.length(p_payload->>'name') not between 1 and 100
    or pg_catalog.jsonb_typeof(p_payload->'description') <> 'string'
    or pg_catalog.length(p_payload->>'description') > 1000
    or pg_catalog.jsonb_typeof(p_payload->'source_id') <> 'string'
    or pg_catalog.length(p_payload->>'source_id') not between 1 and 100
    or pg_catalog.jsonb_typeof(p_payload->'source_release') <> 'number'
    or (p_payload->>'source_release') !~ '^[0-9]{1,6}$'
    or (p_payload->>'source_release')::integer > 100000
    or pg_catalog.jsonb_typeof(p_payload->'workouts') <> 'array'
    or pg_catalog.jsonb_array_length(p_payload->'workouts') not between 0 and 30
 then
   raise exception 'invalid program values' using errcode = '22023';
 end if;
 if (p_payload->>'program_id') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
   raise exception 'invalid program id' using errcode = '22023';
 end if;
 perform (p_payload->>'program_id')::uuid;

 perform northstar_private.validate_program_workouts(p_payload->'workouts');
 select coalesce(pg_catalog.array_agg(pg_catalog.lower(w->>'workout_id')), array[]::text[])
   into v_workout_ids
   from pg_catalog.jsonb_array_elements(p_payload->'workouts') w;

 if pg_catalog.jsonb_typeof(p_payload->'order') <> 'array'
    or pg_catalog.jsonb_array_length(p_payload->'order') > 30 then
   raise exception 'invalid program order' using errcode = '22023';
 end if;
 for v_id in select value from pg_catalog.jsonb_array_elements(p_payload->'order') loop
   if pg_catalog.jsonb_typeof(v_id) <> 'string'
      or (v_id #>> '{}') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
     raise exception 'invalid program order' using errcode = '22023';
   end if;
   perform (v_id #>> '{}')::uuid;
   if (v_id #>> '{}') = any (v_order) then
     raise exception 'invalid program order' using errcode = '22023';
   end if;
   if (v_id #>> '{}') <> all (v_workout_ids) then
     raise exception 'order refers to an unknown workout' using errcode = '22023';
   end if;
   v_order := pg_catalog.array_append(v_order, v_id #>> '{}');
 end loop;
 if exists(select 1 from pg_catalog.unnest(v_workout_ids) w where w <> all (v_order)) then
   raise exception 'workout missing from order' using errcode = '22023';
 end if;
exception
 when invalid_text_representation or numeric_value_out_of_range
      or invalid_datetime_format or datetime_field_overflow
 then
   raise exception 'invalid numeric or UUID value' using errcode = '22023';
end;
$validate$;
revoke all on function northstar_private.validate_program_v2(jsonb)
 from public, anon, authenticated;

-- Pure v1 -> v2 conversion (assumes valid v1). order = the days' workouts by
-- day_index with repeats dropped, then any workout no day uses, in workouts
-- order. Contract cases: contracts/program_backup/v2/conversion/.
create function northstar_private.program_v1_to_v2(p_payload jsonb)
returns jsonb language sql immutable set search_path = ''
as $convert$
 select pg_catalog.jsonb_build_object(
   'schema_version', 2,
   'program_id', p_payload->'program_id',
   'name', p_payload->'name',
   'description', p_payload->'description',
   'source_id', p_payload->'source_id',
   'source_release', p_payload->'source_release',
   'order', coalesce((
     select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(c.wid) order by c.pos)
       from (
         select u.wid, pg_catalog.min(u.pos) as pos
           from (
             select pg_catalog.lower(d->>'workout_id') as wid, (d->>'day_index')::integer as pos
               from pg_catalog.jsonb_array_elements(p_payload->'days') d
              where pg_catalog.jsonb_typeof(d->'workout_id') = 'string'
             union all
             select pg_catalog.lower(w.value->>'workout_id'), 100 + w.ordinality::integer
               from pg_catalog.jsonb_array_elements(p_payload->'workouts') with ordinality w
           ) u
          group by u.wid
       ) c
   ), '[]'::jsonb),
   'workouts', p_payload->'workouts'
 );
$convert$;
revoke all on function northstar_private.program_v1_to_v2(jsonb)
 from public, anon, authenticated;

create or replace function northstar_private.sync_program_internal(
 p_operation_id uuid, p_program_id uuid, p_expected_revision bigint,
 p_action text, p_payload jsonb default null
) returns jsonb
language plpgsql security definer set search_path = ''
as $sync$
declare
 v_owner uuid := auth.uid();
 v_hash bytea;
 v_receipt public.program_sync_operations%rowtype;
 v_existing public.program_records%rowtype;
 v_next bigint;
 v_cursor bigint;
 v_affected integer;
 v_deleted timestamptz;
 v_version jsonb;
 v_store jsonb;
begin
 if v_owner is null
    or coalesce((auth.jwt()->>'is_anonymous')::boolean,false) then
   raise exception 'verified account required' using errcode = '28000';
 end if;
 if p_operation_id is null or p_program_id is null
    or p_expected_revision is null or p_expected_revision < 0
    or p_action is null or p_action not in ('upsert','delete') then
   raise exception 'invalid sync arguments' using errcode = '22023';
 end if;
 -- Validation runs before the owner lock: a stale invalid write is a
 -- validation error, not a conflict.
 if p_action = 'upsert' then
   -- v2 is stored as sent; a v1 write from a current build is validated as
   -- v1 and stored converted (ADR-0019). The receipt hash stays over the
   -- request as received, so a v1 retry replays.
   if p_payload is null or pg_catalog.jsonb_typeof(p_payload) <> 'object' then
     raise exception 'invalid program object' using errcode = '22023';
   end if;
   v_version := p_payload->'schema_version';
   if v_version = '2'::jsonb then
     perform northstar_private.validate_program_v2(p_payload);
     v_store := p_payload;
   elsif v_version = '1'::jsonb then
     perform northstar_private.validate_program_v1(p_payload);
     v_store := northstar_private.program_v1_to_v2(p_payload);
     -- The conversion can add up to 30 order entries; check the stored form too.
     perform northstar_private.validate_program_v2(v_store);
   else
     raise exception 'unsupported program schema_version' using errcode = '22023';
   end if;
   if p_payload->>'program_id' is distinct from p_program_id::text then
     raise exception 'program id mismatch' using errcode = '22023';
   end if;
   v_deleted := null;
 else
   if p_payload is not null then
     raise exception 'delete payload must be null' using errcode = '22023';
   end if;
   v_deleted := now();
 end if;
 v_hash := pg_catalog.sha256(pg_catalog.convert_to(
   pg_catalog.jsonb_build_array(p_program_id,p_expected_revision,p_action,p_payload)::text,'UTF8'
 ));
 -- One lock per account, distinct from the workout lock key.
 perform pg_catalog.pg_advisory_xact_lock(
   pg_catalog.hashtextextended(v_owner::text,913752)
 );
 delete from public.program_sync_operations
  where user_id = v_owner and expires_at <= now();
 select * into v_receipt from public.program_sync_operations
  where user_id = v_owner and operation_id = p_operation_id;
 if found then
   if v_receipt.request_sha256 <> v_hash then
     raise exception 'operation ID reused with different content' using errcode = '22023';
   end if;
   return pg_catalog.jsonb_build_object(
     'result','applied','revision',v_receipt.server_revision,
     'change_seq',v_receipt.server_change_seq,'replay',true,'processing','processed'
   );
 end if;
 select * into v_existing from public.program_records
  where user_id = v_owner and program_id = p_program_id for update;
 if not found then
   if p_expected_revision <> 0 or p_action = 'delete' then
     return pg_catalog.jsonb_build_object(
       'result','conflict','revision',0,'change_seq',null,
       'replay',false,'processing','not_applied'
     );
   end if;
   v_next := 1;
 else
   -- A deleted program id cannot be resurrected, even at the matching revision.
   if v_existing.deleted_at is not null and p_action = 'upsert' then
     return pg_catalog.jsonb_build_object(
       'result','conflict','revision',v_existing.server_revision,
       'change_seq',v_existing.server_change_seq,
       'replay',false,'processing','not_applied','reason','deleted'
     );
   end if;
   if v_existing.server_revision <> p_expected_revision then
     return pg_catalog.jsonb_build_object(
       'result','conflict','revision',v_existing.server_revision,
       'change_seq',v_existing.server_change_seq,
       'replay',false,'processing','not_applied'
     );
   end if;
   v_next := v_existing.server_revision + 1;
 end if;
 insert into northstar_private.program_owner_cursors(user_id,last_seq)
   values(v_owner,1)
   on conflict(user_id) do update
     set last_seq = northstar_private.program_owner_cursors.last_seq + 1
   returning last_seq into v_cursor;

 if v_existing.program_id is null then
   insert into public.program_records(
     user_id,program_id,payload,server_revision,server_change_seq,deleted_at
   ) values (v_owner,p_program_id,v_store,v_next,v_cursor,null);
 else
   update public.program_records set
     payload = v_store,
     server_revision = v_next,
     server_change_seq = v_cursor,
     deleted_at = v_deleted,
     updated_at = now()
   where user_id = v_owner and program_id = p_program_id
     and server_revision = p_expected_revision;
   get diagnostics v_affected = row_count;
   if v_affected <> 1 then
     raise exception 'concurrent revision changed during update' using errcode = '40001';
   end if;
 end if;

 insert into public.program_sync_operations(
   user_id,operation_id,request_sha256,program_id,server_revision,server_change_seq
 ) values (v_owner,p_operation_id,v_hash,p_program_id,v_next,v_cursor);
 return pg_catalog.jsonb_build_object(
   'result','applied','revision',v_next,'change_seq',v_cursor,
   'replay',false,'processing','processed'
 );
end;
$sync$;
revoke all on function northstar_private.sync_program_internal(uuid,uuid,bigint,text,jsonb)
 from public, anon, authenticated;
grant execute on function northstar_private.sync_program_internal(uuid,uuid,bigint,text,jsonb)
 to authenticated;


-- Convert every stored v1 program once. Revision, change sequence and
-- updated_at are kept, so no phone sees a conflict and nothing is re-fed;
-- tombstones (null payload) are untouched.
update public.program_records
   set payload = northstar_private.program_v1_to_v2(payload)
 where payload is not null and payload->'schema_version' = '1'::jsonb;

-- Fail the whole migration if any live row is still v1 or does not validate.
do $check$
declare
 v_row record;
begin
 for v_row in select program_id, payload from public.program_records
               where payload is not null loop
   if v_row.payload->'schema_version' is distinct from '2'::jsonb then
     raise exception 'program % is not schema_version 2 after conversion', v_row.program_id;
   end if;
   perform northstar_private.validate_program_v2(v_row.payload);
 end loop;
end
$check$;

commit;
