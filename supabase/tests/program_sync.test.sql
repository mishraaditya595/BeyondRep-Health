-- ADR-0017: synthetic, rolled-back pgTAP suite for program backup.
-- Run after all migrations through 20261130100000 (v1 writes are accepted and stored as v2, ADR-0019). Run: supabase test db
-- One connection: it cannot verify inter-session commit ordering.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(134);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000a1','program-a@example.invalid'),
 ('00000000-0000-4000-8000-0000000000b2','program-b@example.invalid');

create function pg_temp.try_sync(op uuid, pid uuid, rev bigint, act text, doc jsonb)
returns text language plpgsql security invoker as $$
begin
 perform public.sync_program(op,pid,rev,act,doc);
 return 'ok';
exception when others then
 return sqlstate;
end $$;
create function pg_temp.try_validate(doc jsonb)
returns text language plpgsql security definer as $$
begin
 perform northstar_private.validate_program_v1(doc);
 return 'ok';
exception when others then
 return sqlstate;
end $$;
create function pg_temp.try_dml(query text)
returns text language plpgsql security invoker as $$
begin
 execute query;
 return 'ok';
exception when others then
 return sqlstate;
end $$;
create function pg_temp.try_feed(c bigint, n integer)
returns text language plpgsql security invoker as $$
begin
 perform public.get_program_changes(c,n);
 return 'ok';
exception when others then
 return sqlstate;
end $$;
create function pg_temp.try_lookup(p uuid)
returns text language plpgsql security invoker as $$
begin
 perform public.get_program_for_resolution(p);
 return 'ok';
exception when others then
 return sqlstate;
end $$;

-- Valid base program: Day 1 and Day 5 use Push, Day 3 uses a timed workout.
create function pg_temp.fx() returns jsonb language sql as $$
 select '{"schema_version":1,"program_id":"00000000-0000-4000-8000-00000000a001","name":"Push Pull","description":"","source_id":"custom","source_release":0,"first_day_weekday":1,"days":[{"day_index":0,"workout_id":"00000000-0000-4000-8000-00000000a101"},{"day_index":1,"workout_id":null},{"day_index":2,"workout_id":"00000000-0000-4000-8000-00000000a102"},{"day_index":3,"workout_id":null},{"day_index":4,"workout_id":"00000000-0000-4000-8000-00000000a101"},{"day_index":5,"workout_id":null},{"day_index":6,"workout_id":null}],"workouts":[{"workout_id":"00000000-0000-4000-8000-00000000a101","name":"Push","description":"","exercises":[{"row_id":"00000000-0000-4000-8000-00000000a201","position":0,"target_sets":3,"target_reps_min":8,"target_reps_max":12,"target_duration_seconds":null,"rest_seconds":90,"notes":"","exercise":{"exercise_id":"builtin.v1.bench_press","name":"Bench press","muscle_group":"Chest","equipment":"Barbell","movement_category":"Push","input_mode":"reps_load","primary_muscles":["chest"],"secondary_muscles":["triceps"],"is_built_in":true}}]},{"workout_id":"00000000-0000-4000-8000-00000000a102","name":"Plank day","description":"Core","exercises":[{"row_id":"00000000-0000-4000-8000-00000000a202","position":0,"target_sets":3,"target_reps_min":null,"target_reps_max":null,"target_duration_seconds":45,"rest_seconds":null,"notes":"hold","exercise":{"exercise_id":"00000000-0000-4000-8000-00000000a301","name":"Plank","muscle_group":"Core","equipment":"None","movement_category":"Core","input_mode":"duration","primary_muscles":[],"secondary_muscles":[],"is_built_in":false}}]}]}'::jsonb
$$;
-- Bulk rows: 4 extra workouts of 100 rows; p_budget characters of notes are
-- spread over the rows (1000 per row) to reach an exact payload size.
create function pg_temp.big_doc(p_budget int) returns jsonb language sql as $$
 select jsonb_set(pg_temp.fx(), '{workouts}', (pg_temp.fx()->'workouts') || (
  select jsonb_agg(jsonb_build_object(
   'workout_id', '00000000-0000-4000-8000-' || lpad(to_hex(4096 + w), 12, '0'),
   'name', 'Bulk ' || w, 'description', '',
   'exercises', (select jsonb_agg(jsonb_build_object(
      'row_id', '00000000-0000-4000-8000-' || lpad(to_hex(65536 + w * 100 + i), 12, '0'),
      'position', i, 'target_sets', 3, 'target_reps_min', 8, 'target_reps_max', 12,
      'target_duration_seconds', null, 'rest_seconds', 60,
      'notes', repeat('x', least(1000, greatest(0, p_budget - (w * 100 + i) * 1000))),
      'exercise', pg_temp.fx()->'workouts'->0->'exercises'->0->'exercise') order by i)
     from generate_series(0, 99) i)) order by w)
  from generate_series(0, 3) w))
