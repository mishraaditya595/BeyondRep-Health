-- REVIEW DRAFT ONLY: replace supabase/tests/workout_activity.test.sql when the forward migration is created.
-- Phone activity tracking stage 1: the optional `activity` object on a
-- completed workout. Synthetic, rolled-back pgTAP. Run: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(49);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000c1','northstar-activity@example.invalid');

-- A 30 minute workout with no exercises; p_activity is the complete jsonb
-- value of the activity key, or SQL null to omit the key. p_extra is merged
-- over the document (origin, exercises).
create function pg_temp.doc(wid uuid, p_activity jsonb, p_extra jsonb default '{}')
returns jsonb language sql as $$
 select (jsonb_build_object(
  'schema_version',1,
  'workout_id',wid,
  'origin','northstar_phone','status','completed','name','Indoor run',
  'started_at_utc','2026-11-29T05:00:00Z',
  'completed_at_utc','2026-11-29T05:30:00Z',
  'original_offset_minutes',330,
  'exercises','[]'::jsonb)
  || case when p_activity is null then '{}'::jsonb
          else jsonb_build_object('activity',p_activity) end) || p_extra
$$;

-- The typed indoor run; p_over is merged over its six keys.
create function pg_temp.act(p_over jsonb default '{}') returns jsonb
language sql as $$
 select jsonb_build_object(
  'kind','run','indoor',true,'distance_meters',5000,
  'distance_source','typed','moving_seconds',1700,'effort',7) || p_over
$$;

create function pg_temp.try_sync(op uuid, wid uuid, doc jsonb) returns text
language plpgsql security invoker as $$
begin
 return public.sync_workout(op,wid,0,'upsert',doc)->>'result';
exception when others then
 return sqlstate;
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated","is_anonymous":false}',true);

-- Accepted shapes, each with its own workout id.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000011',
 '00000000-0000-4000-8000-000000000101',
 pg_temp.doc('00000000-0000-4000-8000-000000000101', pg_temp.act())),
 'applied','typed indoor run is applied');
select is((select payload->'activity'->>'distance_meters'
 from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000101'),
 '5000','stored payload keeps the activity');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000012',
 '00000000-0000-4000-8000-000000000102',
 pg_temp.doc('00000000-0000-4000-8000-000000000102',
  pg_temp.act('{"indoor":false,"distance_source":"gps"}'))),
 'applied','outdoor gps run (stage 2 shape) is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000013',
 '00000000-0000-4000-8000-000000000103',
 pg_temp.doc('00000000-0000-4000-8000-000000000103',
  pg_temp.act('{"distance_meters":null,"distance_source":null,"moving_seconds":null,"effort":null}'))),
 'applied','activity with null distance, moving seconds and effort is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000014',
 '00000000-0000-4000-8000-000000000104',
 pg_temp.doc('00000000-0000-4000-8000-000000000104',
  pg_temp.act('{"distance_meters":1,"moving_seconds":0,"effort":1}'))),
 'applied','lower boundaries 1 m, 0 s and effort 1 are applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000015',
 '00000000-0000-4000-8000-000000000105',
 pg_temp.doc('00000000-0000-4000-8000-000000000105',
  pg_temp.act('{"distance_meters":1000000,"moving_seconds":1800,"effort":10}'))),
 'applied','upper boundaries 1000000 m, elapsed seconds and effort 10 are applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000016',
 '00000000-0000-4000-8000-000000000106',
 pg_temp.doc('00000000-0000-4000-8000-000000000106',
  pg_temp.act('{"kind":"other_sport","distance_meters":null,"distance_source":null}'))),
 'applied','a sport kind is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000017',
 '00000000-0000-4000-8000-000000000107',
 pg_temp.doc('00000000-0000-4000-8000-000000000107', null)),
 'applied','a workout without activity and without exercises is still applied');

-- A strength workout without `activity` still syncs and has no activity key.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000018',
 '00000000-0000-4000-8000-000000000108',
 pg_temp.doc('00000000-0000-4000-8000-000000000108', null,
  jsonb_build_object('name','Strength','exercises',jsonb_build_array(
   jsonb_build_object('id','00000000-0000-4000-8000-000000000201',
    'name','Squat','position',0,'sets',jsonb_build_array(jsonb_build_object(
     'id','00000000-0000-4000-8000-000000000301','position',0,
     'kind','working','status','completed','input_unit','kg','reps',5,
     'load_grams',100000,'completed_at_utc','2026-11-29T05:08:00Z'))))))),
 'applied','a strength workout without activity still syncs');
