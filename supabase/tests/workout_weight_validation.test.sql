-- Weighted rep sets need a recorded positive external load when equipment
-- metadata identifies a weighted movement. Bodyweight and timed sets remain
-- weightless. Synthetic, rolled-back pgTAP. Run: supabase test db.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(8);

insert into auth.users(id,email) values
 ('00000000-0000-4000-8000-0000000000f1','northstar-load-check@example.invalid');

create function pg_temp.doc(wid uuid, p_equipment text, p_set jsonb)
returns jsonb language sql as $$
 select jsonb_build_object(
  'schema_version',1,'workout_id',wid,
  'origin','northstar_phone','status','completed','name','Strength',
  'started_at_utc','2026-12-10T05:00:00Z',
  'completed_at_utc','2026-12-10T05:30:00Z',
  'original_offset_minutes',330,
  'exercises',jsonb_build_array(
   jsonb_build_object(
    'id','00000000-0000-4000-8000-0000000000f2',
    'name','Exercise','position',0,
    'sets',jsonb_build_array(
     jsonb_build_object(
      'id','00000000-0000-4000-8000-0000000000f3',
      'position',0,'kind','working','status','completed',
      'reps',8,'input_unit','kg',
      'completed_at_utc','2026-12-10T05:10:00Z')
     || p_set
    )
   )
   || case when p_equipment is null then '{}'::jsonb
           else jsonb_build_object('equipment',p_equipment) end
  )
 )
$$;

create function pg_temp.try_sync(op uuid, wid uuid, doc jsonb)
returns text language plpgsql security invoker as $$
begin
 return public.sync_workout(op,wid,0,'upsert',doc)->>'result';
exception when others then
 return sqlstate;
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
 '{"sub":"00000000-0000-4000-8000-0000000000f1","role":"authenticated","is_anonymous":false}',true);

select is(pg_temp.try_sync(
 '00000000-0000-4000-8000-0000000000f4',
 '00000000-0000-4000-8000-0000000000f5',
 pg_temp.doc('00000000-0000-4000-8000-0000000000f5','Barbell','{}'::jsonb)
), '22023', 'weighted rep set without load is rejected');

select is(pg_temp.try_sync(
 '00000000-0000-4000-8000-0000000000f6',
 '00000000-0000-4000-8000-0000000000f7',
 pg_temp.doc('00000000-0000-4000-8000-0000000000f7','Cable','{"load_grams":0}'::jsonb)
), '22023', 'weighted rep set with zero load is rejected');

select is(pg_temp.try_sync(
 '00000000-0000-4000-8000-0000000000f8',
 '00000000-0000-4000-8000-0000000000f9',
 pg_temp.doc('00000000-0000-4000-8000-0000000000f9','Dumbbell','{"load_grams":60000}'::jsonb)
), 'applied', 'weighted rep set with positive load is accepted');

select is(pg_temp.try_sync(
 '00000000-0000-4000-8000-0000000000fa',
 '00000000-0000-4000-8000-0000000000fb',
 pg_temp.doc('00000000-0000-4000-8000-0000000000fb','Bodyweight','{}'::jsonb)
), 'applied', 'bodyweight rep set without added load is accepted');
select is((select completed_working_sets::text from public.workout_records
 where workout_id='00000000-0000-4000-8000-0000000000fb'),
 '1', 'bodyweight set counts as a completed working set');
select is((select loaded_working_sets::text from public.workout_records
 where workout_id='00000000-0000-4000-8000-0000000000fb'),
 '0', 'bodyweight set without added load is not a loaded set');
select is((select loaded_volume_gram_reps is null from public.workout_records
 where workout_id='00000000-0000-4000-8000-0000000000fb'),
 true, 'bodyweight set does not invent external volume');

select is(pg_temp.try_sync(
 '00000000-0000-4000-8000-0000000000fc',
 '00000000-0000-4000-8000-0000000000fd',
 pg_temp.doc('00000000-0000-4000-8000-0000000000fd',null,'{}'::jsonb)
), 'applied', 'legacy exercise without equipment metadata remains compatible');

select * from finish();
rollback;