$$;
create function pg_temp.sized(p_target int) returns jsonb language sql as $$
 select pg_temp.big_doc(p_target - octet_length(pg_temp.big_doc(0)::text))
$$;

select is(has_function_privilege('anon','public.sync_program(uuid,uuid,bigint,text,jsonb)','EXECUTE'),
 false,'anonymous cannot call sync_program');
select is(has_function_privilege('anon','public.get_program_changes(bigint,integer,uuid)','EXECUTE'),
 false,'anonymous cannot read the program feed');
select is(has_function_privilege('anon','public.get_program_for_resolution(uuid)','EXECUTE'),
 false,'anonymous cannot look up a program');
select is(has_function_privilege('authenticated','public.sync_program(uuid,uuid,bigint,text,jsonb)','EXECUTE'),
 true,'signed-in users can call sync_program');
select is(has_function_privilege('authenticated','northstar_private.validate_program_v1(jsonb)','EXECUTE'),
 false,'signed-in users cannot call the validator directly');
select is(has_function_privilege('authenticated','northstar_private.rotate_program_restore_epoch()','EXECUTE'),
 false,'signed-in users cannot rotate the program epoch');
select is(has_function_privilege('authenticated','northstar_private.prune_expired_program_receipts(timestamptz)','EXECUTE'),
 false,'signed-in users cannot run the receipt purge');
select ok((select relrowsecurity from pg_class where oid='public.program_records'::regclass),
 'program records RLS enabled');
select ok((select relrowsecurity from pg_class where oid='public.program_sync_operations'::regclass),
 'program receipts RLS enabled');
select is(has_table_privilege('authenticated','public.program_records','INSERT'),false,'no direct insert');
select is(has_table_privilege('authenticated','public.program_records','UPDATE'),false,'no direct update');
select is(has_table_privilege('authenticated','public.program_records','DELETE'),false,'no direct delete');
select is(has_table_privilege('authenticated','public.program_sync_operations','SELECT'),false,
 'receipts are not readable by clients');
select is(has_table_privilege('authenticated','northstar_private.program_owner_cursors','SELECT'),false,
 'private owner counter is not readable by clients');
select is(has_table_privilege('authenticated','northstar_private.program_restore_epoch','SELECT'),false,
 'private restore epoch is not readable by clients');

set local role authenticated;
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx()),'28000','missing identity denied');
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated","is_anonymous":true}',true);
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx()),'28000','anonymous session denied');
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated","is_anonymous":false}',true);

