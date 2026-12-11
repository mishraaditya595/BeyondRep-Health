-- Exercise images bucket: synthetic, rolled-back pgTAP. Clients may read the
-- public bucket but never write to it. Skipped without the Storage schema.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(4);

select case when to_regclass('storage.buckets') is null then
  skip('storage schema not present in this database', 4)
else
  collect_tap(
    is((select public from storage.buckets where id = 'exercise-images'), true,
      'exercise-images bucket exists and is public'),
    is((select file_size_limit from storage.buckets where id = 'exercise-images'),
      51200::bigint, 'files are limited to 50 KiB'),
    is((select allowed_mime_types from storage.buckets where id = 'exercise-images'),
      array['image/webp', 'application/json'], 'only WebP and JSON are accepted'),
    is((select count(*) from pg_policies
        where schemaname = 'storage' and tablename = 'objects'
          and cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
          and roles && array['anon', 'authenticated']::name[]
          and (qual ilike '%exercise-images%' or with_check ilike '%exercise-images%')),
      0::bigint, 'no client write policy names the exercise images bucket')
  )
end;

select * from finish();
rollback;
