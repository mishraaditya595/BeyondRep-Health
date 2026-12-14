-- Carry, sled and sprint logging (stage 3 of the catalogue expansion; design
-- docs/superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md).
-- No secrets, no schema or payload version change.
--
-- Workout sets: a set may carry an optional `distance_meters`, an integer
-- 1..100000 (metres). A set never carries both `reps` and `distance_meters`;
-- `duration_seconds` may sit next to it. A completed set needs reps, seconds
-- or metres. Volume and the weighted-set load rule are unchanged: both use
-- only sets with `reps`, so a carry or sled set adds no volume and needs no
-- load. Replaces validate_workout_v1 as defined in
-- 20261210120000_require_recorded_load_for_weighted_sets.sql; only the allowed
-- set keys, the distance check and the completed-set rule change.
--
-- Deploy this migration (supabase-database job) BEFORE any app build that can
-- upload `distance_meters`, because the validator rejects unknown set keys.
-- One explicit transaction (the Supabase CLI does not wrap a migration in one)
-- so the validators are replaced together.
begin;

CREATE OR REPLACE FUNCTION northstar_private.validate_workout_v1(p_workout_id uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_e jsonb;
 v_s jsonb;
 v_key text;
 v_start timestamptz;
 v_finish timestamptz;
 v_at timestamptz;
 v_working integer := null;
 v_loaded integer := null;
 v_volume bigint := null;
 v_status text;
 v_a jsonb;
 v_seconds bigint;
 v_allowed_workout text[] := array[
  'schema_version','workout_id','origin','status','name','started_at_utc',
  'completed_at_utc','original_offset_minutes','exercises','activity',
  'feel','note'
 ];
 v_allowed_exercise text[] := array[
  'id','name','position','muscle','equipment','sets',
  'primary_muscles','secondary_muscles'
 ];
 v_allowed_set text[] := array[
  'id','position','kind','status','reps','duration_seconds','load_grams','input_unit','rpe',
  'drops','distance_meters','completed_at_utc'
 ];
 v_required_workout text[] := array[
  'schema_version','workout_id','origin','status','name','started_at_utc',
  'original_offset_minutes','exercises'
 ];
 v_muscle_vocabulary text[] := array[
  'chest','shoulders','biceps','forearms','abs','obliques','quads','calves',
  'traps','lats','lowerBack','triceps','glutes','hamstrings',
  'adductors','neck','hipFlexors'
 ];
 v_required_exercise text[] := array['id','name','position','sets'];
 v_required_set text[] := array['id','position','kind','status','input_unit'];
begin
 if p_payload is null or pg_catalog.jsonb_typeof(p_payload) <> 'object'
    or pg_catalog.octet_length(p_payload::text) > 65536 then
   raise exception 'invalid workout object or size' using errcode = '22023';
 end if;
 if not (p_payload ?& v_required_workout)
   or exists(select 1 from pg_catalog.jsonb_object_keys(p_payload) as k
     where k <> all(v_allowed_workout))
 then
   raise exception 'missing or unsupported workout fields' using errcode = '22023';
 end if;
 if pg_catalog.jsonb_typeof(p_payload->'schema_version') <> 'number'
    or p_payload->'schema_version' <> '1'::jsonb
    or pg_catalog.jsonb_typeof(p_payload->'workout_id') <> 'string'
    or p_payload->>'workout_id' is distinct from p_workout_id::text
    or pg_catalog.jsonb_typeof(p_payload->'origin') <> 'string'
    or p_payload->>'origin' not in ('northstar_phone','beyondrep_watch')
    or pg_catalog.jsonb_typeof(p_payload->'status') <> 'string'
    or p_payload->>'status' is distinct from 'completed'
    or pg_catalog.jsonb_typeof(p_payload->'name') <> 'string'
    or pg_catalog.length(p_payload->>'name') not between 1 and 160
    or pg_catalog.jsonb_typeof(p_payload->'started_at_utc') <> 'string'
    or pg_catalog.jsonb_typeof(p_payload->'original_offset_minutes') <> 'number'
    or pg_catalog.length(p_payload->>'original_offset_minutes') > 5
    or (p_payload->>'original_offset_minutes') !~ '^-?[0-9]+$'
    or (p_payload->>'original_offset_minutes')::integer not between -840 and 840
    or pg_catalog.jsonb_typeof(p_payload->'exercises') <> 'array'
    or pg_catalog.jsonb_array_length(p_payload->'exercises') > 120
 then
   raise exception 'invalid workout values' using errcode = '22023';
 end if;
 if (p_payload->>'started_at_utc') !~
  '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$'
 then
   raise exception 'invalid start timestamp format' using errcode = '22023';
 end if;
 v_start := (p_payload->>'started_at_utc')::timestamptz;
 v_status := p_payload->>'status';
 if v_status = 'completed' then
   if not (p_payload ? 'completed_at_utc')
      or pg_catalog.jsonb_typeof(p_payload->'completed_at_utc') <> 'string'
   then
     raise exception 'completed workout requires completion time' using errcode = '22023';
   end if;
   v_working := 0; v_loaded := 0;
 end if;
 if p_payload ? 'completed_at_utc' then
   if pg_catalog.jsonb_typeof(p_payload->'completed_at_utc') not in ('null','string') then
      raise exception 'invalid completion time type' using errcode='22023';
   end if;
   if pg_catalog.jsonb_typeof(p_payload->'completed_at_utc') = 'string' then
     if (p_payload->>'completed_at_utc') !~
       '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$'
     then
       raise exception 'invalid completion timestamp format' using errcode='22023';
     end if;
     v_finish := (p_payload->>'completed_at_utc')::timestamptz;
     if v_finish < v_start then
       raise exception 'completion before start' using errcode='22023';
     end if;
   end if;
 end if;
 if p_payload ? 'activity' then
   v_a := p_payload->'activity';
   v_seconds := pg_catalog.floor(
     extract(epoch from (v_finish - v_start)))::bigint;
   if pg_catalog.jsonb_typeof(v_a) <> 'object'
      or not (v_a ?& array['kind','indoor','distance_meters','distance_source',
                           'moving_seconds','effort'])
      or exists(select 1 from pg_catalog.jsonb_object_keys(v_a) as k
        where k <> all(array['kind','indoor','distance_meters',
                             'distance_source','moving_seconds','effort']))
      or pg_catalog.jsonb_array_length(p_payload->'exercises') <> 0
   then
     raise exception 'invalid activity object' using errcode = '22023';
   end if;
   if pg_catalog.jsonb_typeof(v_a->'kind') is distinct from 'string'
      or (v_a->>'kind') <> all(array['walk','run','cycle','hike','swim',
           'football','cricket','basketball','tennis','badminton',
           'other_sport'])
      or pg_catalog.jsonb_typeof(v_a->'indoor') is distinct from 'boolean'
   then
     raise exception 'invalid activity kind or indoor flag' using errcode = '22023';
   end if;
   if p_payload->>'origin' = 'beyondrep_watch' and
      ((v_a->>'kind') not in ('walk','run','cycle','hike')
       or ((v_a->>'kind') = 'hike' and (v_a->>'indoor')::boolean))
   then
     raise exception 'invalid watch activity kind or indoor flag' using errcode = '22023';
   end if;
   if pg_catalog.jsonb_typeof(v_a->'distance_meters') = 'null' then
     if pg_catalog.jsonb_typeof(v_a->'distance_source') <> 'null' then
       raise exception 'activity distance source without distance' using errcode = '22023';
     end if;
   else
     if pg_catalog.jsonb_typeof(v_a->'distance_meters') <> 'number'
        or pg_catalog.length(v_a->>'distance_meters') > 7
        or (v_a->>'distance_meters') !~ '^[0-9]+$'
        or (v_a->>'distance_meters')::integer not between 1 and 1000000
        or pg_catalog.jsonb_typeof(v_a->'distance_source') is distinct from 'string'
        or (v_a->>'distance_source') <> all(array['gps','typed','platform_measured'])
        or ((v_a->>'distance_source') = 'platform_measured'
            and p_payload->>'origin' <> 'beyondrep_watch')
        or ((v_a->>'distance_source') = 'gps'
            and (v_a->>'indoor')::boolean)
     then
       raise exception 'invalid activity distance' using errcode = '22023';
     end if;
   end if;
   if pg_catalog.jsonb_typeof(v_a->'moving_seconds') <> 'null' then
     if pg_catalog.jsonb_typeof(v_a->'moving_seconds') <> 'number'
        or pg_catalog.length(v_a->>'moving_seconds') > 7
        or (v_a->>'moving_seconds') !~ '^[0-9]+$'
        or (v_a->>'moving_seconds')::bigint > v_seconds
     then
       raise exception 'invalid activity moving seconds' using errcode = '22023';
     end if;
   end if;
   if pg_catalog.jsonb_typeof(v_a->'effort') <> 'null' then
     if pg_catalog.jsonb_typeof(v_a->'effort') <> 'number'
        or pg_catalog.length(v_a->>'effort') > 2
        or (v_a->>'effort') !~ '^[0-9]+$'
        or (v_a->>'effort')::integer not between 1 and 10
     then
       raise exception 'invalid activity effort' using errcode = '22023';
     end if;
   end if;
 end if;
 if p_payload ? 'feel' then
   if p_payload ? 'activity' then
     raise exception 'feel is not allowed on an activity' using errcode = '22023';
   end if;
   if pg_catalog.jsonb_typeof(p_payload->'feel') <> 'null' then
     if pg_catalog.jsonb_typeof(p_payload->'feel') <> 'number'
        or pg_catalog.length(p_payload->>'feel') > 2
        or (p_payload->>'feel') !~ '^[0-9]+$'
        or (p_payload->>'feel')::integer not between 1 and 10
     then
       raise exception 'invalid workout feel' using errcode = '22023';
     end if;
   end if;
 end if;
 if p_payload ? 'note' then
   if pg_catalog.jsonb_typeof(p_payload->'note') <> 'null' then
     if pg_catalog.jsonb_typeof(p_payload->'note') <> 'string'
        or pg_catalog.length(pg_catalog.btrim(p_payload->>'note',
             E' \t\n\r\f\v')) not between 1 and 500
     then
       raise exception 'invalid workout note' using errcode = '22023';
     end if;
   end if;
 end if;
 for v_e in select value from pg_catalog.jsonb_array_elements(p_payload->'exercises') loop
   if pg_catalog.jsonb_typeof(v_e) <> 'object'
      or not(v_e ?& v_required_exercise)
      or exists(select 1 from pg_catalog.jsonb_object_keys(v_e) as k
        where k <> all(v_allowed_exercise)) then
     raise exception 'missing or unsupported exercise fields' using errcode='22023';
   end if;
   if pg_catalog.jsonb_typeof(v_e->'id') <> 'string'
      or pg_catalog.jsonb_typeof(v_e->'name') <> 'string'
      or pg_catalog.length(v_e->>'name') not between 1 and 160
      or pg_catalog.jsonb_typeof(v_e->'position') <> 'number'
      or pg_catalog.length(v_e->>'position') > 5
      or (v_e->>'position') !~ '^[0-9]+$'
      or (v_e->>'position')::integer > 10000
      or pg_catalog.jsonb_typeof(v_e->'sets') <> 'array'
      or pg_catalog.jsonb_array_length(v_e->'sets') > 300
   then
     raise exception 'invalid exercise values' using errcode='22023';
   end if;
   perform (v_e->>'id')::uuid;
   if (v_e ? 'muscle' and
        (pg_catalog.jsonb_typeof(v_e->'muscle') <> 'string'
        or pg_catalog.length(v_e->>'muscle') > 160))
      or (v_e ? 'equipment' and
        (pg_catalog.jsonb_typeof(v_e->'equipment') <> 'string'
        or pg_catalog.length(v_e->>'equipment') > 160))
   then
      raise exception 'invalid exercise metadata' using errcode='22023';
   end if;
   if (v_e ? 'secondary_muscles' and not (v_e ? 'primary_muscles')) then
      raise exception 'invalid exercise muscles' using errcode='22023';
   end if;
   if v_e ? 'primary_muscles' or v_e ? 'secondary_muscles' then
      if (v_e ? 'primary_muscles' and (
            pg_catalog.jsonb_typeof(v_e->'primary_muscles') <> 'array'
            or pg_catalog.jsonb_array_length(v_e->'primary_muscles') > 17
            or exists(select 1 from pg_catalog.jsonb_array_elements(v_e->'primary_muscles') as m
                where pg_catalog.jsonb_typeof(m) <> 'string'
                   or (m #>> '{}') <> all(v_muscle_vocabulary))
            or (select pg_catalog.count(*) <> pg_catalog.count(distinct m)
                from pg_catalog.jsonb_array_elements(v_e->'primary_muscles') as m)))
         or (v_e ? 'secondary_muscles' and (
            pg_catalog.jsonb_typeof(v_e->'secondary_muscles') <> 'array'
            or pg_catalog.jsonb_array_length(v_e->'secondary_muscles') > 17
            or exists(select 1 from pg_catalog.jsonb_array_elements(v_e->'secondary_muscles') as m
                where pg_catalog.jsonb_typeof(m) <> 'string'
                   or (m #>> '{}') <> all(v_muscle_vocabulary))
            or (select pg_catalog.count(*) <> pg_catalog.count(distinct m)
                from pg_catalog.jsonb_array_elements(v_e->'secondary_muscles') as m)))
      then
         raise exception 'invalid exercise muscles' using errcode='22023';
      end if;
      if v_e ? 'secondary_muscles'
         and pg_catalog.jsonb_array_length(v_e->'secondary_muscles') > 0
         and pg_catalog.jsonb_array_length(v_e->'primary_muscles') = 0
      then
         raise exception 'invalid exercise muscles' using errcode='22023';
      end if;
      if v_e ? 'primary_muscles' and v_e ? 'secondary_muscles'
         and exists(select 1 from pg_catalog.jsonb_array_elements(v_e->'primary_muscles') as p
             join pg_catalog.jsonb_array_elements(v_e->'secondary_muscles') as s on p = s)
      then
         raise exception 'invalid exercise muscles' using errcode='22023';
      end if;
   end if;

   for v_s in select value from pg_catalog.jsonb_array_elements(v_e->'sets') loop
     if pg_catalog.jsonb_typeof(v_s) <> 'object'
        or not(v_s ?& v_required_set)
        or exists(select 1 from pg_catalog.jsonb_object_keys(v_s) as k
          where k <> all(v_allowed_set))
     then
       raise exception 'missing or unsupported set fields' using errcode='22023';
     end if;
     if pg_catalog.jsonb_typeof(v_s->'id') <> 'string'
       or pg_catalog.jsonb_typeof(v_s->'position') <> 'number'
       or pg_catalog.length(v_s->>'position') > 5
       or (v_s->>'position') !~ '^[0-9]+$'
       or (v_s->>'position')::integer > 10000
       or pg_catalog.jsonb_typeof(v_s->'kind') <> 'string'
       or v_s->>'kind' not in ('working','warmup')
       or pg_catalog.jsonb_typeof(v_s->'status') <> 'string'
       or v_s->>'status' not in ('planned','completed','skipped')
       or pg_catalog.jsonb_typeof(v_s->'input_unit') <> 'string'
       or v_s->>'input_unit' not in ('kg','lb')
     then
       raise exception 'invalid set values' using errcode='22023';
     end if;
     perform (v_s->>'id')::uuid;
     if v_s ? 'reps' and pg_catalog.jsonb_typeof(v_s->'reps') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'reps') <> 'number'
         or pg_catalog.length(v_s->>'reps') > 5
         or (v_s->>'reps') !~ '^[0-9]+$'
         or (v_s->>'reps')::integer > 10000 then
         raise exception 'invalid repetitions' using errcode='22023';
       end if;
     end if;
     if v_s ? 'duration_seconds' and pg_catalog.jsonb_typeof(v_s->'duration_seconds') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'duration_seconds') <> 'number'
         or pg_catalog.length(v_s->>'duration_seconds') > 5
         or (v_s->>'duration_seconds') !~ '^[0-9]+$'
         or (v_s->>'duration_seconds')::integer not between 1 and 86400 then
         raise exception 'invalid set duration' using errcode='22023';
       end if;
       if pg_catalog.jsonb_typeof(v_s->'reps') = 'number' then
         raise exception 'set has both reps and duration' using errcode='22023';
       end if;
     end if;
     if v_s ? 'distance_meters' and pg_catalog.jsonb_typeof(v_s->'distance_meters') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'distance_meters') <> 'number'
         or pg_catalog.length(v_s->>'distance_meters') > 6
         or (v_s->>'distance_meters') !~ '^[0-9]+$'
         or (v_s->>'distance_meters')::integer not between 1 and 100000 then
         raise exception 'invalid set distance' using errcode='22023';
       end if;
       if pg_catalog.jsonb_typeof(v_s->'reps') = 'number' then
         raise exception 'set has both reps and distance' using errcode='22023';
       end if;
     end if;
     if v_s ? 'load_grams' and pg_catalog.jsonb_typeof(v_s->'load_grams') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'load_grams') <> 'number'
         or pg_catalog.length(v_s->>'load_grams') > 9
         or (v_s->>'load_grams') !~ '^[0-9]+$'
         or (v_s->>'load_grams')::bigint > 100000000 then
         raise exception 'invalid load grams' using errcode='22023';
       end if;
     end if;
     if v_s ? 'rpe' and pg_catalog.jsonb_typeof(v_s->'rpe') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'rpe') <> 'number'
         or pg_catalog.length(v_s->>'rpe') > 5
         or (v_s->>'rpe') !~ '^(10(\.0)?|[0-9](\.[05])?)$' then
         raise exception 'invalid RPE' using errcode='22023';
       end if;
     end if;
     if v_s ? 'drops' and pg_catalog.jsonb_typeof(v_s->'drops') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'drops') <> 'array'
         or pg_catalog.jsonb_array_length(v_s->'drops') not between 1 and 5
         or v_s->>'kind' <> 'working'
         or pg_catalog.jsonb_typeof(v_s->'reps') is distinct from 'number'
         or exists(
           select 1 from pg_catalog.jsonb_array_elements(v_s->'drops') as d
           where pg_catalog.jsonb_typeof(d) <> 'object'
              or (select pg_catalog.count(*) from pg_catalog.jsonb_object_keys(d)) <> 2
              or not (d ?& array['load_grams','reps'])
              or pg_catalog.jsonb_typeof(d->'load_grams') <> 'number'
              or pg_catalog.jsonb_typeof(d->'reps') <> 'number'
              or (d->>'load_grams') !~ '^[0-9]{1,9}$'
              or (d->>'reps') !~ '^[0-9]{1,5}$'
              or (d->>'load_grams')::bigint > 100000000
              or (d->>'reps')::bigint not between 1 and 10000)
       then
         raise exception 'invalid drops' using errcode='22023';
       end if;
     end if;
     if v_s->>'status' = 'completed' then
       if not (v_s ? 'completed_at_utc')
          or pg_catalog.jsonb_typeof(v_s->'completed_at_utc') <> 'string'
          or (pg_catalog.jsonb_typeof(v_s->'reps') is distinct from 'number'
              and pg_catalog.jsonb_typeof(v_s->'duration_seconds') is distinct from 'number'
              and pg_catalog.jsonb_typeof(v_s->'distance_meters') is distinct from 'number')
       then
         raise exception 'completed set needs reps, duration or distance and time' using errcode='22023';
       end if;
     end if;
     if v_s->>'status' = 'completed'
        and pg_catalog.jsonb_typeof(v_s->'reps') = 'number'
        and pg_catalog.jsonb_typeof(v_e->'equipment') = 'string'
        and pg_catalog.length(pg_catalog.btrim(v_e->>'equipment')) > 0
        and not exists (
          select 1
          from pg_catalog.unnest(pg_catalog.string_to_array(v_e->>'equipment', ',')) as equipment_item(value)
          where pg_catalog.lower(pg_catalog.btrim(equipment_item.value)) = 'bodyweight'
        )
        and (
          pg_catalog.jsonb_typeof(v_s->'load_grams') is distinct from 'number'
          or (v_s->>'load_grams')::bigint <= 0
        )
     then
       raise exception 'weighted set requires positive load' using errcode='22023';
     end if;
     if v_s ? 'completed_at_utc' and pg_catalog.jsonb_typeof(v_s->'completed_at_utc') <> 'null' then
       if pg_catalog.jsonb_typeof(v_s->'completed_at_utc') <> 'string'
          or (v_s->>'completed_at_utc') !~
           '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$' then
         raise exception 'invalid set timestamp format' using errcode='22023';
       end if;
       v_at := (v_s->>'completed_at_utc')::timestamptz;
       if v_at < v_start then
         raise exception 'set before workout started' using errcode='22023';
       end if;
     end if;
     if v_working is not null and v_s->>'kind' = 'working'
        and v_s->>'status' = 'completed' then
       v_working := v_working + 1;
       if pg_catalog.jsonb_typeof(v_s->'reps') = 'number'
          and pg_catalog.jsonb_typeof(v_s->'load_grams') = 'number'
          and (v_s->>'load_grams')::bigint > 0 then
         v_loaded := v_loaded + 1;
         v_volume := coalesce(v_volume,0)
                       + (v_s->>'load_grams')::bigint * (v_s->>'reps')::bigint;
         if pg_catalog.jsonb_typeof(v_s->'drops') = 'array' then
           v_volume := v_volume + (
             select coalesce(pg_catalog.sum(
               (d->>'load_grams')::bigint * (d->>'reps')::bigint),0)::bigint
             from pg_catalog.jsonb_array_elements(v_s->'drops') as d);
         end if;
       end if;
     end if;
   end loop;
 end loop;
 if (select pg_catalog.count(*) <> pg_catalog.count(distinct (e->>'id')::uuid)
     from pg_catalog.jsonb_array_elements(p_payload->'exercises') as e) then
    raise exception 'duplicate exercise ID' using errcode='22023';
 end if;
 if (select pg_catalog.count(*) <> pg_catalog.count(distinct (s->>'id')::uuid)
     from pg_catalog.jsonb_array_elements(p_payload->'exercises') as e
     cross join lateral pg_catalog.jsonb_array_elements(e->'sets') as s) then
    raise exception 'duplicate set ID' using errcode='22023';
 end if;
 return pg_catalog.jsonb_build_object(
   'status',v_status,'working',v_working,'loaded',v_loaded,'volume',v_volume
 );
exception
 when invalid_text_representation or numeric_value_out_of_range
      or invalid_datetime_format or datetime_field_overflow
 then
   raise exception 'invalid numeric, UUID or timestamp value' using errcode='22023';
end;
$function$
;


revoke all on function northstar_private.validate_workout_v1(uuid,jsonb)
  from public,anon,authenticated;

-- Programs: an exercise snapshot's `input_mode` may also be `duration_load`
-- (weighted holds and carries for time) or `distance_load` (carries, sleds,
-- sprints), shared by the v1 and v2 program validators. Replaces
-- validate_program_workouts as defined in 20261130100000_program_routine_v2.sql;
-- only the accepted input modes change (and `create` becomes
-- `create or replace`). A distance_load row carries sets and rest only; the
-- phone enforces that, the server rules for targets are unchanged.
create or replace function northstar_private.validate_program_workouts(p_workouts jsonb)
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
        or v_x->>'input_mode' not in ('reps_load','duration','duration_load','distance_load')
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

commit;
