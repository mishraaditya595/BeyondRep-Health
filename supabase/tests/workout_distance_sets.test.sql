-- Carry, sled and sprint logging: distance sets (distance_meters) on synced
-- workouts. Synthetic, rolled-back pgTAP. Run: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(32);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000d1','northstar-distance@example.invalid');

-- One exercise per workout; p_sets is the complete jsonb array of sets.
-- p_equipment adds exercise equipment metadata when not null.
create function pg_temp.doc(wid uuid, p_sets jsonb, p_equipment text default null)
returns jsonb language sql as $$
 select jsonb_build_object(
  'schema_version',1,
  'workout_id',wid,
  'origin','northstar_phone','status','completed','name','Carries',
  'started_at_utc','2026-12-14T05:00:00Z',
  'completed_at_utc','2026-12-14T06:00:00Z',
  'original_offset_minutes',0,
  'exercises', jsonb_build_array(jsonb_build_object(
    'id','00000000-0000-4000-8000-000000000201','name','Farmer walk',
    'position',0,'sets',p_sets)
    || case when p_equipment is null then '{}'::jsonb
            else jsonb_build_object('equipment',p_equipment) end))
$$;

-- A completed working set; p_extra is merged over the defaults.
create function pg_temp.wset(n int, p_extra jsonb) returns jsonb language sql as $$
 select jsonb_build_object(
  'id',('00000000-0000-4000-8000-0000000003' || lpad(n::text,2,'0')),
  'position',n,'kind','working','status','completed','input_unit','kg',
  'completed_at_utc','2026-12-14T05:08:00Z') || p_extra
$$;

create function pg_temp.try_sync(op uuid, wid uuid, doc jsonb) returns text
language plpgsql security invoker as $$
begin
 return public.sync_workout(op,wid,0,'upsert',doc)->>'result';
exception when others then
 return sqlstate;
end $$;

-- The private validator's messages, checked directly (still superuser here).
create function pg_temp.check_set(p_set jsonb) returns jsonb language sql as $$
 select northstar_private.validate_workout_v1(
  '00000000-0000-4000-8000-000000000199',
  pg_temp.doc('00000000-0000-4000-8000-000000000199', jsonb_build_array(p_set)))
$$;

select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":0}'))$$,
 '22023','invalid set distance','zero metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":100001}'))$$,
 '22023','invalid set distance','100001 metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":1.5}'))$$,
 '22023','invalid set distance','fractional metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":"20"}'))$$,
 '22023','invalid set distance','string metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":-5}'))$$,
 '22023','invalid set distance','negative metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":true}'))$$,
 '22023','invalid set distance','boolean metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{"reps":5,"distance_meters":20}'))$$,
 '22023','set has both reps and distance','reps and metres together rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,'{}'))$$,
 '22023','completed set needs reps, duration or distance and time',
 'completed set with no reps, seconds or metres rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,
  '{"reps":null,"duration_seconds":null,"distance_meters":null}'))$$,
 '22023','completed set needs reps, duration or distance and time',
 'completed set with all three null rejected');
select throws_ok($$select pg_temp.check_set(pg_temp.wset(1,
  '{"distance_meters":20,"load_grams":60000,"drops":[{"load_grams":40000,"reps":5}]}'))$$,
 '22023','invalid drops','a distance set cannot carry drops');
select is(pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":100000}'))->>'working',
 '1','100000 metres accepted by the validator');
select is(pg_temp.check_set(pg_temp.wset(1,'{"distance_meters":1e2}'))->>'working',
 '1','JSON exponent form 1e2 accepted as 100 metres');

set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated","is_anonymous":false}',true);

-- Accepted cases each use their own workout id.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000011',
 '00000000-0000-4000-8000-000000000101',
 pg_temp.doc('00000000-0000-4000-8000-000000000101',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":20,"load_grams":60000}')))),
 'applied','completed loaded distance set is applied');
