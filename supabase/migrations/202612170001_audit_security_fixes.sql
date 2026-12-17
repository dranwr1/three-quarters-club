-- Audit fixes: new signups become linked regular members; close public reads;
-- trim grants and executable functions.
BEGIN;

-- S2: a member row without an explicit role is a regular member, not a manager.
ALTER TABLE public.members ALTER COLUMN role SET DEFAULT 'عضو';

-- S1 + H2: every new account gets a linked member row (role 'عضو'). Duplicate
-- names get a suffix instead of failing the signup.
CREATE OR REPLACE FUNCTION public.sync_profile_to_members()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_name text;
BEGIN
  IF EXISTS (SELECT 1 FROM public.members WHERE user_id = NEW.id) THEN
    RETURN NEW;
  END IF;
  v_name := COALESCE(NULLIF(btrim(NEW.full_name), ''), NULLIF(btrim(NEW.username), ''), 'عضو');
  IF EXISTS (SELECT 1 FROM public.members WHERE name = v_name) THEN
    v_name := v_name || ' ' || substr(NEW.id::text, 1, 6);
  END IF;
  INSERT INTO public.members (name, role, user_id)
  VALUES (v_name, 'عضو', NEW.id)
  ON CONFLICT (name) DO NOTHING;
  RETURN NEW;
END;
$$;

-- S3: no public reads of member data; club members read through is_club_member().
DROP POLICY IF EXISTS "Enable read access for all users" ON public.members;
DROP POLICY IF EXISTS "Allow read member profiles" ON public.member_profiles;
DROP POLICY IF EXISTS "Allow read access to everyone" ON public.book_reading_progress;
DROP POLICY IF EXISTS "Club members read reading progress" ON public.book_reading_progress;
CREATE POLICY "Club members read reading progress"
  ON public.book_reading_progress FOR SELECT TO authenticated
  USING (public.is_club_member());

-- S6: grants no wider than the policies.
REVOKE ALL ON TABLE public.book_reading_progress FROM PUBLIC, anon;
REVOKE ALL ON TABLE public.book_reading_progress FROM authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.book_reading_progress TO authenticated;

-- S9: trigger functions are not callable over RPC; helpers are not callable by anon.
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_profile_to_members() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_club_manager() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_current_user_club_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_club_manager() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_current_user_club_admin() TO authenticated;

-- C3: dead storage policy.
DROP POLICY IF EXISTS "Give anon users access to JPG images in folder 4aqcxz_0" ON storage.objects;

COMMIT;
