-- Public Storage bucket for the exercise drawings (ADR-0025). Read-only for
-- clients: no policy on storage.objects grants a client any write, and the
-- images are uploaded only by the manual `supabase-storage` Codemagic job with
-- the service key. Public read lets the CDN cache a plain GET; the content is
-- public-domain drawings, not user data. Skipped where the Storage schema does
-- not exist (the plain Postgres used by CI); the hosted project has it.
-- Deploy this migration (supabase-database job) BEFORE the supabase-storage job.
do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values (
      'exercise-images', 'exercise-images', true, 51200,
      array['image/webp', 'application/json']
    )
    on conflict (id) do update
      set public = excluded.public,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types;
  end if;
end
$$;
