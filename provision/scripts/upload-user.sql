-- upload-user's Avni user, on a fresh install: run by provision/scripts/upload-user.sh, after
-- avni-server's first start (Flyway must have built the schema). Idempotent.
--
-- The rules server signs in as upload-user during CSV uploads, to call avni-server's /upload and
-- /upload/media (both need UploadMetadataAndData, which an account admin holds). On existing
-- installs it was made by hand. Here it is made in the shape of admin, the super-admin Flyway
-- creates: a copy of admin's row with its own uuid and name, no organisation, and an account
-- admin of the same account.
--
-- The copy is built from the users table's columns at run time, so a column a later migration
-- adds is copied too, rather than missed by a fixed list.
--
-- Prints "UPLOAD-USER-UUID <uuid>", which upload-user.sh reads to give the Cognito user its
-- custom:userUUID.

\set ON_ERROR_STOP on

DO $$
DECLARE
  cols text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM users WHERE username = 'admin') THEN
    RAISE EXCEPTION 'no admin user: has avni-server started once, so Flyway built the schema?';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM users WHERE username = 'upload-user') THEN
    SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position) INTO cols
      FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'users'
       AND column_name NOT IN ('id', 'uuid', 'username', 'name', 'email', 'phone_number',
                               'created_date_time', 'last_modified_date_time');
    EXECUTE format(
      'INSERT INTO users (uuid, username, name, created_date_time, last_modified_date_time, %1$s)
       SELECT uuid_generate_v4()::text, ''upload-user'', ''upload-user'', now(), now(), %1$s
         FROM users WHERE username = ''admin''', cols);
    RAISE NOTICE 'created upload-user';
  END IF;

  INSERT INTO account_admin (name, account_id, admin_id)
  SELECT 'upload-user', aa.account_id, u.id
    FROM account_admin aa
    JOIN users a ON a.id = aa.admin_id AND a.username = 'admin'
    CROSS JOIN users u
   WHERE u.username = 'upload-user'
     AND NOT EXISTS (SELECT 1 FROM account_admin x WHERE x.admin_id = u.id AND x.account_id = aa.account_id);
END
$$;

SELECT uuid AS upload_uuid FROM users WHERE username = 'upload-user' \gset
\echo UPLOAD-USER-UUID :upload_uuid
