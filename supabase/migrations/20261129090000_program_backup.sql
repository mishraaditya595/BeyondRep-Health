-- ADR-0017: back up the user's training programs. No secrets.
-- Copies the completed-workout objects (records, hash-only receipts, owner
-- counter, restore epoch, sync RPC, change feed, point lookup, receipt prune)
-- under program_* names. Workout sync objects are not touched.

create table public.program_records (
 user_id uuid not null references auth.users(id) on delete cascade,
 program_id uuid not null,
 payload jsonb,
 server_revision bigint not null check(server_revision > 0),
 server_change_seq bigint not null,
 deleted_at timestamptz,
 updated_at timestamptz not null default now(),
 primary key(user_id, program_id),
 constraint program_records_owner_change_unique unique(user_id, server_change_seq),
 constraint program_deleted_has_no_payload check(deleted_at is null or payload is null),
 constraint program_live_has_payload check(deleted_at is not null or payload is not null)
);
alter table public.program_records enable row level security;
revoke all on public.program_records from public, anon, authenticated;
grant select on public.program_records to authenticated;
create policy program_records_read_own on public.program_records
 for select to authenticated using(
  user_id = (select auth.uid())
  and coalesce(((select auth.jwt())->>'is_anonymous')::boolean,false) = false
 );

create table public.program_sync_operations (
 user_id uuid not null references auth.users(id) on delete cascade,
 operation_id uuid not null,
 request_sha256 bytea not null check(pg_catalog.octet_length(request_sha256) = 32),
 program_id uuid not null,
 server_revision bigint not null,
 server_change_seq bigint not null,
 committed_at timestamptz not null default now(),
 expires_at timestamptz not null default (now() + interval '90 days'),
 primary key(user_id, operation_id)
);
create index program_operations_expiry_idx on public.program_sync_operations(expires_at);
alter table public.program_sync_operations enable row level security;
revoke all on public.program_sync_operations from public, anon, authenticated;

-- Per-owner monotonic counter; not an exposed Data API table.
create table northstar_private.program_owner_cursors (
 user_id uuid primary key references auth.users(id) on delete cascade,
 last_seq bigint not null check(last_seq >= 0)
);
alter table northstar_private.program_owner_cursors enable row level security;
revoke all on northstar_private.program_owner_cursors from public, anon, authenticated;

-- Database-wide epoch for the program feed; rotate after every restore (see
-- supabase/RESTORE_RUNBOOK.md).
create table northstar_private.program_restore_epoch (
 singleton boolean primary key default true check (singleton),
 epoch uuid not null default pg_catalog.gen_random_uuid(),
 rotated_at timestamptz not null default pg_catalog.now()
);
insert into northstar_private.program_restore_epoch (singleton) values (true);
alter table northstar_private.program_restore_epoch enable row level security;
revoke all on northstar_private.program_restore_epoch from public, anon, authenticated;

create function northstar_private.rotate_program_restore_epoch()
returns uuid language plpgsql security invoker set search_path = ''
as $rotate$
declare
 v_epoch uuid;
begin
 update northstar_private.program_restore_epoch
    set epoch = pg_catalog.gen_random_uuid(), rotated_at = pg_catalog.now()
  where singleton = true
  returning epoch into v_epoch;
 if v_epoch is null then
   raise exception 'restore epoch row missing' using errcode = '55000';
 end if;
 return v_epoch;
end;
$rotate$;
revoke all on function northstar_private.rotate_program_restore_epoch()
 from public, anon, authenticated;

create function northstar_private.current_program_restore_state()
returns jsonb language plpgsql security definer set search_path = ''
as $state$
declare
 v_owner uuid := auth.uid();
 v_epoch uuid;
 v_last bigint;
begin
 if v_owner is null
    or (auth.jwt()->>'is_anonymous') is distinct from 'false' then
   raise exception 'verified account required' using errcode = '28000';
 end if;
 select e.epoch, coalesce(c.last_seq, 0)
   into v_epoch, v_last
   from northstar_private.program_restore_epoch e
   left join northstar_private.program_owner_cursors c on c.user_id = v_owner
  where e.singleton = true;
 if v_epoch is null then
   raise exception 'restore epoch unavailable' using errcode = '55000';
 end if;
 return pg_catalog.jsonb_build_object('cursor_epoch', v_epoch, 'last_change_seq', v_last);
