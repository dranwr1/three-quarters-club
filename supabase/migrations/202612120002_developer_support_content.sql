BEGIN;

CREATE TABLE IF NOT EXISTS public.developer_support_content (
  id text PRIMARY KEY CHECK (id = 'public'),
  content jsonb NOT NULL DEFAULT
    '{"credit":"تم تطوير هذا الموقع من خلال فريق عمل دكتور أنور","contacts":[{"label":"Instagram","url":"https://www.instagram.com/"}],"methods":[]}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT developer_support_content_shape CHECK (
    jsonb_typeof(content) = 'object'
    AND jsonb_typeof(content->'credit') = 'string'
    AND jsonb_typeof(content->'contacts') = 'array'
    AND jsonb_typeof(content->'methods') = 'array'
    AND char_length(content::text) <= 20000
  )
);

ALTER TABLE public.developer_support_content ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.developer_support_content FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.developer_support_content TO anon, authenticated;
GRANT INSERT, UPDATE ON public.developer_support_content TO authenticated;

DROP POLICY IF EXISTS developer_support_content_public_read
  ON public.developer_support_content;
CREATE POLICY developer_support_content_public_read
  ON public.developer_support_content
  FOR SELECT TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS developer_support_content_admin_insert
  ON public.developer_support_content;
CREATE POLICY developer_support_content_admin_insert
  ON public.developer_support_content
  FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = '6d11154d-af6b-4872-9252-df019a0226f8'::uuid);

DROP POLICY IF EXISTS developer_support_content_admin_update
  ON public.developer_support_content;
CREATE POLICY developer_support_content_admin_update
  ON public.developer_support_content
  FOR UPDATE TO authenticated
  USING (auth.uid() = '6d11154d-af6b-4872-9252-df019a0226f8'::uuid)
  WITH CHECK (auth.uid() = '6d11154d-af6b-4872-9252-df019a0226f8'::uuid);

INSERT INTO public.developer_support_content (id)
VALUES ('public')
ON CONFLICT (id) DO NOTHING;

COMMIT;
