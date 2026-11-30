-- ADR-0019: synthetic, rolled-back pgTAP suite for routine programs (payload v2).
-- Run after all migrations through 20261130100000. Run: supabase test db
-- One connection: it cannot verify inter-session commit ordering.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(56);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000c1','routine-c@example.invalid'),
 ('00000000-0000-4000-8000-0000000000c2','routine-d@example.invalid');

create function pg_temp.try_sync(op uuid, pid uuid, rev bigint, act text, doc jsonb)
returns text language plpgsql security invoker as $$
begin
 perform public.sync_program(op,pid,rev,act,doc);
 return 'ok';
exception when others then
 return sqlstate;
end $$;
create function pg_temp.try_v2(doc jsonb)
returns text language plpgsql security definer as $$
begin
 perform northstar_private.validate_program_v2(doc);
 return 'ok';
exception when others then
 return sqlstate;
end $$;

-- Ids match the contract fixtures: kind 0 program, 1 workout, 2 row, 3 exercise.
create function pg_temp.id(kind int, n int) returns text language sql as $$
 select '00000000-0000-4000-8000-' || kind::text || lpad(to_hex(n), 11, '0')
$$;
create function pg_temp.wk(n int, name text default null) returns jsonb language sql as $$
 select jsonb_build_object('workout_id', pg_temp.id(1, n), 'name', coalesce(name, 'Workout ' || n),
  'description', '', 'exercises', jsonb_build_array(jsonb_build_object(
   'row_id', pg_temp.id(2, n), 'position', 0, 'target_sets', 3, 'target_reps_min', 8,
   'target_reps_max', 12, 'target_duration_seconds', null, 'rest_seconds', 60, 'notes', '',
   'exercise', jsonb_build_object('exercise_id', pg_temp.id(3, n), 'name', 'Move ' || n,
    'muscle_group', 'Chest', 'equipment', 'Barbell', 'movement_category', 'Push',
    'input_mode', 'reps_load', 'primary_muscles', jsonb_build_array('chest'),
    'secondary_muscles', '[]'::jsonb, 'is_built_in', false))))
$$;
create function pg_temp.v1(wks jsonb, days int[], pid int) returns jsonb language sql as $$
 select jsonb_build_object('schema_version', 1, 'program_id', pg_temp.id(0, pid), 'name', 'Routine',
  'description', '', 'source_id', 'custom', 'source_release', 0, 'first_day_weekday', 1,
  'days', (select jsonb_agg(jsonb_build_object('day_index', i - 1,
     'workout_id', case when days[i] = 0 then null else to_jsonb(pg_temp.id(1, days[i])) end)
     order by i) from generate_series(1, 7) i),
  'workouts', wks)
$$;
create function pg_temp.v2(wks jsonb, ord int[], pid int) returns jsonb language sql as $$
 select jsonb_build_object('schema_version', 2, 'program_id', pg_temp.id(0, pid), 'name', 'Routine',
  'description', '', 'source_id', 'custom', 'source_release', 0,
  'order', coalesce((select jsonb_agg(pg_temp.id(1, o) order by i) from unnest(ord) with ordinality t(o, i)), '[]'::jsonb),
  'workouts', wks)
$$;
-- Padded v1 program: 5 workouts of 100 rows; p_budget characters of notes are
-- spread over the rows to reach an exact payload size.
create function pg_temp.big_v1(p_budget int) returns jsonb language sql as $$
 select jsonb_set(pg_temp.v1('[]', array[1,2,3,4,5,0,0], 90), '{workouts}', (
  select jsonb_agg(jsonb_build_object(
   'workout_id', pg_temp.id(1, w), 'name', 'Bulk ' || w, 'description', '',
   'exercises', (select jsonb_agg(jsonb_build_object(
      'row_id', pg_temp.id(2, w * 1000 + i), 'position', i, 'target_sets', 3, 'target_reps_min', 8,
      'target_reps_max', 12, 'target_duration_seconds', null, 'rest_seconds', 60,
      'notes', repeat('x', least(1000, greatest(0, p_budget - ((w - 1) * 100 + i) * 1000))),
      'exercise', pg_temp.wk(1)->'exercises'->0->'exercise') order by i)
     from generate_series(0, 99) i)) order by w)
  from generate_series(1, 5) w))