end;
$state$;
revoke all on function northstar_private.current_program_restore_state()
 from public, anon, authenticated;
grant execute on function northstar_private.current_program_restore_state()
 to authenticated;

-- Strict v1 payload validator. Every violation is SQLSTATE 22023.
create function northstar_private.validate_program_v1(p_payload jsonb)
returns void language plpgsql set search_path = ''
as $validate$
declare
 v_day jsonb;
 v_w jsonb;
 v_r jsonb;
 v_x jsonb;
 v_m jsonb;
 v_workout_ids text[] := array[]::text[];
 v_row_ids text[] := array[]::text[];
 v_day_idx integer[] := array[]::integer[];
 v_allowed_program text[] := array['schema_version','program_id','name','description',
   'source_id','source_release','first_day_weekday','days','workouts'];
 v_allowed_day text[] := array['day_index','workout_id'];
 v_allowed_workout text[] := array['workout_id','name','description','exercises'];
 v_allowed_row text[] := array['row_id','position','target_sets','target_reps_min',
   'target_reps_max','target_duration_seconds','rest_seconds','notes','exercise'];
 v_allowed_exercise text[] := array['exercise_id','name','muscle_group','equipment',
   'movement_category','input_mode','primary_muscles','secondary_muscles','is_built_in'];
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
 for v_w in select value from pg_catalog.jsonb_array_elements(p_payload->'workouts') loop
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
revoke all on function northstar_private.validate_program_v1(jsonb)
 from public, anon, authenticated;

create function northstar_private.sync_program_internal(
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
   perform northstar_private.validate_program_v1(p_payload);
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
   ) values (v_owner,p_program_id,p_payload,v_next,v_cursor,null);
 else
   update public.program_records set
     payload = p_payload,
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

create function public.sync_program(
 p_operation_id uuid, p_program_id uuid, p_expected_revision bigint,
 p_action text, p_payload jsonb default null
) returns jsonb language sql security invoker set search_path = ''
as $rpc$
 select northstar_private.sync_program_internal($1,$2,$3,$4,$5);
$rpc$;
revoke all on function public.sync_program(uuid,uuid,bigint,text,jsonb)
 from public, anon, authenticated;
grant execute on function public.sync_program(uuid,uuid,bigint,text,jsonb)
 to authenticated;

create function public.get_program_changes(
 p_after_seq bigint default 0,
 p_limit integer default 100,
 p_cursor_epoch uuid default null
) returns jsonb
language plpgsql security invoker set search_path = ''
as $changes$
declare
 v_owner uuid := auth.uid();
 v_state jsonb;
 v_epoch uuid;
 v_server_cursor bigint;
 v_changes jsonb;
 v_next bigint;
 v_more boolean;
