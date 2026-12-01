-- Workout rating: the optional top-level `feel` (integer 1..10) and `note`
-- (1..500 characters after trim) on a completed workout. Synthetic,
-- rolled-back pgTAP. Run: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(33);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000d1','northstar-feel@example.invalid');

-- A 30 minute strength-free workout; p_extra is merged over the document, so
-- it adds, replaces or (as a jsonb null) nulls feel and note.
create function pg_temp.doc(wid uuid, p_extra jsonb default '{}')
returns jsonb language sql as $$
 select jsonb_build_object(
  'schema_version',1,
  'workout_id',wid,
  'origin','northstar_phone','status','completed','name','Lower body',
  'started_at_utc','2026-12-01T05:00:00Z',
  'completed_at_utc','2026-12-01T05:30:00Z',
  'original_offset_minutes',330,
  'exercises','[]'::jsonb) || p_extra
$$;

create function pg_temp.act() returns jsonb language sql as $$
 select jsonb_build_object(
  'kind','run','indoor',true,'distance_meters',5000,
  'distance_source','typed','moving_seconds',1700,'effort',7)
$$;

create function pg_temp.try_sync(op uuid, wid uuid, rev bigint, doc jsonb) returns text
language plpgsql security invoker as $$
begin
 return public.sync_workout(op,wid,rev,'upsert',doc)->>'result';
exception when others then
 return sqlstate;
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated","is_anonymous":false}',true);

-- Accepted shapes, each with its own workout id.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000101',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000101','{}')),
 'applied','a workout without feel or note is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-000000000102',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000102','{"feel":null,"note":null}')),
 'applied','null feel and null note are applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000013','00000000-0000-4000-8000-000000000103',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000103','{"feel":1}')),
 'applied','feel 1 is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000014','00000000-0000-4000-8000-000000000104',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000104','{"feel":10,"note":"Strong session"}')),
 'applied','feel 10 with a note is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000015','00000000-0000-4000-8000-000000000105',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000105',jsonb_build_object('note',repeat('n',500)))),
 'applied','a 500 character note is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000016','00000000-0000-4000-8000-000000000106',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000106',jsonb_build_object('note',' '||repeat('n',500)||' '))),
 'applied','a note padded with spaces that trims to 500 is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000017','00000000-0000-4000-8000-000000000107',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000107','{"note":"Left knee tight"}')),
 'applied','a note without feel is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000018',
 '00000000-0000-4000-8000-000000000108',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000108',
  jsonb_build_object('activity',pg_temp.act(),'note','Easy pace'))),
 'applied','a note on an activity is applied');
select is((select payload->>'feel' from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000104'),
 '10','stored payload keeps feel');
select is((select payload->>'note' from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000104'),
 'Strong session','stored payload keeps note');
select is((select payload ? 'feel' from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000101'),
 false,'a payload without feel has no feel key');

-- Rejected cases share one workout id and each raises 22023.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000051','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"feel":0}')),
 '22023','feel 0 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000052','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"feel":11}')),
 '22023','feel 11 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000053','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"feel":7.5}')),
 '22023','decimal feel 7.5 rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000054','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"feel":"7"}')),
 '22023','string feel rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000055','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"feel":true}')),
 '22023','boolean feel rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000056','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"feel":-3}')),
 '22023','negative feel rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000057','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"note":""}')),
 '22023','empty note rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000058','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"note":"   "}')),
 '22023','whitespace note rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000059','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199',jsonb_build_object('note',repeat('n',501)))),
 '22023','501 character note rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000060','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199',jsonb_build_object('note',' '||repeat('n',501)||' '))),
 '22023','501 character note after trim rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000061','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"note":123}')),
 '22023','numeric note rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000062','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199','{"note":{"a":1}}')),
 '22023','object note rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000063','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199',jsonb_build_object('activity',pg_temp.act(),'feel',7))),
 '22023','feel on an activity rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000064','00000000-0000-4000-8000-000000000199',0,
 pg_temp.doc('00000000-0000-4000-8000-000000000199',jsonb_build_object('activity',pg_temp.act(),'feel',null))),
 '22023','null feel on an activity rejected');

-- Editing a synced workout at revision 2 changes only the note.
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000071',
 '00000000-0000-4000-8000-000000000104',1,
 pg_temp.doc('00000000-0000-4000-8000-000000000104',
  '{"feel":10,"note":"Strong session, shoulders tired"}')),
 'applied','an edit at revision 2 that only changes the note applies');
select is((select server_revision::text from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000104'),
 '2','server revision is 2 after the note edit');
select is((select payload->>'note' from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000104'),
 'Strong session, shoulders tired','stored note is the edited note');
select is(pg_temp.try_sync('00000000-0000-4000-8000-000000000072',
 '00000000-0000-4000-8000-000000000104',2,
 pg_temp.doc('00000000-0000-4000-8000-000000000104',
  '{"feel":null,"note":null}')),
 'applied','an edit at revision 3 that clears feel and note applies');
select is((select payload ? 'feel' from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000104'),
 true,'a cleared feel is stored as the sent null');

-- The progress RPC sees the same totals whether or not workouts carry feel
-- and note: 8 workouts above applied with zero sets.
select is((public.get_workout_progress('2026-12-01','2026-12-01')->'totals'->>'workouts')::integer,
 8,'progress counts the 8 applied workouts');
select is((public.get_workout_progress('2026-12-01','2026-12-01')->'totals'->>'completed_working_sets')::integer,
 0,'progress counts no sets for them');
select is((select count(*)::integer from jsonb_object_keys(
   public.get_workout_progress('2026-12-01','2026-12-01')->'recent_workouts'->0) k
  where k in ('feel','note')),
 0,'progress recent workouts expose neither feel nor note');

select * from finish();
rollback;
