PRAGMA foreign_keys = ON;

CREATE TEMP TABLE _schema_assertions (
  assertion TEXT PRIMARY KEY,
  passed INTEGER NOT NULL CHECK (passed = 1)
);

INSERT INTO _schema_assertions
SELECT 'cleanup_jobs lease column', COUNT(*) = 1
FROM pragma_table_info('cleanup_jobs')
WHERE name = 'lease_until';

INSERT INTO _schema_assertions
SELECT 'media cleanup table', COUNT(*) = 1
FROM sqlite_master
WHERE type = 'table' AND name = 'media_cleanup_jobs';

INSERT INTO media_cleanup_jobs (
  id, couple_id, object_key, requested_by, status, created_at, updated_at
) VALUES (
  'job-1', 'couple-1', 'moments/couple-1/moment-1.jpg', 'user-1',
  'pending', '2027-01-01T00:00:00.000Z', '2027-01-01T00:00:00.000Z'
);

INSERT INTO media_cleanup_jobs (
  id, couple_id, object_key, requested_by, status, created_at, updated_at
) VALUES (
  'job-duplicate', 'couple-1', 'moments/couple-1/moment-1.jpg', 'user-1',
  'pending', '2027-01-01T00:00:01.000Z', '2027-01-01T00:00:01.000Z'
) ON CONFLICT(object_key) DO NOTHING;

INSERT INTO _schema_assertions
SELECT 'media object key idempotency', COUNT(*) = 1
FROM media_cleanup_jobs
WHERE object_key = 'moments/couple-1/moment-1.jpg';

UPDATE media_cleanup_jobs
SET status = 'processing', attempts = attempts + 1,
    lease_until = '2027-01-01T00:02:00.000Z'
WHERE id = 'job-1' AND status = 'pending';

INSERT INTO _schema_assertions
SELECT 'cleanup lease claim', COUNT(*) = 1
FROM media_cleanup_jobs
WHERE id = 'job-1' AND status = 'processing'
  AND lease_until IS NOT NULL AND attempts = 1;

UPDATE media_cleanup_jobs
SET status = 'pending', lease_until = NULL,
    next_attempt_at = '2027-01-01T00:00:05.000Z'
WHERE id = 'job-1';

INSERT INTO _schema_assertions
SELECT 'cleanup retry schedule', COUNT(*) = 1
FROM media_cleanup_jobs
WHERE id = 'job-1' AND status = 'pending'
  AND next_attempt_at = '2027-01-01T00:00:05.000Z';

SELECT assertion FROM _schema_assertions ORDER BY assertion;
