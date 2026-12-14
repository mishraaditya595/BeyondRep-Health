-- Carry, sled and sprint logging: programs whose exercise snapshots use the
-- duration_load and distance_load input modes. Synthetic, rolled-back pgTAP.
-- Run: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(13);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000e1','routine-carry@example.invalid');

create function pg_temp.try_v2(doc jsonb)
returns text language plpgsql security definer as $$
begin
 perform northstar_private.validate_program_v2(doc);
 return 'ok';
exception when others then
 return sqlstate;
end $$;
create function pg_temp.try_v1(doc jsonb)
returns text language plpgsql security definer as $$
begin
 perform northstar_private.validate_program_v1(doc);
 return 'ok';
exception when others then
 return sqlstate;
end $$;

-- Ids match the contract fixture carry_and_sled_rows.json: kind 0 program,
-- 1 workout, 2 row, 3 exercise.
create function pg_temp.id(kind int, n int) returns text language sql as $$
 select '00000000-0000-4000-8000-' || kind::text || lpad(to_hex(n), 11, '0')
$$;
-- One exercise row; p_mode is the snapshot input_mode, p_seconds the target
-- seconds (reps targets are always null here).
create function pg_temp.row(n int, p_mode text, p_seconds int,
  p_name text default null, p_equipment text default 'Dumbbell') returns jsonb language sql as $$
 select jsonb_build_object('row_id', pg_temp.id(2, n), 'position', n - 1, 'target_sets', 3,
  'target_reps_min', null, 'target_reps_max', null,
  'target_duration_seconds', p_seconds, 'rest_seconds', 90, 'notes', '',
  'exercise', jsonb_build_object('exercise_id', pg_temp.id(3, n), 'name', coalesce(p_name, 'Move ' || n),
   'muscle_group', 'Forearms', 'equipment', p_equipment, 'movement_category', 'Carry',
   'input_mode', p_mode, 'primary_muscles', jsonb_build_array('forearms'),
   'secondary_muscles', '[]'::jsonb, 'is_built_in', false))
$$;
create function pg_temp.wk(p_rows jsonb) returns jsonb language sql as $$
 select jsonb_build_object('workout_id', pg_temp.id(1, 1), 'name', 'Carries and sleds',
  'description', '', 'exercises', p_rows)
$$;
create function pg_temp.v2(p_rows jsonb) returns jsonb language sql as $$
 select jsonb_build_object('schema_version', 2, 'program_id', pg_temp.id(0, 1), 'name', 'Strongman',
  'description', '', 'source_id', 'custom', 'source_release', 0,
  'order', jsonb_build_array(pg_temp.id(1, 1)), 'workouts', jsonb_build_array(pg_temp.wk(p_rows)))
$$;
create function pg_temp.v1(p_rows jsonb) returns jsonb language sql as $$
 select jsonb_build_object('schema_version', 1, 'program_id', pg_temp.id(0, 1), 'name', 'Strongman',
  'description', '', 'source_id', 'custom', 'source_release', 0, 'first_day_weekday', 1,
  'days', (select jsonb_agg(jsonb_build_object('day_index', i,
     'workout_id', case when i = 0 then to_jsonb(pg_temp.id(1, 1)) else 'null'::jsonb end)
     order by i) from generate_series(0, 6) i),
  'workouts', jsonb_build_array(pg_temp.wk(p_rows)))
$$;
-- A weighted hold for 30 s and a sled push prescribed as sets and rest only.
create function pg_temp.carry_rows() returns jsonb language sql as $$
 select jsonb_build_array(pg_temp.row(1, 'duration_load', 30, 'Farmer hold'),
  pg_temp.row(2, 'distance_load', null, 'Sled push', 'Other'))
$$;

select is(pg_temp.try_v2(pg_temp.v2(pg_temp.carry_rows())),'ok',
 'v2 program with a duration_load row and a distance_load row accepted');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'duration_load', null)))),'ok',
 'duration_load row without a seconds target accepted');
select is(pg_temp.try_v1(pg_temp.v1(pg_temp.carry_rows())),'ok',
 'v1 program with the new modes accepted (shared workouts rules)');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'reps_load', null),
  pg_temp.row(2, 'duration', 45)))),'ok','reps_load and duration rows still accepted');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'timed', 30)))),'22023',
 '"timed" input mode rejected');
select throws_ok($$select northstar_private.validate_program_v2(
  pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'timed', 30))))$$,
 '22023','invalid exercise snapshot values','"timed" names the snapshot rule');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'reps', null)))),'22023',
 'the unused "reps" mode is still rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'Distance_Load', null)))),'22023',
 'input modes are case sensitive');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(jsonb_set(pg_temp.row(1, 'distance_load', null),
  '{exercise,input_mode}', '1')))),'22023','a non-string input mode is rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.row(1, 'distance_load', null)
  || '{"target_distance_meters":20}'::jsonb))),'22023',
 'a row with a target_distance_meters key is rejected (row keys are an allowlist)');

set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000e1","role":"authenticated","is_anonymous":false}',true);
select is(public.sync_program('00000000-0000-4000-8000-0000000e0001', pg_temp.id(0, 1)::uuid, 0, 'upsert',
 pg_temp.v2(pg_temp.carry_rows()))->>'result','applied','sync_program stores a program with the new modes');
select is((select payload from public.program_records where program_id = pg_temp.id(0, 1)::uuid),
 pg_temp.v2(pg_temp.carry_rows()),'the stored payload is the v2 payload as sent');
select is(has_function_privilege('authenticated','northstar_private.validate_program_workouts(jsonb)','EXECUTE'),
 false,'signed-in users cannot call the workouts validator directly');

select * from finish();
rollback;