select is(public.sync_program('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx())->>'result','applied','first version applied');
select is((select server_revision from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),1::bigint,'server revision 1');
select is(public.sync_program('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx())->>'replay','true','exact replay returns the original ack');
select is((public.sync_program('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx())->>'revision')::bigint,1::bigint,'replay reports the original revision');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-00000000a001',
 0,'upsert',jsonb_set(pg_temp.fx(),'{name}','"Changed"')),'22023',
 'same operation id with different content is a validation error');
select is(public.sync_program('00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx())->>'result','conflict','wrong expected revision gives a conflict');
select is((public.sync_program('00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-00000000a001',
 0,'upsert',pg_temp.fx())->>'revision')::bigint,1::bigint,'conflict reports the server revision');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000013','00000000-0000-4000-8000-00000000a001',
 0,'upsert',jsonb_set(pg_temp.fx(),'{name}','""')),'22023',
 'a stale invalid write is a validation error, not a conflict');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000014','00000000-0000-4000-8000-00000000a999',
 0,'upsert',pg_temp.fx()),'22023','payload program id must match the argument');
select is(public.sync_program('00000000-0000-4000-8000-000000000015','00000000-0000-4000-8000-00000000a001',
 1,'upsert',jsonb_set(pg_temp.fx(),'{name}','"Push Pull v2"'))->>'result','applied','matching revision updates');
select is((select server_revision from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),2::bigint,'server revision 2');
select is((select payload->>'name' from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),'Push Pull v2','latest payload stored');
select is((select payload->'schema_version' from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),'2'::jsonb,'a v1 upsert is stored as v2');
select is((select payload->'order' from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),
 '["00000000-0000-4000-8000-00000000a101","00000000-0000-4000-8000-00000000a102"]'::jsonb,
 'the stored order is the v2 conversion of the v1 days (first day first, repeats dropped)');
select is(public.sync_program('00000000-0000-4000-8000-000000000016','00000000-0000-4000-8000-00000000a077',
 0,'delete',null)->>'result','conflict','deleting an unknown program is not applied');
select is((select count(*) from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a077'),0::bigint,'no phantom tombstone');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000017','00000000-0000-4000-8000-00000000a001',
 2,'delete',pg_temp.fx()),'22023','a delete with a payload is rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000018','00000000-0000-4000-8000-00000000a001',
 2,'rename',null),'22023','unknown action rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000019','00000000-0000-4000-8000-00000000a001',
 2,'upsert',null),'22023','an upsert without a payload is rejected');

-- Shape limits. Each must be a validation error (22023).
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{days}',(pg_temp.fx()->'days') || '{"day_index":6,"workout_id":null}'::jsonb)),
 '22023','8 days rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{days}',(pg_temp.fx()->'days') - 6)),'22023','6 days rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{days,1,day_index}','0')),'22023','duplicate day_index rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{days,1,day_index}','7')),'22023','day_index 7 rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{days,1,workout_id}','"00000000-0000-4000-8000-00000000ffff"')),
 '22023','a day naming a workout missing from the payload is rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts}',(pg_temp.fx()->'workouts') || (
  select jsonb_agg(jsonb_set(jsonb_set(pg_temp.fx()->'workouts'->0,
   '{workout_id}',to_jsonb('00000000-0000-4000-8000-' || lpad(to_hex(4096 + i),12,'0'))),
   '{exercises,0,row_id}',to_jsonb('00000000-0000-4000-8000-' || lpad(to_hex(65536 + i),12,'0'))))
  from generate_series(1,28) i))),'ok','30 workouts accepted');
select is((select server_revision from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),3::bigint,'30 workouts were applied at revision 3');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts}',(pg_temp.fx()->'workouts') || (
  select jsonb_agg(jsonb_set(jsonb_set(pg_temp.fx()->'workouts'->0,
   '{workout_id}',to_jsonb('00000000-0000-4000-8000-' || lpad(to_hex(4096 + i),12,'0'))),
   '{exercises,0,row_id}',to_jsonb('00000000-0000-4000-8000-' || lpad(to_hex(65536 + i),12,'0'))))
  from generate_series(1,29) i))),'22023','31 workouts rejected');
-- A program whose days are all rest holds 0 workouts.
select is(pg_temp.try_validate(jsonb_set(jsonb_set(pg_temp.fx(),'{workouts}','[]'),'{days}',
 (select jsonb_agg(jsonb_build_object('day_index',i,'workout_id',null) order by i) from generate_series(0,6) i))),
 'ok','0 workouts with seven rest days accepted');
select is(pg_temp.try_validate(jsonb_set(pg_temp.fx(),'{workouts}','[]')),'22023',
 '0 workouts with days that name a workout rejected');
-- Identifiers: hyphenated 8-4-4-4-12 only (what the phone decoder requires).
select is(pg_temp.try_validate(jsonb_set(pg_temp.fx(),'{program_id}','"{00000000-0000-4000-8000-00000000a001}"')),
 '22023','braced program id rejected');
select is(pg_temp.try_validate(jsonb_set(pg_temp.fx(),'{program_id}','"0000000000004000800000000000a001"')),
 '22023','program id without hyphens rejected');
select is(pg_temp.try_validate(jsonb_set(jsonb_set(jsonb_set(pg_temp.fx(),'{workouts,0,workout_id}','"{00000000-0000-4000-8000-00000000a101}"'),
 '{days,0,workout_id}','"{00000000-0000-4000-8000-00000000a101}"'),'{days,4,workout_id}','"{00000000-0000-4000-8000-00000000a101}"')),
 '22023','braced workout id rejected');
select is(pg_temp.try_validate(jsonb_set(jsonb_set(jsonb_set(pg_temp.fx(),'{workouts,0,workout_id}','"0000000000004000800000000000a101"'),
 '{days,0,workout_id}','"0000000000004000800000000000a101"'),'{days,4,workout_id}','"0000000000004000800000000000a101"')),
 '22023','workout id without hyphens rejected');