begin
 if v_owner is null
    or (auth.jwt()->>'is_anonymous') is distinct from 'false' then
   raise exception 'verified account required' using errcode = '28000';
 end if;
 if p_after_seq is null or p_after_seq < 0
    or p_limit is null or p_limit < 1 or p_limit > 200 then
   raise exception 'invalid change feed arguments' using errcode = '22023';
 end if;
 v_state := northstar_private.current_program_restore_state();
 v_epoch := (v_state->>'cursor_epoch')::uuid;
 v_server_cursor := (v_state->>'last_change_seq')::bigint;
 if (p_cursor_epoch is null and p_after_seq <> 0)
    or (p_cursor_epoch is not null and p_cursor_epoch <> v_epoch)
    or p_after_seq > v_server_cursor then
   return pg_catalog.jsonb_build_object(
     'schema_version', 1,
     'cursor_epoch', v_epoch,
     'cursor_reset', true,
     'next_cursor', 0,
     'has_more', false,
     'changes', '[]'::jsonb
   );
 end if;
 with fetched as materialized (
   select r.program_id, r.server_revision, r.server_change_seq, r.deleted_at, r.payload
     from public.program_records r
    where r.user_id = v_owner and r.server_change_seq > p_after_seq
    order by r.server_change_seq asc
    limit p_limit + 1
 ), page as (
   select * from fetched order by server_change_seq asc limit p_limit
 )
 select coalesce(
          pg_catalog.jsonb_agg(
            pg_catalog.jsonb_build_object(
              'program_id', program_id,
              'server_revision', server_revision,
              'change_seq', server_change_seq,
              'deleted', deleted_at is not null,
              'payload', case when deleted_at is not null then null else payload end
            ) order by server_change_seq
          ), '[]'::jsonb),
        coalesce(pg_catalog.max(server_change_seq), p_after_seq),
        (select pg_catalog.count(*) > p_limit from fetched)
   into v_changes, v_next, v_more
   from page;
 return pg_catalog.jsonb_build_object(
   'schema_version', 1,
   'cursor_epoch', v_epoch,
   'cursor_reset', false,
   'next_cursor', v_next,
   'has_more', v_more,
   'changes', v_changes
 );
end;
$changes$;
revoke all on function public.get_program_changes(bigint, integer, uuid)
 from public, anon, authenticated;
grant execute on function public.get_program_changes(bigint, integer, uuid)
 to authenticated;

create function public.get_program_for_resolution(p_program_id uuid)
returns jsonb language plpgsql security invoker set search_path = ''
as $lookup$
declare
 v_owner uuid := auth.uid();
 v_state jsonb;
 v_row public.program_records%rowtype;
 v_change jsonb;
begin
 if v_owner is null or (auth.jwt()->>'is_anonymous') is distinct from 'false' then
   raise exception 'verified account required' using errcode = '28000';
 end if;
 if p_program_id is null then
   raise exception 'program ID required' using errcode = '22023';
 end if;
 -- Read-only review; never advances the restore cursor (same caveats as
 -- get_workout_for_resolution).
 v_state := northstar_private.current_program_restore_state();
 select * into v_row from public.program_records
  where user_id = v_owner and program_id = p_program_id;
 if found then
   v_change := pg_catalog.jsonb_build_object(
     'program_id', v_row.program_id,
     'server_revision', v_row.server_revision,
     'change_seq', v_row.server_change_seq,
     'deleted', v_row.deleted_at is not null,
     'payload', case when v_row.deleted_at is not null then null else v_row.payload end
   );
 end if;
 return pg_catalog.jsonb_build_object(
   'schema_version', 1,
   'cursor_epoch', v_state->>'cursor_epoch',
   'change', v_change
 );
end;
$lookup$;
revoke all on function public.get_program_for_resolution(uuid)
 from public, anon, authenticated;
grant execute on function public.get_program_for_resolution(uuid)
 to authenticated;

comment on function public.sync_program(uuid,uuid,bigint,text,jsonb) is
 'Authenticated, replay-safe, revision-checked program backup (ADR-0017)';
comment on function public.get_program_changes(bigint, integer, uuid) is
 'Owner-scoped program changes with restore epoch check and payload-free tombstones';
comment on function public.get_program_for_resolution(uuid) is
 'Read the current owner-scoped program for conflict handling; never advances the restore cursor';
comment on function northstar_private.rotate_program_restore_epoch() is
 'Operator-only: rotate after every database restore before reopening traffic';

-- Daily full purge of expired hash-only receipts (inactive accounts too).
create function northstar_private.prune_expired_program_receipts(
 p_now timestamptz default now()
) returns bigint language plpgsql security invoker set search_path = ''
as $prune$
declare v_count bigint;
begin
 delete from public.program_sync_operations where expires_at <= p_now;
 get diagnostics v_count = row_count;
 return v_count;
end;
$prune$;
revoke all on function northstar_private.prune_expired_program_receipts(timestamptz)
 from public, anon, authenticated;

create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule(
 'northstar-prune-expired-program-receipts',
 '27 3 * * *',
 $$select northstar_private.prune_expired_program_receipts()$$
);
