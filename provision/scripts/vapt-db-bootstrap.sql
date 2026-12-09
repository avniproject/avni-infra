-- Database prerequisites for the VAPT environment. Run with `make vapt-db-bootstrap` (configure/),
-- which opens the tunnel and supplies the passwords as environment variables.
--
-- Run it TWICE, as db-bootstrap.sql explains for load-test: once before avni-server first
-- starts (extensions and roles, or Flyway dies on migration 1.64.5), and once after Flyway has
-- finished (the grant covers only tables that exist when it runs). Idempotent; the grant is
-- skipped while the migrations have not created grant_all_on_all yet.
--
-- On top of avni-server's prerequisites, the reporting host's two metadata databases:
--   reportingdb / reporting_user  Metabase's application database, which avni-server also
--                                 reads directly (METABASE_DB_*), as production's reportingdb
--   superset / superset_user      Tanuh Superset's metadata database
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

-- --- Reporting metadata databases ---------------------------------------------------------------
\getenv mb_pass VAPT_METABASE_DB_PASSWORD
\getenv ss_pass VAPT_SUPERSET_DB_PASSWORD
SELECT :'mb_pass' <> '' AND :'ss_pass' <> '' AS passwords_present \gset
\if :passwords_present
\else
  \echo 'VAPT_METABASE_DB_PASSWORD or VAPT_SUPERSET_DB_PASSWORD is not set -- run through make vapt-db-bootstrap'
  \quit
\endif

SELECT 'CREATE ROLE reporting_user LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_user') \gexec
SELECT 'CREATE ROLE superset_user LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'superset_user') \gexec
ALTER ROLE reporting_user PASSWORD :'mb_pass';
ALTER ROLE superset_user PASSWORD :'ss_pass';

-- RDS's master user is not a true superuser: it may create a database owned by another role only
-- as a member of that role.
GRANT reporting_user TO openchs;
GRANT superset_user TO openchs;

SELECT 'CREATE DATABASE reportingdb OWNER reporting_user' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'reportingdb') \gexec
SELECT 'CREATE DATABASE superset OWNER superset_user' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'superset') \gexec