select is(pg_temp.try_validate(jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,row_id}','"{00000000-0000-4000-8000-00000000a201}"')),
 '22023','braced row id rejected');
select is(pg_temp.try_validate(jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,row_id}','"0000000000004000800000000000a201"')),
 '22023','row id without hyphens rejected');
select is(pg_temp.try_validate(jsonb_set(pg_temp.fx(),'{days,0,workout_id}','"0000000000004000800000000000a101"')),
 '22023','day workout id without hyphens rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises}',(
  select jsonb_agg(jsonb_set(pg_temp.fx()->'workouts'->0->'exercises'->0,'{row_id}',
   to_jsonb('00000000-0000-4000-8000-' || lpad(to_hex(65536 + i),12,'0'))))
  from generate_series(1,101) i))),'22023','101 exercises rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises}','[]')),'22023','a workout with no exercises rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,1,exercises,0,target_reps_min}','5')),'22023',
 'reps together with duration rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,target_reps_min}','12'),
  '{workouts,0,exercises,0,target_reps_max}','8')),'22023','reps maximum below minimum rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,target_sets}','31')),'22023','31 sets rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,rest_seconds}','3601')),'22023','rest above 3600 rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,notes}',to_jsonb(repeat('n',1001)))),'22023',
 'notes over 1000 rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{name}',to_jsonb(repeat('n',101)))),'22023','name over 100 rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{first_day_weekday}','8')),'22023','weekday 8 rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,exercise,input_mode}','"timed"')),'22023',
 'unknown input mode rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 pg_temp.fx() || '{"x":1}'::jsonb),'22023','extra program key rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{days,0,x}','1')),'22023','extra day key rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,x}','1')),'22023','extra workout key rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,x}','1')),'22023','extra row key rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 jsonb_set(pg_temp.fx(),'{workouts,0,exercises,0,exercise,x}','1')),'22023','extra exercise key rejected');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',2,'upsert',
 pg_temp.fx() - 'description'),'22023','missing program key rejected');
select is(octet_length(pg_temp.sized(524288)::text),524288,'size helper builds exactly 512 KiB');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',3,'upsert',
 pg_temp.sized(524288)),'ok','exactly 512 KiB accepted');
select is((select server_revision from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),4::bigint,'512 KiB was applied at revision 4');
select is(pg_temp.try_sync(gen_random_uuid(),'00000000-0000-4000-8000-00000000a001',4,'upsert',
 pg_temp.sized(524289)),'22023','512 KiB plus one byte rejected');

-- Tombstone behaviour on a second program owned by A.
select is(public.sync_program('00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-00000000a002',
 0,'upsert',jsonb_set(pg_temp.fx(),'{program_id}','"00000000-0000-4000-8000-00000000a002"'))->>'result',
 'applied','second program applied');
select is(public.sync_program('00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-00000000a002',
 1,'delete',null)->>'result','applied','delete with the matching revision applies');
