BEGIN;

CREATE OR REPLACE FUNCTION public.admin_adjust_member_points(
  p_member_id uuid,
  p_delta integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_balance integer;
BEGIN
  IF auth.uid() IS DISTINCT FROM '6d11154d-af6b-4872-9252-df019a0226f8'::uuid THEN
    RAISE EXCEPTION 'هذه العملية متاحة لمدير النادي فقط.' USING ERRCODE='42501';
  END IF;

  IF p_delta IS NULL OR p_delta=0 OR p_delta NOT BETWEEN -1000 AND 1000 THEN
    RAISE EXCEPTION 'يجب أن يكون تعديل النقاط عددًا صحيحًا بين 1 و1000 أو بين -1000 و-1.'
      USING ERRCODE='22023';
  END IF;

  PERFORM 1 FROM public.members WHERE id=p_member_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'العضو غير موجود.' USING ERRCODE='P0002';
  END IF;

  SELECT COALESCE(sum(points),0)::integer INTO v_balance
  FROM public.points
  WHERE member_id=p_member_id;

  IF v_balance+p_delta<0 THEN
    RAISE EXCEPTION 'لا يمكن أن يصبح رصيد العضو أقل من صفر. الرصيد الحالي % نقطة.',v_balance
      USING ERRCODE='22023';
  END IF;

  INSERT INTO public.points(member_id,achievement,points,achievement_key,reference_id)
  VALUES (
    p_member_id,
    CASE WHEN p_delta>0 THEN 'إضافة نقاط إدارية' ELSE 'خصم نقاط إداري' END,
    p_delta,
    'admin_adjustment_'||gen_random_uuid()::text,
    NULL
  );

  RETURN jsonb_build_object('success',true,'balance',v_balance+p_delta);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_adjust_member_points(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_adjust_member_points(uuid,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_club_member(p_member_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_name text;
  v_user_id uuid;
  v_constraint text;
  v_table text;
BEGIN
  IF auth.uid() IS DISTINCT FROM '6d11154d-af6b-4872-9252-df019a0226f8'::uuid THEN
    RAISE EXCEPTION 'هذه العملية متاحة لمدير النادي فقط.' USING ERRCODE='42501';
  END IF;

  SELECT name,user_id INTO v_name,v_user_id
  FROM public.members
  WHERE id=p_member_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'العضو غير موجود أو أُزيل سابقًا.' USING ERRCODE='P0002';
  END IF;

  IF v_user_id=auth.uid() THEN
    RAISE EXCEPTION 'لا يمكن إزالة عضوية حساب المدير الحالي.' USING ERRCODE='42501';
  END IF;

  DELETE FROM public.points WHERE member_id=p_member_id;
  DELETE FROM public.members WHERE id=p_member_id;

  RETURN jsonb_build_object(
    'success',true,
    'member_id',p_member_id,
    'name',v_name,
    'auth_account_deleted',false,
    'avatar_deleted',false
  );
EXCEPTION
  WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS v_constraint=CONSTRAINT_NAME,v_table=TABLE_NAME;
    RAISE EXCEPTION USING
      ERRCODE='23503',
      MESSAGE=format(
        'تعذر حذف العضو لوجود سجل تاريخي مرتبط في جدول %s (القيد %s). لم تُحذف بياناته؛ راجع المحكمة أو العجلة قبل الإزالة.',
        COALESCE(v_table,'غير معروف'),
        COALESCE(v_constraint,'غير معروف')
      );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_club_member(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_club_member(uuid) TO authenticated;

COMMIT;
