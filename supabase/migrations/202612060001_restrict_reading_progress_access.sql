BEGIN;

REVOKE SELECT ON TABLE public.book_reading_progress FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.book_reading_progress TO authenticated;

DROP POLICY IF EXISTS "Allow read access to everyone"
  ON public.book_reading_progress;
DROP POLICY IF EXISTS "Club members read reading progress"
  ON public.book_reading_progress;
CREATE POLICY "Club members read reading progress"
  ON public.book_reading_progress
  FOR SELECT TO authenticated
  USING (public.is_club_member());

COMMIT;
