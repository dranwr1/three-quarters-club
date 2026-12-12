-- Security hardening (review before applying; apply in the Supabase SQL editor
-- or with `supabase db push`). Nothing here deletes data.
--
-- 1. members / points: readable by signed-in club members only (not anonymous visitors).
-- 2. book_reading_progress: members can no longer set verified_by_ai / verification_note.
-- 3. Signup no longer creates a club membership automatically, and the
--    email->member link only runs for already-confirmed emails.
-- 4. Completion reward is computed on the server (members cannot insert into points).
-- 5. Role changes go through a super-admin RPC (members has no UPDATE policy).
-- 6. Book Court: at most 10 new cases per member per 24 hours.

BEGIN;

-- 1. Read access ---------------------------------------------------------
DROP POLICY IF EXISTS "Public can read members" ON public.members;
DROP POLICY IF EXISTS members_club_read ON public.members;
CREATE POLICY members_club_read ON public.members
  FOR SELECT TO authenticated USING (public.is_club_member());

DROP POLICY IF EXISTS "Allow read points" ON public.points;
DROP POLICY IF EXISTS "Public can read points" ON public.points;
DROP POLICY IF EXISTS points_club_read ON public.points;
CREATE POLICY points_club_read ON public.points
  FOR SELECT TO authenticated USING (public.is_club_member());

-- 2. Reading-progress verification guard -----------------------------------
-- Only the service role (club-agent) or SQL run by an admin may set the
-- verification fields. A signed-in member's writes are normalised.
CREATE OR REPLACE FUNCTION public.guard_reading_progress_verification()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    NEW.verified_by_ai := false;
    NEW.verification_note := NULL;
  ELSIF NEW.pages_read IS DISTINCT FROM OLD.pages_read THEN
    NEW.verified_by_ai := false;
    NEW.verification_note := NULL;
  ELSE
    NEW.verified_by_ai := OLD.verified_by_ai;
    NEW.verification_note := OLD.verification_note;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS book_reading_progress_verification_guard ON public.book_reading_progress;
CREATE TRIGGER book_reading_progress_verification_guard
  BEFORE INSERT OR UPDATE ON public.book_reading_progress
  FOR EACH ROW EXECUTE FUNCTION public.guard_reading_progress_verification();

-- 3. Signup: profile only, no automatic membership -----------------------------
-- New club members must be added by an admin: insert the members row with the
-- person's email first, then create the Auth user (the sync trigger links it).
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  member_name text;
BEGIN
  member_name := COALESCE(
    NULLIF(NEW.raw_user_meta_data ->> 'full_name', ''),
    NULLIF(split_part(COALESCE(NEW.email, ''), '@', 1), ''),
    'عضو جديد'
  );

  INSERT INTO public.profiles (id, full_name, username)
  VALUES (NEW.id, member_name, NEW.raw_user_meta_data ->> 'username')
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.sync_member_user_id()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
BEGIN
  IF NEW.email_confirmed_at IS NULL THEN
    RETURN NEW;
  END IF;

  UPDATE public.members
  SET user_id = NEW.id
  WHERE user_id IS NULL
    AND email IS NOT NULL
    AND LOWER(TRIM(email)) = LOWER(TRIM(NEW.email));

  RETURN NEW;
END;
$$;