$$;
-- Padded v1 program whose 30 workouts no day uses: conversion appends all 30
-- ids to order, so the stored v2 form can be larger than the v1 request.
create function pg_temp.big_unused_v1(p_budget int) returns jsonb language sql as $$
 select jsonb_set(pg_temp.v1('[]', array[0,0,0,0,0,0,0], 95), '{workouts}', (
  select jsonb_agg(jsonb_build_object(
   'workout_id', pg_temp.id(1, w), 'name', 'Bulk ' || w, 'description', '',
   'exercises', (select jsonb_agg(jsonb_build_object(
      'row_id', pg_temp.id(2, w * 1000 + i), 'position', i, 'target_sets', 3, 'target_reps_min', 8,
      'target_reps_max', 12, 'target_duration_seconds', null, 'rest_seconds', 60,
      'notes', repeat('x', least(1000, greatest(0, p_budget - ((w - 1) * 20 + i) * 1000))),
      'exercise', pg_temp.wk(1)->'exercises'->0->'exercise') order by i)
     from generate_series(0, 19) i)) order by w)
  from generate_series(1, 30) w))
$$;
create function pg_temp.sized_unused(p_target int) returns jsonb language sql as $$
 select pg_temp.big_unused_v1(p_target - octet_length(pg_temp.big_unused_v1(0)::text))
$$;
create function pg_temp.sized(p_target int) returns jsonb language sql as $$
 select pg_temp.big_v1(p_target - octet_length(pg_temp.big_v1(0)::text))
$$;

-- Privileges: the new helpers are private.
select is(has_function_privilege('anon','northstar_private.program_v1_to_v2(jsonb)','EXECUTE'),
 false,'anonymous cannot convert programs');
select is(has_function_privilege('authenticated','northstar_private.program_v1_to_v2(jsonb)','EXECUTE'),
 false,'signed-in users cannot convert programs directly');
select is(has_function_privilege('anon','northstar_private.validate_program_v2(jsonb)','EXECUTE'),
 false,'anonymous cannot call the v2 validator');
select is(has_function_privilege('authenticated','northstar_private.validate_program_v2(jsonb)','EXECUTE'),
 false,'signed-in users cannot call the v2 validator directly');
select is(has_function_privilege('anon','northstar_private.validate_program_workouts(jsonb)','EXECUTE'),
 false,'anonymous cannot call the workouts validator');
select is(has_function_privilege('authenticated','northstar_private.validate_program_workouts(jsonb)','EXECUTE'),
 false,'signed-in users cannot call the workouts validator directly');

-- v2 valid.
select is(pg_temp.try_v2(pg_temp.v2('[]', array[]::int[], 1)),'ok','empty routine accepted');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1)),'ok','one workout accepted');
select is(pg_temp.try_v2(pg_temp.v2((select jsonb_agg(pg_temp.wk(i) order by i) from generate_series(1,30) i),
 (select array_agg(i order by i) from generate_series(1,30) i), 1)),'ok','30 workouts accepted');

-- v2 invalid.
select is(pg_temp.try_v2(pg_temp.v2((select jsonb_agg(pg_temp.wk(i) order by i) from generate_series(1,31) i),
 (select array_agg(i order by i) from generate_series(1,31) i), 1)),'22023','31 workouts and order entries rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[1,1,2], 1)),'22023',
 'a duplicate order entry is rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1,99], 1)),'22023',
 'an order entry with no workout is rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[1], 1)),'22023',
 'a workout missing from order is rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1) || '{"days":[]}'),'22023',
 'a days key is rejected');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1) || '{"first_day_weekday":1}'),'22023',
 'a first_day_weekday key is rejected');
select is(pg_temp.try_v2(jsonb_set(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1),
 '{order,0}', to_jsonb(upper(pg_temp.id(1, 10))))
 || jsonb_build_object('workouts', jsonb_build_array(jsonb_set(pg_temp.wk(10), '{workout_id}', to_jsonb(pg_temp.id(1, 10)))))),
 '22023','an uppercase order id is rejected');