select is((select payload->'exercises'->0->'sets'->0->'distance_meters'
 from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000101'),
 '20'::jsonb,'stored payload keeps distance_meters');

select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000012',
 '00000000-0000-4000-8000-000000000102',
 pg_temp.doc('00000000-0000-4000-8000-000000000102',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":40}')))),
 'applied','distance set without load is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000013',
 '00000000-0000-4000-8000-000000000103',
 pg_temp.doc('00000000-0000-4000-8000-000000000103',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":40,"duration_seconds":4}')))),
 'applied','distance set with seconds is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000014',
 '00000000-0000-4000-8000-000000000104',
 pg_temp.doc('00000000-0000-4000-8000-000000000104',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":1}'),
                    pg_temp.wset(2,'{"distance_meters":100000}')))),
 'applied','boundary distances 1 and 100000 are applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000015',
 '00000000-0000-4000-8000-000000000105',
 pg_temp.doc('00000000-0000-4000-8000-000000000105',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":20,"load_grams":0}')),
  'Bodyweight')),
 'applied','bodyweight distance set with load 0 is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000016',
 '00000000-0000-4000-8000-000000000106',
 pg_temp.doc('00000000-0000-4000-8000-000000000106',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":20}')),
  'Sled')),
 'applied','distance set on weighted equipment needs no load');

-- Rejected cases share one workout id and only report the SQLSTATE.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000021',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":0}')))),
 '22023','sync rejects zero metres');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000022',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199',
  jsonb_build_array(pg_temp.wset(1,'{"reps":5,"distance_meters":20}')))),
 '22023','sync rejects reps with metres');

-- Distance sets count as completed working sets and add no volume.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000017',
 '00000000-0000-4000-8000-000000000107',
 pg_temp.doc('00000000-0000-4000-8000-000000000107',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":20,"load_grams":60000}'),
                    pg_temp.wset(2,'{"distance_meters":20,"load_grams":60000}')))),
 'applied','distance-only workout is applied');
select is((select completed_working_sets from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000107'),
 2,'distance sets count as completed working sets');
select is((select loaded_working_sets from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000107'),
 0,'loaded distance sets are not loaded rep sets');
select ok((select loaded_volume_gram_reps is null from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000107'),
 'distance-only workout stores no volume (null, not zero)');

select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000018',
 '00000000-0000-4000-8000-000000000108',
 pg_temp.doc('00000000-0000-4000-8000-000000000108',
  jsonb_build_array(pg_temp.wset(1,'{"distance_meters":20,"load_grams":60000}'),
                    pg_temp.wset(2,'{"reps":5,"load_grams":100000}')))),
 'applied','mixed distance and rep workout is applied');
select is((select loaded_volume_gram_reps from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000108'),
 500000::bigint,'volume is only the rep set load times reps');

-- Earlier payloads are unchanged: timed sets, loaded timed sets and rep sets.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000019',
 '00000000-0000-4000-8000-000000000109',
 pg_temp.doc('00000000-0000-4000-8000-000000000109',
  jsonb_build_array(pg_temp.wset(1,'{"duration_seconds":45}'),
                    pg_temp.wset(2,'{"duration_seconds":30,"load_grams":20000}')))),
 'applied','stage 4 timed payload is still applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000001a',
 '00000000-0000-4000-8000-00000000010a',
 pg_temp.doc('00000000-0000-4000-8000-00000000010a',
  jsonb_build_array(pg_temp.wset(1,'{"reps":8,"load_grams":60000}')))),
 'applied','rep payload is still applied');
select is((select (payload->'exercises'->0->'sets'->0) ? 'distance_meters'
 from public.workout_records
 where workout_id='00000000-0000-4000-8000-00000000010a'),
 false,'rep set payload has no distance_meters key');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000001b',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199',
  jsonb_build_array(pg_temp.wset(1,'{"reps":5,"duration_seconds":45}')))),
 '22023','reps with seconds is still rejected');

select is(has_function_privilege('authenticated','northstar_private.validate_workout_v1(uuid,jsonb)','EXECUTE'),
 false,'authenticated cannot execute the private validator');

select * from finish();
rollback;
