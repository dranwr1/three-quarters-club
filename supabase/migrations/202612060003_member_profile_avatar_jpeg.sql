BEGIN;

UPDATE storage.buckets
SET file_size_limit=2097152,
    allowed_mime_types=ARRAY['image/webp','image/jpeg']::text[]
WHERE id='member-avatars';

COMMIT;