select is(pg_temp.try_v2(jsonb_set(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1),'{schema_version}','1')),
 '22023','schema_version 1 is not a v2 payload');
select is(pg_temp.try_v2(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1) || '{"extra":1}'),'22023',
 'an extra program key is rejected');
select is(pg_temp.try_v2(jsonb_set(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1),
 '{workouts,0,exercises,0,exercise,input_mode}','"seconds"')),'22023','the shared workout rules still apply');
select is(pg_temp.try_v2(jsonb_set(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 1),
 '{order}','"x"')),'22023','order must be an array');

-- Conversion cases (match contracts/program_backup/v2/conversion/*.json).
select is(northstar_private.program_v1_to_v2(pg_temp.v1(jsonb_build_array(pg_temp.wk(1,'A'), pg_temp.wk(2,'B')),
  array[1,0,2,0,1,0,0], 50)),
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1,'A'), pg_temp.wk(2,'B')), array[1,2], 50),'alternating_repeat');
select is(northstar_private.program_v1_to_v2(pg_temp.v1(
  jsonb_build_array(pg_temp.wk(1,'Push'), pg_temp.wk(2,'Pull'), pg_temp.wk(3,'Legs')), array[1,2,3,1,2,3,0], 51)),
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1,'Push'), pg_temp.wk(2,'Pull'), pg_temp.wk(3,'Legs')), array[1,2,3], 51),
 'ppl_six_day');
select is(northstar_private.program_v1_to_v2(pg_temp.v1('[]', array[0,0,0,0,0,0,0], 52)),
 pg_temp.v2('[]', array[]::int[], 52),'all_rest_empty');
select is(northstar_private.program_v1_to_v2(pg_temp.v1(
  jsonb_build_array(pg_temp.wk(1,'A'), pg_temp.wk(2,'B'), pg_temp.wk(3,'C')), array[0,3,0,1,0,0,0], 53)),
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1,'A'), pg_temp.wk(2,'B'), pg_temp.wk(3,'C')), array[3,1,2], 53),
 'unused_workout_appended');
select is(northstar_private.program_v1_to_v2(jsonb_set(
  pg_temp.v1((select jsonb_agg(pg_temp.wk(i) order by i) from generate_series(1,7) i), array[7,6,5,4,3,2,1], 54),
  '{days}', (select jsonb_agg(d order by (d->>'day_index')::int desc)
    from jsonb_array_elements(pg_temp.v1('[]', array[7,6,5,4,3,2,1], 54)->'days') d))),
 pg_temp.v2((select jsonb_agg(pg_temp.wk(i) order by i) from generate_series(1,7) i), array[7,6,5,4,3,2,1], 54),
 'seven_distinct (days listed out of order)');
select is(northstar_private.program_v1_to_v2(pg_temp.v1(jsonb_build_array(pg_temp.wk(1,'A'), pg_temp.wk(2,'B')),
  array[0,2,1,0,0,0,0], 55)),
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1,'A'), pg_temp.wk(2,'B')), array[2,1], 55),'rest_first_day');

select is(northstar_private.program_v1_to_v2(pg_temp.v1(
  (select jsonb_agg(pg_temp.wk(i) order by i) from generate_series(1,10) i), array[0,0,0,0,0,0,0], 57)),
 pg_temp.v2((select jsonb_agg(pg_temp.wk(i) order by i) from generate_series(1,10) i),
  (select array_agg(i order by i) from generate_series(1,10) i), 57),'many_unused_grows');

-- Uppercase workout ids in workouts and days convert to a lowercase order that
-- passes the v2 validator (ids 10 and 11 end in hex letters a and b).
create function pg_temp.upper_v1() returns jsonb language sql as $$
 select replace(replace(pg_temp.v1(jsonb_build_array(pg_temp.wk(10), pg_temp.wk(11)),
   array[11,0,10,0,0,0,0], 56)::text,
   pg_temp.id(1, 10), upper(pg_temp.id(1, 10))), pg_temp.id(1, 11), upper(pg_temp.id(1, 11)))::jsonb
$$;
select is(northstar_private.program_v1_to_v2(pg_temp.upper_v1())->'order',
 to_jsonb(array[pg_temp.id(1, 11), pg_temp.id(1, 10)]),
 'uppercase v1 workout ids convert to a lowercase order');
select is(pg_temp.try_v2(northstar_private.program_v1_to_v2(pg_temp.upper_v1())),'ok',
 'the converted uppercase-id program passes the v2 validator');

-- v1 writes are stored as v2.
set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated","is_anonymous":false}',true);
select is(public.sync_program('00000000-0000-4000-8000-0000000c0001', pg_temp.id(0, 60)::uuid, 0, 'upsert',
 pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[1,0,2,0,1,0,0], 60))->>'result','applied',
 'a v1 upsert is accepted');
select is((select payload from public.program_records where program_id = pg_temp.id(0, 60)::uuid),
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[1,2], 60),'the v1 upsert is stored as v2');
select is((select server_revision from public.program_records where program_id = pg_temp.id(0, 60)::uuid),
 1::bigint,'the first v1 write is revision 1');
select is(public.sync_program('00000000-0000-4000-8000-0000000c0001', pg_temp.id(0, 60)::uuid, 0, 'upsert',
 pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[1,0,2,0,1,0,0], 60))->>'replay','true',
 'a v1 retry with the same operation id replays');
select is(public.sync_program('00000000-0000-4000-8000-0000000c0002', pg_temp.id(0, 60)::uuid, 1, 'upsert',
 pg_temp.v2(jsonb_build_array(pg_temp.wk(2), pg_temp.wk(1)), array[2,1], 60))->>'result','applied',
 'a v2 upsert is accepted');
select is((select payload->'order' from public.program_records where program_id = pg_temp.id(0, 60)::uuid),
 to_jsonb(array[pg_temp.id(1, 2), pg_temp.id(1, 1)]),'the v2 order is kept as sent');
select is((select server_revision from public.program_records where program_id = pg_temp.id(0, 60)::uuid),
 2::bigint,'a v2 write advances the revision by 1');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000c0003', pg_temp.id(0, 61)::uuid, 0, 'upsert',
 jsonb_set(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 61), '{schema_version}', '3')),'22023',
 'schema_version 3 is rejected');
select throws_ok($$select public.sync_program('00000000-0000-4000-8000-0000000c0003',
 '00000000-0000-4000-8000-000000000061', 0, 'upsert',
 jsonb_set(pg_temp.v2(jsonb_build_array(pg_temp.wk(1)), array[1], 61), '{schema_version}', '3'))$$,
 '22023','unsupported program schema_version','schema_version 3 names the reason');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000c0004', pg_temp.id(0, 61)::uuid, 0, 'upsert',
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[1], 61)),'22023',
 'an invalid v2 order is rejected by sync_program');

-- A v1 request within 512 KiB whose conversion exceeds it is rejected, nothing stored.
select is(octet_length(pg_temp.sized_unused(524288)::text),524288,'unused-workouts helper builds exactly 512 KiB');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000c0005', pg_temp.id(0, 95)::uuid, 0, 'upsert',
 pg_temp.sized_unused(524288)),'22023','a v1 payload whose conversion exceeds 512 KiB is rejected');
select is((select count(*) from public.program_records where program_id = pg_temp.id(0, 95)::uuid),
 0::bigint,'and nothing is stored for it');

-- Feed and lookup return v2.
select is((select (c->'payload'->>'schema_version')::int from jsonb_array_elements(
  public.get_program_changes(0, 10)->'changes') c where c->>'program_id' = pg_temp.id(0, 60)),
 2,'the change feed returns v2');
select is((public.get_program_for_resolution(pg_temp.id(0, 60)::uuid)->'change'->'payload'->>'schema_version')::int,
 2,'the resolution lookup returns v2');

-- The migration's one-time conversion of stored rows (as the table owner).
reset role;
insert into northstar_private.program_owner_cursors(user_id, last_seq)
 values ('00000000-0000-4000-8000-0000000000c2', 5);
insert into public.program_records(user_id, program_id, payload, server_revision, server_change_seq, updated_at)
 values ('00000000-0000-4000-8000-0000000000c2', pg_temp.id(0, 70)::uuid,
  pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[2,0,1,0,0,0,0], 70), 3, 4,
  '2026-01-01 00:00:00+00');
insert into public.program_records(user_id, program_id, payload, server_revision, server_change_seq, deleted_at, updated_at)
 values ('00000000-0000-4000-8000-0000000000c2', pg_temp.id(0, 71)::uuid, null, 2, 5, now(),
  '2026-01-02 00:00:00+00');
-- A receipt written before the migration: the hash is over the request as sent (v1).
insert into public.program_sync_operations(user_id, operation_id, request_sha256, program_id,
 server_revision, server_change_seq)
 values ('00000000-0000-4000-8000-0000000000c2', '00000000-0000-4000-8000-0000000c0070',
  sha256(convert_to(jsonb_build_array(pg_temp.id(0, 70)::uuid, 2::bigint, 'upsert',
   pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[2,0,1,0,0,0,0], 70))::text, 'UTF8')),
  pg_temp.id(0, 70)::uuid, 3, 4);

update public.program_records set payload = northstar_private.program_v1_to_v2(payload)
 where payload is not null and payload->'schema_version' = '1'::jsonb;

select is((select payload from public.program_records where program_id = pg_temp.id(0, 70)::uuid),
 pg_temp.v2(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[2,1], 70),'a stored v1 row is converted');
select is((select (server_revision, server_change_seq, updated_at) from public.program_records
 where program_id = pg_temp.id(0, 70)::uuid), (3::bigint, 4::bigint, '2026-01-01 00:00:00+00'::timestamptz),
 'conversion keeps revision, change sequence and updated_at');
select is((select (payload is null and deleted_at is not null and server_revision = 2
  and updated_at = '2026-01-02 00:00:00+00') from public.program_records where program_id = pg_temp.id(0, 71)::uuid),
 true,'a tombstone is untouched by the conversion');
select is((select count(*) from public.program_records where payload->'schema_version' = '1'::jsonb),
 0::bigint,'no stored v1 payload remains');

set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000c2","role":"authenticated","is_anonymous":false}',true);
select is(public.sync_program('00000000-0000-4000-8000-0000000c0070', pg_temp.id(0, 70)::uuid, 2, 'upsert',
 pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[2,0,1,0,0,0,0], 70))->>'replay','true',
 'a v1 operation first sent before the migration replays after it');
select is((public.sync_program('00000000-0000-4000-8000-0000000c0070', pg_temp.id(0, 70)::uuid, 2, 'upsert',
 pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2)), array[2,0,1,0,0,0,0], 70))->>'revision')::bigint,
 3::bigint,'the replay reports the stored result');
select is(public.sync_program('00000000-0000-4000-8000-0000000c0071', pg_temp.id(0, 70)::uuid, 3, 'upsert',
 pg_temp.v1(jsonb_build_array(pg_temp.wk(1), pg_temp.wk(2), pg_temp.wk(3)), array[2,0,1,0,3,0,0], 70))->>'result',
 'applied','a v1 upsert at a pre-migration revision still applies');
select is((select payload->'order' from public.program_records where program_id = pg_temp.id(0, 70)::uuid),
 to_jsonb(array[pg_temp.id(1, 2), pg_temp.id(1, 1), pg_temp.id(1, 3)]),'and is stored as v2');
select is((select server_revision from public.program_records where program_id = pg_temp.id(0, 70)::uuid),
 4::bigint,'at revision 4');

-- Size: a 512 KiB v1 payload is accepted and its stored v2 form stays within the cap.
select is(octet_length(pg_temp.sized(524288)::text),524288,'size helper builds exactly 512 KiB');
select is(public.sync_program('00000000-0000-4000-8000-0000000c0072', pg_temp.id(0, 90)::uuid, 0, 'upsert',
 pg_temp.sized(524288))->>'result','applied','a 512 KiB v1 payload is accepted');
select ok((select octet_length(payload::text) <= 524288 and payload->'schema_version' = '2'::jsonb
 from public.program_records where program_id = pg_temp.id(0, 90)::uuid),
 'its stored v2 form is at most 512 KiB');

select * from finish();
rollback;