select is((select payload ? 'activity' from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000108'),
 false,'strength payload has no activity key');

-- Rejected cases share one workout id and each raises 22023.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000021',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"kind":"moonwalk"}'))),
 '22023','unknown kind rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000022',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"kind":null}'))),
 '22023','null kind rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000023',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"indoor":"yes"}'))),
 '22023','non-boolean indoor rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000024',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_meters":0}'))),
 '22023','distance 0 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000025',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_meters":1000001}'))),
 '22023','distance above 1000000 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000026',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_meters":5.5}'))),
 '22023','fractional distance rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000027',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_meters":"5000"}'))),
 '22023','string distance rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000028',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_source":null}'))),
 '22023','distance without a source rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000029',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199',
  pg_temp.act('{"distance_meters":null}'))),
 '22023','source without a distance rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000002a',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_source":"estimated"}'))),
 '22023','unknown distance source rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000002b',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_source":"gps"}'))),
 '22023','gps indoors rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000002c',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"moving_seconds":1801}'))),
 '22023','moving seconds above the elapsed time rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000002d',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"moving_seconds":-1}'))),
 '22023','negative moving seconds rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000002e',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"effort":0}'))),
 '22023','effort 0 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000002f',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"effort":11}'))),
 '22023','effort 11 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000030',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"effort":7.5}'))),
 '22023','fractional effort rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000031',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"pace":5}'))),
 '22023','a seventh activity key rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000032',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act() - 'effort')),
 '22023','a missing activity key rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000033',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', '"run"'::jsonb)),
 '22023','a string activity rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000034',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', 'null'::jsonb)),
 '22023','a null activity rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000035',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"kind":"other_sport"}'),
  '{"origin":"beyondrep_watch"}')),
 '22023','an unsupported watch activity rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000036',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act(),
  jsonb_build_object('exercises',jsonb_build_array(jsonb_build_object(
   'id','00000000-0000-4000-8000-000000000201','name','Squat','position',0,
   'sets','[]'::jsonb))))),
 '22023','an activity with exercises rejected');
select is((select count(*) from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000199'),
 0::bigint,'no rejected activity left a record');

select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000060',
 '00000000-0000-4000-8000-000000000109',
 pg_temp.doc('00000000-0000-4000-8000-000000000109', pg_temp.act('{"kind":"walk","indoor":false,"distance_source":"gps"}'),
  '{"origin":"beyondrep_watch"}')),
 'applied','watch outdoor walk accepts GPS');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000061',
 '00000000-0000-4000-8000-000000000110',
 pg_temp.doc('00000000-0000-4000-8000-000000000110', pg_temp.act('{"kind":"run","distance_source":"platform_measured"}'),
  '{"origin":"beyondrep_watch"}')),
 'applied','watch indoor run accepts native distance');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000062',
 '00000000-0000-4000-8000-000000000111',
 pg_temp.doc('00000000-0000-4000-8000-000000000111', pg_temp.act('{"kind":"cycle","distance_source":"platform_measured"}'),
  '{"origin":"beyondrep_watch"}')),
 'applied','watch indoor cycle accepts native distance');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000063',
 '00000000-0000-4000-8000-000000000112',
 pg_temp.doc('00000000-0000-4000-8000-000000000112', pg_temp.act('{"kind":"hike","indoor":false,"distance_source":"gps"}'),
  '{"origin":"beyondrep_watch"}')),
 'applied','watch outdoor hike accepts GPS');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000064',
 '00000000-0000-4000-8000-000000000113',
 pg_temp.doc('00000000-0000-4000-8000-000000000113', pg_temp.act('{"kind":"run","distance_meters":null,"distance_source":null}'),
  '{"origin":"beyondrep_watch"}')),
 'applied','watch unknown distance preserved');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000065',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"kind":"hike","distance_source":"platform_measured"}'),
  '{"origin":"beyondrep_watch"}')),
 '22023','watch indoor hike rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000066',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"kind":"swim"}'),
  '{"origin":"beyondrep_watch"}')),
 '22023','watch swim rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000067',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"kind":"football"}'),
  '{"origin":"beyondrep_watch"}')),
 '22023','watch sport rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000068',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_source":"gps"}'),
  '{"origin":"beyondrep_watch"}')),
 '22023','watch indoor GPS rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000069',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"distance_source":"platform_measured"}'),
  '{"origin":"northstar_phone"}')),
 '22023','phone native distance rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000006a',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{"coordinates":[0,0]}'),
  '{"origin":"beyondrep_watch"}')),
 '22023','watch raw coordinates rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-00000000006b',
 '00000000-0000-4000-8000-000000000199',
 pg_temp.doc('00000000-0000-4000-8000-000000000199', pg_temp.act('{}'),
  '{"origin":"beyondrep_watch","feel":5}')),
 '22023','watch activity feel rejected');

-- Progress counts every activity as a workout with zero sets.
select is((public.get_workout_progress('2026-11-29','2026-11-29')->'totals'->>'workouts')::integer,
 13,'progress counts 11 activities, 1 empty workout and 1 strength workout');
select is((public.get_workout_progress('2026-11-29','2026-11-29')->'totals'->>'completed_working_sets')::integer,
 1,'only the strength workout adds a completed working set');
select is((select (r->>'completed_working_sets')::integer
  from jsonb_array_elements(
   public.get_workout_progress('2026-11-29','2026-11-29')->'recent_workouts') r
  where r->>'workout_id'='00000000-0000-4000-8000-000000000101'),
 0,'an activity has zero completed working sets');
select is((select r->>'loaded_volume_gram_reps'
  from jsonb_array_elements(
   public.get_workout_progress('2026-11-29','2026-11-29')->'recent_workouts') r
  where r->>'workout_id'='00000000-0000-4000-8000-000000000101'),
 null,'an activity has no volume');

select * from finish();
rollback;