select is((select payload is null and deleted_at is not null from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a002'),true,'tombstone has no payload');
select is((select server_revision from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a002'),2::bigint,'delete advanced the revision');
select is(public.sync_program('00000000-0000-4000-8000-000000000023','00000000-0000-4000-8000-00000000a002',
 2,'upsert',jsonb_set(pg_temp.fx(),'{program_id}','"00000000-0000-4000-8000-00000000a002"'))->>'reason',
 'deleted','upsert after delete is a deleted conflict');
select is(public.sync_program('00000000-0000-4000-8000-000000000024','00000000-0000-4000-8000-00000000a002',
 0,'upsert',jsonb_set(pg_temp.fx(),'{program_id}','"00000000-0000-4000-8000-00000000a002"'))->>'reason',
 'deleted','upsert at revision 0 after delete is still a deleted conflict');
select is(public.sync_program('00000000-0000-4000-8000-000000000025','00000000-0000-4000-8000-00000000a002',
 2,'delete',null)->>'result','applied','a repeated delete on a tombstone is applied');
select is(public.sync_program('00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-00000000a002',
 1,'delete',null)->>'replay','true','the original delete replays its ack');
reset role;
select is((select count(*) from public.program_sync_operations
 where request_sha256 is not null and octet_length(request_sha256) = 32),
 (select count(*) from public.program_sync_operations),'receipts hold a SHA-256 hash only');
select is((select count(*) from information_schema.columns
 where table_schema='public' and table_name='program_sync_operations'
   and column_name in ('payload','request_payload')),0::bigint,'receipts never hold the payload');
set local role authenticated;

-- Owner separation: B cannot see or write A's programs.
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000b2","role":"authenticated","is_anonymous":false}',true);
select is((select count(*) from public.program_records),0::bigint,'B cannot read A rows through the table');
select is(pg_temp.try_dml($$delete from public.program_records$$),'42501','B cannot delete rows directly');
select is(pg_temp.try_dml($$update public.program_records set deleted_at = null$$),'42501','B cannot update rows directly');
select is(public.sync_program('00000000-0000-4000-8000-000000000031','00000000-0000-4000-8000-00000000a001',
 4,'upsert',jsonb_set(pg_temp.fx(),'{name}','"B edit"'))->>'result','conflict',
 'B cannot update A program id (B has no such program)');
select is(public.sync_program('00000000-0000-4000-8000-000000000032','00000000-0000-4000-8000-00000000a001',
 0,'upsert',jsonb_set(pg_temp.fx(),'{name}','"B owns this id too"'))->>'result','applied',
 'B can use the same program uuid independently');
select is((select payload->>'name' from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001'),'B owns this id too','B sees only its own row');
select is((public.get_program_for_resolution('00000000-0000-4000-8000-00000000a002')->'change')::text,'null',
 'B cannot look up A tombstone');
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated","is_anonymous":false}',true);
select ok((select payload->>'name' from public.program_records
 where program_id='00000000-0000-4000-8000-00000000a001') <> 'B owns this id too',
 'A row was not changed by B');

-- Lookup.
select is(pg_temp.try_lookup(null),'22023','null program id rejected');
select is((public.get_program_for_resolution('00000000-0000-4000-8000-00000000a001')->'change'->>'server_revision')::bigint,
 4::bigint,'lookup returns the current revision');
select is((public.get_program_for_resolution('00000000-0000-4000-8000-00000000a002')->'change'->>'deleted')::boolean,
 true,'lookup exposes the deletion marker');
select is((public.get_program_for_resolution('00000000-0000-4000-8000-00000000a002')->'change'->'payload')::text,'null',
 'deleted payload redacted in the lookup');
select is((public.get_program_for_resolution('00000000-0000-4000-8000-00000000ffff')->'change')::text,'null',
 'unknown program has no data');
select ok((public.get_program_for_resolution('00000000-0000-4000-8000-00000000a001')->>'cursor_epoch')::uuid is not null,
 'lookup includes the epoch');

-- Feed: A has two programs (a001 at seq of its last write, a002 tombstone).
select is(pg_temp.try_feed(-1,1),'22023','negative cursor denied');
select is(pg_temp.try_feed(0,0),'22023','zero limit denied');
select is(pg_temp.try_feed(0,201),'22023','limit above 200 denied');
select is(pg_temp.try_feed(0,200),'ok','limit 200 allowed');
select set_config('northstar.program_epoch',public.get_program_changes()->>'cursor_epoch',true);
select is(pg_catalog.jsonb_array_length(public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->'changes'),
 2,'feed returns the current state of both programs');
select is((public.get_program_changes(0,1,current_setting('northstar.program_epoch')::uuid)->>'has_more')::boolean,
 true,'page limit leaves a next page');
select is(pg_catalog.jsonb_array_length(public.get_program_changes(0,1,current_setting('northstar.program_epoch')::uuid)->'changes'),
 1,'page limit respected');
select is((public.get_program_changes(0,2,current_setting('northstar.program_epoch')::uuid)->>'has_more')::boolean,
 false,'exactly-limit page has no next page');
select is((public.get_program_changes(0,2,current_setting('northstar.program_epoch')::uuid)->>'next_cursor')::bigint,
 (public.get_program_changes(0,2,current_setting('northstar.program_epoch')::uuid)->'changes'->1->>'change_seq')::bigint,
 'next_cursor equals the last emitted change_seq');
select is((select bool_or((c->>'deleted')::boolean)
 from jsonb_array_elements(public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->'changes') c),
 true,'tombstone emitted');
select is((select bool_and(c->'payload' = 'null'::jsonb) from jsonb_array_elements(
 public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->'changes') c
 where (c->>'deleted')::boolean),true,'tombstone has no payload');
select is((public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->'changes'->0 ? 'user_id'),
 false,'feed carries no owner field');
select is((public.get_program_changes(999,100,current_setting('northstar.program_epoch')::uuid)->>'cursor_reset')::boolean,
 true,'a cursor ahead of the server resets');
select is((public.get_program_changes(999,100,current_setting('northstar.program_epoch')::uuid)->>'next_cursor')::bigint,
 0::bigint,'reset restarts at zero');
select is((public.get_program_changes(1,100)->>'cursor_reset')::boolean,true,
 'a nonzero cursor without an epoch resets');
select is((public.get_program_changes()->>'cursor_reset')::boolean,false,'bootstrap at zero does not reset');
select is((public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->>'cursor_reset')::boolean,
 false,'same epoch from zero is allowed');
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000b2","role":"authenticated","is_anonymous":false}',true);
select is(pg_catalog.jsonb_array_length(public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->'changes'),
 1,'B feed holds only B own program');
select is((public.get_program_changes(2,100,current_setting('northstar.program_epoch')::uuid)->>'cursor_reset')::boolean,
 true,'B cursor is independent of A counter');
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated","is_anonymous":false}',true);
reset role;
select set_config('northstar.new_program_epoch',northstar_private.rotate_program_restore_epoch()::text,true);
set local role authenticated;
select isnt(current_setting('northstar.program_epoch'),current_setting('northstar.new_program_epoch'),
 'rotation generates a new epoch');
select is((public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->>'cursor_reset')::boolean,
 true,'the old epoch resets even at cursor zero');
select is((public.get_program_changes(0,100,current_setting('northstar.program_epoch')::uuid)->>'cursor_epoch'),
 current_setting('northstar.new_program_epoch'),'reset supplies the new epoch');
select is((public.get_program_changes(0,100,current_setting('northstar.new_program_epoch')::uuid)->>'cursor_reset')::boolean,
 false,'the new epoch is accepted');

-- The workout feed and its counter are unaffected by programs.
select is((public.get_workout_changes()->>'next_cursor')::bigint,0::bigint,
 'programs never advance the workout counter');

-- Scheduled purge (cron is not reachable by client roles).
reset role;
select is((select count(*) from cron.job where jobname='northstar-prune-expired-program-receipts'),
 1::bigint,'exactly one program receipt purge job');
select is((select schedule from cron.job where jobname='northstar-prune-expired-program-receipts'),
 '27 3 * * *','purge runs daily at 03:27 UTC');
select is((select command from cron.job where jobname='northstar-prune-expired-program-receipts'),
 'select northstar_private.prune_expired_program_receipts()','purge job calls only the prune function');
select is((select username from cron.job where jobname='northstar-prune-expired-program-receipts'),
 'postgres','purge job runs as the table and function owner');
insert into public.program_sync_operations(user_id,operation_id,request_sha256,program_id,
 server_revision,server_change_seq,committed_at,expires_at) values
 ('00000000-0000-4000-8000-0000000000a1','00000000-0000-4000-8000-000000000f01',sha256('old'::bytea),
  '00000000-0000-4000-8000-00000000a001',1,1,now() - interval '100 days',now() - interval '10 days'),
 ('00000000-0000-4000-8000-0000000000b2','00000000-0000-4000-8000-000000000f02',sha256('old'::bytea),
  '00000000-0000-4000-8000-00000000a001',1,1,now() - interval '95 days',now() - interval '5 days');
select is(northstar_private.prune_expired_program_receipts(),2::bigint,'purge removes expired receipts of every account');
select is((select count(*) from public.program_sync_operations where expires_at <= now()),0::bigint,
 'no expired receipts remain');
select is((select count(*) from public.program_records),3::bigint,'purge never touches records or tombstones');
select is(northstar_private.prune_expired_program_receipts(),0::bigint,'a second purge is a no-op');

-- Account deletion cascades.
delete from auth.users where id='00000000-0000-4000-8000-0000000000a1';
select is((select count(*) from public.program_records where user_id='00000000-0000-4000-8000-0000000000a1'),
 0::bigint,'deleting A cascades program records and tombstones');
select is((select count(*) from public.program_sync_operations where user_id='00000000-0000-4000-8000-0000000000a1'),
 0::bigint,'deleting A cascades program receipts');
select is((select count(*) from northstar_private.program_owner_cursors where user_id='00000000-0000-4000-8000-0000000000a1'),
 0::bigint,'deleting A cascades the program counter');
select is((select count(*) from public.program_records where user_id='00000000-0000-4000-8000-0000000000b2'),
 1::bigint,'B program rows remain');
select is((select count(*) from northstar_private.program_owner_cursors where user_id='00000000-0000-4000-8000-0000000000b2'),
 1::bigint,'B counter remains');
select * from finish();
rollback;