-- 4. Completion reward computed on the server ------------------------------------
CREATE OR REPLACE FUNCTION public.award_book_completion(p_book_id uuid, p_member_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_pages numeric;
  v_read numeric;
  v_key text;
BEGIN
  IF auth.uid() IS NULL OR public.current_club_member_id() IS NULL THEN
    RAISE EXCEPTION 'A linked club member account is required.' USING ERRCODE='42501';
  END IF;

  SELECT b.pages INTO v_pages FROM public.books AS b WHERE b.id = p_book_id;
  SELECT r.pages_read INTO v_read
  FROM public.book_reading_progress AS r
  WHERE r.book_id = p_book_id AND r.member_id = p_member_id;

  IF v_pages IS NULL OR v_pages < 1 OR v_read IS NULL OR v_read < v_pages THEN
    RETURN false;
  END IF;

  v_key := 'finish_book_' || p_book_id::text || '_' || p_member_id::text;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_key, 0));
  IF EXISTS (SELECT 1 FROM public.points WHERE achievement_key = v_key) THEN
    RETURN false;
  END IF;

  INSERT INTO public.points(member_id, achievement, points, achievement_key, reference_id)
  VALUES (p_member_id, 'إتمام ربع الكتاب', 20, v_key, p_book_id);
  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.award_book_completion(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.award_book_completion(uuid, uuid) TO authenticated;

-- 5. Role changes (members has no UPDATE policy) -----------------------------------
CREATE OR REPLACE FUNCTION public.admin_set_member_role(p_member_id uuid, p_role text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_role text;
BEGIN
  IF auth.uid() IS DISTINCT FROM '6d11154d-af6b-4872-9252-df019a0226f8'::uuid THEN
    RAISE EXCEPTION 'هذه العملية متاحة لمدير النادي فقط.' USING ERRCODE='42501';
  END IF;
  IF p_role IS NULL OR p_role NOT IN ('عضو','مشرف','عضو مؤسس') THEN
    RAISE EXCEPTION 'صفة العضو غير صالحة.' USING ERRCODE='22023';
  END IF;

  UPDATE public.members SET role = p_role WHERE id = p_member_id RETURNING role INTO v_role;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'العضو غير موجود.' USING ERRCODE='P0002';
  END IF;
  RETURN jsonb_build_object('success', true, 'member_id', p_member_id, 'role', v_role);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_member_role(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_member_role(uuid, text) TO authenticated;

-- 6. Book Court: limit case creation (same function, one extra check) ----------------
CREATE OR REPLACE FUNCTION public.create_book_court(
  p_book_id uuid,
  p_chaos_member_id uuid,
  p_author_member_id uuid,
  p_critic_member_id uuid,
  p_legacy_id text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_creator_id uuid := public.current_club_member_id();
  v_case_id uuid;
  v_book_title text;
BEGIN
  IF auth.uid() IS NULL OR v_creator_id IS NULL THEN
    RAISE EXCEPTION 'A linked club member account is required.' USING ERRCODE='42501';
  END IF;
  IF p_chaos_member_id IS NULL OR p_author_member_id IS NULL OR p_critic_member_id IS NULL
     OR cardinality(ARRAY[p_chaos_member_id,p_author_member_id,p_critic_member_id]) <> 3
     OR p_chaos_member_id=p_author_member_id OR p_chaos_member_id=p_critic_member_id
     OR p_author_member_id=p_critic_member_id THEN
    RAISE EXCEPTION 'Assign the three court roles to three different club members.';
  END IF;
  IF p_legacy_id IS NOT NULL AND char_length(p_legacy_id) > 200 THEN
    RAISE EXCEPTION 'Legacy case identifier is too long.';
  END IF;

  SELECT b.title INTO v_book_title FROM public.books AS b WHERE b.id=p_book_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'The selected book does not exist.';
  END IF;

  IF p_legacy_id IS NOT NULL THEN
    SELECT c.id INTO v_case_id FROM public.book_court_cases AS c
    WHERE c.created_by_member_id=v_creator_id AND c.legacy_id=p_legacy_id;
    IF FOUND THEN RETURN v_case_id; END IF;
  END IF;

  IF (
    SELECT count(*) FROM public.book_court_cases AS c
    WHERE c.created_by_member_id=v_creator_id
      AND c.created_at > now() - interval '24 hours'
  ) >= 10 THEN
    RAISE EXCEPTION 'You can open at most 10 court cases per 24 hours.' USING ERRCODE='P0001';
  END IF;

  INSERT INTO public.book_court_cases(book_id,title_snapshot,created_by_member_id,legacy_id)
  VALUES (p_book_id,v_book_title,v_creator_id,p_legacy_id)
  ON CONFLICT (created_by_member_id,legacy_id) DO NOTHING
  RETURNING id INTO v_case_id;

  IF v_case_id IS NULL THEN
    SELECT c.id INTO v_case_id FROM public.book_court_cases AS c
    WHERE c.created_by_member_id=v_creator_id AND c.legacy_id=p_legacy_id;
    RETURN v_case_id;
  END IF;

  INSERT INTO public.book_court_roles(case_id,role_key,member_id) VALUES
    (v_case_id,'chaos',p_chaos_member_id),
    (v_case_id,'author',p_author_member_id),
    (v_case_id,'critic',p_critic_member_id);
  RETURN v_case_id;
END;
$$;

COMMIT;
