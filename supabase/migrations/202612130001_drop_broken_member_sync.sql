-- public.members has no "email" column, so sync_member_user_id() raises an error
-- for any auth.users row inserted already confirmed, which aborts that sign-up.
-- It cannot link anyone, so remove it. Members are linked by members.user_id.

BEGIN;
DROP TRIGGER IF EXISTS on_auth_user_created_sync_member ON auth.users;
DROP FUNCTION IF EXISTS public.sync_member_user_id();
COMMIT;
