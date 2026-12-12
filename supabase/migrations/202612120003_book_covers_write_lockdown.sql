-- book-covers: writes for club members and admins only; reading stays public.
-- Review before applying. Changes storage.objects policies only; no files are touched.
--
-- Before: the dashboard policies let anyone (including anonymous visitors)
-- upload and overwrite files in this bucket.

BEGIN;

DROP POLICY IF EXISTS "BOOK-COVERS 179dn28_1" ON storage.objects; -- public INSERT
DROP POLICY IF EXISTS "BOOK-COVERS 179dn28_2" ON storage.objects; -- public UPDATE
-- "BOOK-COVERS 179dn28_0" (public SELECT) is intentionally kept.

DROP POLICY IF EXISTS book_covers_member_insert ON storage.objects;
CREATE POLICY book_covers_member_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'book-covers'
    AND (public.is_club_member() OR public.is_current_user_club_admin())
  );

DROP POLICY IF EXISTS book_covers_member_update ON storage.objects;
CREATE POLICY book_covers_member_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'book-covers'
    AND (public.is_club_member() OR public.is_current_user_club_admin())
  )
  WITH CHECK (
    bucket_id = 'book-covers'
    AND (public.is_club_member() OR public.is_current_user_club_admin())
  );

DROP POLICY IF EXISTS book_covers_member_delete ON storage.objects;
CREATE POLICY book_covers_member_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'book-covers'
    AND (public.is_club_member() OR public.is_current_user_club_admin())
  );

COMMIT;
