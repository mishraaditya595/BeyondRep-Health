-- Drop sets: an optional `drops` array on a working reps set. Synthetic,
-- rolled-back pgTAP. Run: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(15);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000e1','northstar-drops@example.invalid');

-- One exercise with one set; p_set is merged over a valid completed
-- 60 kg x 6 working set.
create function pg_temp.doc(wid uuid, p_set jsonb default '{}')
returns jsonb language sql as $$
 select jsonb_build_object(
  'schema_version',1,'workout_id',wid,
  'origin','northstar_phone','status','completed','name','Push',
  'started_at_utc','2026-12-10T05:00:00Z',
  'completed_at_utc','2026-12-10T05:30:00Z',
  'original_offset_minutes',330,
  'exercises',jsonb_build_array(jsonb_build_object(
   'id','00000000-0000-4000-8000-0000000000a1','name','Bench press','position',0,
   'sets',jsonb_build_array(jsonb_build_object(
    'id','00000000-0000-4000-8000-0000000000b1','position',0,
    'kind','working','status','completed','reps',6,'load_grams',60000,
    'input_unit','kg','completed_at_utc','2026-12-10T05:10:00Z') || p_set))))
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
 '{"sub":"00000000-0000-4000-8000-0000000000e1","role":"authenticated","is_anonymous":false}',true);

select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000c1','00000000-0000-4000-8000-000000000001',
 pg_temp.doc('00000000-0000-4000-8000-000000000001','{}')),
 'applied','a set without drops is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000c2','00000000-0000-4000-8000-000000000002',
 pg_temp.doc('00000000-0000-4000-8000-000000000002','{"drops":[{"load_grams":50000,"reps":4}]}')),
 'applied','one drop is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000c3','00000000-0000-4000-8000-000000000003',
 pg_temp.doc('00000000-0000-4000-8000-000000000003','{"drops":null}')),
 'applied','null drops is applied');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000c4','00000000-0000-4000-8000-000000000004',
 pg_temp.doc('00000000-0000-4000-8000-000000000004',
  '{"drops":[{"load_grams":50000,"reps":4},{"load_grams":40000,"reps":3},{"load_grams":30000,"reps":3},{"load_grams":20000,"reps":2},{"load_grams":0,"reps":1}]}')),
 'applied','five drops are applied');
select is((select payload->'exercises'->0->'sets'->0->'drops'->0->>'reps'
 from public.workout_records where workout_id='00000000-0000-4000-8000-000000000002'),
 '4','the stored payload keeps the drop');
select is((select loaded_volume_gram_reps from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000001'),
 360000::bigint,'volume without drops is load x reps');
select is((select loaded_volume_gram_reps from public.workout_records
 where workout_id='00000000-0000-4000-8000-000000000002'),
 560000::bigint,'volume adds each drop load x reps');

-- Rejected shapes, all on one workout id, each raises 22023.
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d1','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099','{"drops":[]}')),
 '22023','an empty drops array is rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d2','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099',
  '{"drops":[{"load_grams":1,"reps":1},{"load_grams":1,"reps":1},{"load_grams":1,"reps":1},{"load_grams":1,"reps":1},{"load_grams":1,"reps":1},{"load_grams":1,"reps":1}]}')),
 '22023','six drops are rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d3','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099','{"drops":[{"load_grams":50000,"reps":0}]}')),
 '22023','a drop with 0 reps is rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d4','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099','{"drops":[{"load_grams":100000001,"reps":4}]}')),
 '22023','a drop over 100000000 grams is rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d5','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099','{"drops":[{"load_grams":50000,"reps":4,"rpe":8}]}')),
 '22023','an extra key inside a drop is rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d6','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099','{"drops":[{"load_grams":50000.5,"reps":4}]}')),
 '22023','a fractional drop load is rejected');
select is(pg_temp.try_sync('00000000-0000-4000-8000-0000000000d7','00000000-0000-4000-8000-000000000099',
 pg_temp.doc('00000000-0000-4000-8000-000000000099','{"kind":"warmup","drops":[{"load_grams":50000,"reps":4}]}')),
 '22023','a drop on a warm-up set is rejected');

select * from finish();
rollback;
