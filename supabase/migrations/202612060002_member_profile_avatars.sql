BEGIN;

ALTER TABLE public.member_profiles
  ADD COLUMN IF NOT EXISTS avatar_path text;

ALTER TABLE public.member_profiles
  DROP CONSTRAINT IF EXISTS member_profiles_avatar_path_owner_check;

ALTER TABLE public.member_profiles
  ADD CONSTRAINT member_profiles_avatar_path_owner_check
  CHECK (
    avatar_path IS NULL
    OR left(avatar_path,length(member_id::text)+1)=member_id::text||'/'
  );

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES (
  'member-avatars',
  'member-avatars',
  false,
  2097152,
  ARRAY['image/webp']::text[]
)
ON CONFLICT (id) DO UPDATE
SET public=false,
    file_size_limit=EXCLUDED.file_size_limit,
    allowed_mime_types=EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS member_avatars_club_read ON storage.objects;
CREATE POLICY member_avatars_club_read ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id='member-avatars'
    AND public.is_club_member()
  );

DROP POLICY IF EXISTS member_avatars_owner_insert ON storage.objects;
CREATE POLICY member_avatars_owner_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id='member-avatars'
    AND (storage.foldername(name))[1]=public.current_club_member_id()::text
  );

DROP POLICY IF EXISTS member_avatars_owner_update ON storage.objects;
CREATE POLICY member_avatars_owner_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id='member-avatars'
    AND (storage.foldername(name))[1]=public.current_club_member_id()::text
  )
  WITH CHECK (
    bucket_id='member-avatars'
    AND (storage.foldername(name))[1]=public.current_club_member_id()::text
  );

DROP POLICY IF EXISTS member_avatars_owner_delete ON storage.objects;
CREATE POLICY member_avatars_owner_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id='member-avatars'
    AND (storage.foldername(name))[1]=public.current_club_member_id()::text
  );

COMMIT;
