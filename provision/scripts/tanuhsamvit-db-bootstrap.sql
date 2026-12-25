-- Database prerequisites for tanuhsamvit, Tanuh's dedicated Avni. Run with
-- `make tanuhsamvit-db-bootstrap` (configure/), which opens the tunnel and supplies the passwords
-- as environment variables.
--
-- Run it TWICE, as vapt-db-bootstrap.sql: once before avni-server first starts (extensions and
-- roles, or Flyway dies on migration 1.64.5), and once after Flyway has finished (the grant
-- covers only tables that exist when it runs). Idempotent; the grant is skipped while the
-- migrations have not created grant_all_on_all yet.
--
-- On top of avni-server's prerequisites, two more databases:
--   avni_int / avni_int           avni-integration-service, as production's avni_int
--   superset / superset_user      Tanuh Superset's metadata database
-- No Metabase here, so no reportingdb.
-- Passwords come from SSM through the environment (\getenv), never from this file.

\set ON_ERROR_STOP on

-- --- avni-server (from db-bootstrap.sql) -------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS ltree;
CREATE EXTENSION IF NOT EXISTS hstore;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'demo') THEN
    CREATE ROLE demo WITH NOINHERIT NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'openchs_impl') THEN
    CREATE ROLE openchs_impl;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'organisation_user') THEN
    CREATE ROLE organisation_user CREATEROLE ADMIN openchs_impl;
  END IF;
END
$$;

GRANT demo TO openchs WITH ADMIN OPTION;
GRANT openchs_impl TO openchs WITH ADMIN OPTION;

-- After Flyway only: the function and the organisation table come from avni-server's migrations.
-- PL/pgSQL resolves names only on the branch it runs, so the first run passes over this.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'grant_all_on_all') THEN
    PERFORM grant_all_on_all((SELECT db_user FROM organisation WHERE id = 1));
  END IF;
END
$$;

-- --- Integration and Superset databases ---------------------------------------------------------
\getenv int_pass TSV_INTEGRATION_DB_PASSWORD
\getenv ss_pass TSV_SUPERSET_DB_PASSWORD
SELECT :'int_pass' <> '' AND :'ss_pass' <> '' AS passwords_present \gset
\if :passwords_present
\else
  \echo 'TSV_INTEGRATION_DB_PASSWORD or TSV_SUPERSET_DB_PASSWORD is not set -- run through make tanuhsamvit-db-bootstrap'
  \quit
\endif

SELECT 'CREATE ROLE avni_int LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'avni_int') \gexec
SELECT 'CREATE ROLE superset_user LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'superset_user') \gexec
ALTER ROLE avni_int PASSWORD :'int_pass';
ALTER ROLE superset_user PASSWORD :'ss_pass';

-- RDS's master user is not a true superuser: it may create a database owned by another role only
-- as a member of that role.
GRANT avni_int TO openchs;
GRANT superset_user TO openchs;

SELECT 'CREATE DATABASE avni_int OWNER avni_int' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'avni_int') \gexec
SELECT 'CREATE DATABASE superset OWNER superset_user' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'superset') \gexec

-- avni-integration-service's migrations call uuid_generate_v4() but never create the extension.
-- Last, because \connect leaves the openchs database.
\connect avni_int
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
