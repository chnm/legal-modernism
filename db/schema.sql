\restrict dbmate

-- Dumped from database version 17.11 (Debian 17.11-1.pgdg13+2)
-- Dumped by pg_dump version 18.7 (Homebrew)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: cap; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA cap;


--
-- Name: cap_citations; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA cap_citations;


--
-- Name: english_reports; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA english_reports;


--
-- Name: freelaw; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA freelaw;


--
-- Name: legalhist; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA legalhist;


--
-- Name: moml; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA moml;


--
-- Name: moml_archive; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA moml_archive;


--
-- Name: SCHEMA moml_archive; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA moml_archive IS 'Original MOML metadata tables, kept unchanged after the move to moml.volumes and moml.editions (issue #142); to be dropped by a later migration';


--
-- Name: moml_citations; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA moml_citations;


--
-- Name: opinion_citations; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA opinion_citations;


--
-- Name: SCHEMA opinion_citations; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA opinion_citations IS 'Citations detected by cite-detector-cap in the text of cap.opinions and linked by cite-linker-cap (issue #74): the twin of moml_citations for the CAP corpus. Not CAP''s own citation graph, which is cap_citations.';


--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

-- *not* creating schema, since initdb creates it


--
-- Name: stats; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA stats;


--
-- Name: sys_admin; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA sys_admin;


--
-- Name: textbooks; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA textbooks;


--
-- Name: to_delete; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA to_delete;


--
-- Name: pg_trgm; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;


--
-- Name: EXTENSION pg_trgm; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pg_trgm IS 'text similarity measurement and index searching based on trigrams';


--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: check_edition_copy(); Type: FUNCTION; Schema: moml; Owner: -
--

CREATE FUNCTION moml.check_edition_copy() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  official moml.editions%ROWTYPE;
  cur moml.editions%ROWTYPE;
BEGIN
  SELECT * INTO cur FROM moml.editions WHERE bibliographicid = NEW.bibliographicid;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  IF cur.copy_of IS NOT NULL THEN
    SELECT * INTO official FROM moml.editions WHERE bibliographicid = cur.copy_of;
    IF official.copy_of IS NOT NULL THEN
      RAISE EXCEPTION 'edition % is a copy of %, which is itself a copy of %',
        cur.bibliographicid, cur.copy_of, official.copy_of;
    END IF;
    IF official.work_id <> cur.work_id THEN
      RAISE EXCEPTION 'edition % (work %) is a copy of % (work %); copies share a work',
        cur.bibliographicid, cur.work_id, cur.copy_of, official.work_id;
    END IF;
    IF EXISTS (SELECT 1 FROM moml.editions WHERE copy_of = cur.bibliographicid) THEN
      RAISE EXCEPTION 'edition % is a copy of % and has copies of its own',
        cur.bibliographicid, cur.copy_of;
    END IF;
  ELSIF EXISTS (SELECT 1 FROM moml.editions
                WHERE copy_of = cur.bibliographicid AND work_id <> cur.work_id) THEN
    RAISE EXCEPTION 'edition % is in work %, and a copy of it is in another work',
      cur.bibliographicid, cur.work_id;
  END IF;
  RETURN NULL;
END $$;


--
-- Name: prefer_hathitrust_copies(); Type: FUNCTION; Schema: moml; Owner: -
--

CREATE FUNCTION moml.prefer_hathitrust_copies() RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  n integer;
BEGIN
  WITH member AS (
    -- (the Gale edition that names the group, a copy in it, the copy's rank)
    SELECT mv.bibliographicid AS grp, hv.bibliographicid AS copy,
           row_number() OVER (PARTITION BY mv.bibliographicid
                              ORDER BY hv.year NULLS LAST, hv.psmid) AS rank
    FROM moml.hathitrust_volumes h
    JOIN moml.volumes hv ON hv.psmid = h.psmid
    JOIN moml.volumes mv ON mv.psmid = h.moml_psmid
    WHERE (SELECT count(*) FROM moml.volumes x WHERE x.bibliographicid = mv.bibliographicid) = 1
  ), official AS (
    SELECT grp, copy AS official FROM member WHERE rank = 1
  ), want AS (
    SELECT m.copy AS bibliographicid, NULLIF(o.official, m.copy) AS copy_of
    FROM member m JOIN official o USING (grp)
    UNION ALL
    SELECT o.grp, o.official FROM official o
  )
  UPDATE moml.editions e
     SET copy_of = w.copy_of
    FROM want w
   WHERE w.bibliographicid = e.bibliographicid
     AND e.copy_of IS DISTINCT FROM w.copy_of;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;


--
-- Name: FUNCTION prefer_hathitrust_copies(); Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON FUNCTION moml.prefer_hathitrust_copies() IS 'Makes the earliest HathiTrust copy of an edition its official copy and points the Gale edition and the other HathiTrust copies at it (editions.copy_of), from moml.hathitrust_volumes (issue #402). Safe to repeat.';


--
-- Name: chnm_authorize(text, text, text, text, boolean); Type: PROCEDURE; Schema: sys_admin; Owner: -
--

CREATE PROCEDURE sys_admin.chnm_authorize(IN v_flag text, IN v_schema_privs text, IN v_schema_table_privs text, IN v_role text, IN v_dryrun boolean)
    LANGUAGE plpgsql
    AS $$
DECLARE
    rec record;
    cnt int;
BEGIN
    if v_dryrun = TRUE then
	raise notice 'dry run';
    end if;
    cnt := 0;
    for rec in (
        SELECT distinct(table_schema)
        FROM information_schema.tables
        WHERE table_schema NOT IN ('pg_catalog', 'information_schema', 'sys_admin')
    )
    loop
        cnt := cnt + 1;
	raise notice '';
	raise notice 'SCHEMA: %', rec.table_schema;
	if v_flag = 'grant' then
	    raise notice 'GRANT % ON SCHEMA % TO %;', v_schema_privs, rec.table_schema, v_role;
	    raise notice 'GRANT % ON ALL TABLES IN SCHEMA % TO %;', v_schema_table_privs, rec.table_schema, v_role;
	    if v_dryrun = FALSE then
	        execute format ('GRANT %s ON SCHEMA %I TO %I;', v_schema_privs, rec.table_schema, v_role);
	        execute format ('GRANT %s ON ALL TABLES IN SCHEMA %I TO %I;', v_schema_table_privs, rec.table_schema, v_role);
	    end if;
	end if;
        if v_flag = 'revoke' then
	    raise notice 'REVOKE % ON SCHEMA % FROM %;', v_schema_privs, rec.table_schema, v_role;
	    raise notice 'REVOKE % ON ALL TABLES IN SCHEMA % FROM %;', v_schema_table_privs, rec.table_schema, v_role;
	    if v_dryrun = FALSE then
	        execute format ('REVOKE %s ON SCHEMA %I FROM %I;', v_schema_privs, rec.table_schema, v_role);
	        execute format ('REVOKE %s ON ALL TABLES IN SCHEMA %I FROM %I;', v_schema_table_privs, rec.table_schema, v_role);
	    end if;
	end if;
    end loop;
    raise notice 'Schema Count: %', cnt;

    raise notice '';
    raise notice '###############################################################';
    raise notice '';

    raise notice '';
    raise notice '######################';
    raise notice '###     TABLES     ###';
    raise notice '######################';
    raise notice '';

    cnt := 0;
    for rec in (
        SELECT table_schema, table_name
        FROM information_schema.tables
        WHERE table_schema NOT IN ('pg_catalog', 'information_schema', 'sys_admin')
    )
    loop
        cnt := cnt + 1;
        raise notice '%.%', rec.table_schema, rec.table_name;
    end loop;
    raise notice 'Tables Count: %', cnt;

    raise notice '';
    raise notice '#####################';
    raise notice '###     VIEWS     ###';
    raise notice '#####################';
    raise notice '';

    cnt := 0;
    for rec in (
        SELECT table_schema, table_name
        FROM information_schema.views
        WHERE table_schema NOT IN ('pg_catalog', 'information_schema', 'sys_admin')
    )
    loop
        cnt := cnt + 1;
        raise notice '%.%', rec.table_schema, rec.table_name;
    end loop;
    raise notice 'Views Count: %', cnt;

    raise notice '';
    raise notice '#########################';
    raise notice '###     SEQUENCES     ###';
    raise notice '#########################';
    raise notice '';

    cnt := 0;
    for rec in (
        SELECT sequence_schema, sequence_name
	FROM information_schema.sequences
	WHERE sequence_schema NOT IN ('pg_catalog', 'information_schema', 'sys_admin')
    )
    loop
        cnt := cnt + 1;
        raise notice '%.%', rec.sequence_schema, rec.sequence_name;
    end loop;
    raise notice 'Sequences Count: %', cnt;

    raise notice '';
    raise notice '#########################';
    raise notice '###     FUNCTIONS     ###';
    raise notice '#########################';
    raise notice '';

    cnt := 0;
    for rec in (
        SELECT routine_schema, routine_name
        FROM information_schema.routines
	WHERE routine_type = 'FUNCTION'
	AND routine_schema NOT IN ('pg_catalog', 'information_schema', 'sys_admin')
    )
    loop
        cnt := cnt + 1;
        raise notice '%.%', rec.routine_schema, rec.routine_name;
    end loop;
    raise notice 'Functions Count: %', cnt;
END;
$$;


--
-- Name: chnm_reassign_database_owner(text); Type: PROCEDURE; Schema: sys_admin; Owner: -
--

CREATE PROCEDURE sys_admin.chnm_reassign_database_owner(IN v_owner text)
    LANGUAGE plpgsql
    AS $$
DECLARE
  r record;
BEGIN
  FOR r IN

    -- tables
    select 'ALTER TABLE "' || table_schema || '"."' || table_name || '" OWNER TO ' || v_owner || ';' as a
    from information_schema.tables
    where table_schema not in ('pg_catalog' , 'pg_toast', 'information_schema')

    union all

    -- sequences
    select 'ALTER SEQUENCE "' || sequence_schema || '"."' || sequence_name || '" OWNER TO ' || v_owner || ';' as a
    from information_schema.sequences
    where sequence_schema not in ('pg_catalog' , 'pg_toast', 'information_schema')

    union all

    -- views
    select 'ALTER VIEW "' || table_schema || '"."' || table_name || '" OWNER TO ' || v_owner || ';' as a
    from information_schema.views
    where table_schema not in ('pg_catalog' , 'pg_toast', 'information_schema')

    union all

    -- functions and procedures
    select 'ALTER ROUTINE "'||nsp.nspname||'"."'||p.proname||'"('||pg_get_function_identity_arguments(p.oid)||') OWNER TO ' || v_owner || ';' as a
    from pg_proc p join pg_namespace nsp ON p.pronamespace = nsp.oid
    where nsp.nspname not in ('pg_catalog' , 'pg_toast', 'information_schema')

    union all

    -- schemas
    select 'ALTER SCHEMA "' || schema_name || '" OWNER TO ' || v_owner
    from information_schema.schemata
    where schema_name not in ('pg_catalog' , 'pg_toast', 'information_schema')

    union all

    -- database
    select 'ALTER DATABASE "' || current_database() || '" OWNER TO ' || v_owner
  LOOP
    RAISE NOTICE '%', r.a;
    EXECUTE r.a;
  END LOOP;
END;
$$;


--
-- Name: chnm_revoke_role_from_all(text, boolean); Type: PROCEDURE; Schema: sys_admin; Owner: -
--

CREATE PROCEDURE sys_admin.chnm_revoke_role_from_all(IN p_role text, IN p_dry_run boolean DEFAULT true)
    LANGUAGE plpgsql
    AS $$
DECLARE
    r           RECORD;
    sql_stmt    TEXT;
    role_oid    OID;
    obj_count   INT := 0;
BEGIN

    -- ── Validate role exists ──────────────────────────────────────────────────
    SELECT oid INTO role_oid FROM pg_roles WHERE rolname = p_role;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Role "%" does not exist', p_role;
    END IF;

    RAISE NOTICE '==========================================';
    IF p_dry_run THEN
        RAISE NOTICE ' DRY RUN — no changes will be made';
    ELSE
        RAISE NOTICE ' LIVE RUN — revoking all grants from: %', p_role;
    END IF;
    RAISE NOTICE '==========================================';


    -- ── Tables & Views ────────────────────────────────────────────────────────
    -- information_schema.role_table_grants covers both base tables and views.
    -- Materialized views are NOT included here (handled separately below).
    FOR r IN
        SELECT DISTINCT table_schema, table_name, privilege_type
        FROM information_schema.role_table_grants
        WHERE grantee      = p_role
          AND table_schema NOT IN ('pg_catalog', 'information_schema')
        ORDER BY table_schema, table_name, privilege_type
    LOOP
        sql_stmt := format(
            'REVOKE %s ON TABLE %I.%I FROM %I',
            r.privilege_type, r.table_schema, r.table_name, p_role
        );
        RAISE NOTICE '[table/view] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Materialized Views ────────────────────────────────────────────────────
    -- pg_matviews + pg_class ACL is the reliable source; information_schema
    -- does not expose mat view grants.
    FOR r IN
        SELECT
            n.nspname          AS schema,
            c.relname          AS matview,
            acl.privilege_type
        FROM pg_class c
        JOIN pg_namespace n   ON n.oid = c.relnamespace
        CROSS JOIN aclexplode(c.relacl) AS acl
        WHERE c.relkind        = 'm'
          AND acl.grantee      = role_oid
          AND n.nspname NOT IN ('pg_catalog', 'information_schema')
        ORDER BY n.nspname, c.relname, acl.privilege_type
    LOOP
        sql_stmt := format(
            'REVOKE %s ON TABLE %I.%I FROM %I',
            r.privilege_type, r.schema, r.matview, p_role
        );
        RAISE NOTICE '[matview] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Sequences ─────────────────────────────────────────────────────────────
    FOR r IN
        SELECT DISTINCT object_schema, object_name, privilege_type
        FROM information_schema.role_usage_grants
        WHERE grantee       = p_role
          AND object_type   = 'SEQUENCE'
          AND object_schema NOT IN ('pg_catalog', 'information_schema')
        ORDER BY object_schema, object_name, privilege_type
    LOOP
        sql_stmt := format(
            'REVOKE %s ON SEQUENCE %I.%I FROM %I',
            r.privilege_type, r.object_schema, r.object_name, p_role
        );
        RAISE NOTICE '[sequence] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Functions & Procedures ────────────────────────────────────────────────
    -- Join to pg_proc to capture the full argument signature so overloaded
    -- functions are handled correctly.
    FOR r IN
        SELECT DISTINCT
            g.routine_schema,
            g.routine_name,
            g.privilege_type,
            pg_get_function_identity_arguments(p.oid) AS args
        FROM information_schema.role_routine_grants g
        JOIN pg_proc p
          ON p.proname      = g.routine_name
         AND p.pronamespace = (
             SELECT oid FROM pg_namespace WHERE nspname = g.routine_schema
         )
        WHERE g.grantee        = p_role
          AND g.routine_schema NOT IN ('pg_catalog', 'information_schema')
        ORDER BY g.routine_schema, g.routine_name, g.privilege_type
    LOOP
        sql_stmt := format(
            'REVOKE %s ON FUNCTION %I.%I(%s) FROM %I',
            r.privilege_type,
            r.routine_schema, r.routine_name, r.args,
            p_role
        );
        RAISE NOTICE '[function] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Schemas ───────────────────────────────────────────────────────────────
    FOR r IN
        SELECT nspname, acl.privilege_type
        FROM pg_namespace
        CROSS JOIN aclexplode(nspacl) AS acl
        WHERE acl.grantee = role_oid
          AND nspname NOT IN ('pg_catalog', 'information_schema', 'pg_toast')
        ORDER BY nspname, acl.privilege_type
    LOOP
        sql_stmt := format(
            'REVOKE %s ON SCHEMA %I FROM %I',
            r.privilege_type, r.nspname, p_role
        );
        RAISE NOTICE '[schema] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Databases ─────────────────────────────────────────────────────────────
    FOR r IN
        SELECT datname, acl.privilege_type
        FROM pg_database
        CROSS JOIN aclexplode(datacl) AS acl
        WHERE acl.grantee = role_oid
        ORDER BY datname, acl.privilege_type
    LOOP
        sql_stmt := format(
            'REVOKE %s ON DATABASE %I FROM %I',
            r.privilege_type, r.datname, p_role
        );
        RAISE NOTICE '[database] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Default Privileges ────────────────────────────────────────────────────
    -- LEFT JOIN handles database-wide rules (defaclnamespace = 0) which have
    -- no matching pg_namespace row. Those appear with schema = '(global)'.
    FOR r IN
        SELECT
            COALESCE(n.nspname, '(global)')  AS schema,
            CASE d.defaclobjtype
                WHEN 'r' THEN 'TABLES'
                WHEN 'S' THEN 'SEQUENCES'
                WHEN 'f' THEN 'FUNCTIONS'
                WHEN 'T' THEN 'TYPES'
                WHEN 'n' THEN 'SCHEMAS'
            END                              AS obj_type,
            acl.privilege_type,
            pg_get_userbyid(d.defaclrole)    AS owner,
            n.nspname                        AS raw_schema   -- NULL = global
        FROM pg_default_acl d
        LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
        CROSS JOIN aclexplode(d.defaclacl) AS acl
        WHERE acl.grantee = role_oid
        ORDER BY schema, obj_type, acl.privilege_type
    LOOP
        IF r.raw_schema IS NOT NULL THEN
            -- Schema-scoped default privilege
            sql_stmt := format(
                'ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I REVOKE %s ON %s FROM %I',
                r.owner, r.raw_schema, r.privilege_type, r.obj_type, p_role
            );
        ELSE
            -- Database-wide default privilege (no IN SCHEMA clause)
            sql_stmt := format(
                'ALTER DEFAULT PRIVILEGES FOR ROLE %I REVOKE %s ON %s FROM %I',
                r.owner, r.privilege_type, r.obj_type, p_role
            );
        END IF;
        RAISE NOTICE '[default priv] %', sql_stmt;
        IF NOT p_dry_run THEN EXECUTE sql_stmt; END IF;
        obj_count := obj_count + 1;
    END LOOP;


    -- ── Summary ───────────────────────────────────────────────────────────────
    RAISE NOTICE '==========================================';
    RAISE NOTICE 'Statements %: %',
        CASE WHEN p_dry_run THEN 'that would execute' ELSE 'executed' END,
        obj_count;
    IF p_dry_run THEN
        RAISE NOTICE 'Re-run with p_dry_run => FALSE to apply changes.';
    END IF;
    RAISE NOTICE '==========================================';

END;
$$;


--
-- Name: chnm_revoke_role_from_users(text); Type: PROCEDURE; Schema: sys_admin; Owner: -
--

CREATE PROCEDURE sys_admin.chnm_revoke_role_from_users(IN v_role text)
    LANGUAGE plpgsql
    AS $$
DECLARE
    rec record;
BEGIN
    for rec in (
        WITH roles as (
            SELECT
                rolname, rolsuper, rolinherit,
                rolcreaterole, rolcreatedb, rolcanlogin,
                rolreplication, rolconnlimit, rolvaliduntil, rolbypassrls,
                ARRAY(SELECT rolname FROM pg_auth_members m JOIN pg_roles g ON (m.roleid = g.oid) WHERE m.member = r.oid) AS memberof
            FROM pg_roles r
	)
	SELECT * FROM roles WHERE
	    v_role = ANY(memberof)
    )
    loop
        raise notice 'REVOKE % FROM %;', v_role, rec.rolname;
        execute format ('REVOKE %I FROM %I;', v_role, rec.rolname);
    end loop;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: cases; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.cases (
    id bigint NOT NULL,
    name_abbreviation text NOT NULL,
    name text NOT NULL,
    decision_year integer,
    decision_date date,
    first_page integer,
    last_page integer,
    volume text NOT NULL,
    reporter bigint NOT NULL,
    court bigint NOT NULL,
    jurisdiction bigint NOT NULL,
    url text NOT NULL,
    frontend_url text NOT NULL,
    frontend_pdf_url text NOT NULL,
    decision_date_raw text NOT NULL,
    docket_number text,
    first_page_raw text NOT NULL,
    last_page_raw text NOT NULL,
    analysis jsonb NOT NULL,
    provenance jsonb NOT NULL,
    judges jsonb NOT NULL,
    parties jsonb NOT NULL,
    attorneys jsonb NOT NULL,
    last_updated timestamp with time zone NOT NULL,
    imported timestamp with time zone NOT NULL
);


--
-- Name: citations; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.citations (
    cite text NOT NULL,
    type text NOT NULL,
    "case" bigint NOT NULL
);


--
-- Name: courts; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.courts (
    id bigint NOT NULL,
    name text NOT NULL,
    name_abbreviation text NOT NULL,
    slug text NOT NULL,
    url text NOT NULL
);


--
-- Name: jurisdictions; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.jurisdictions (
    id bigint NOT NULL,
    name_long text NOT NULL,
    name text NOT NULL,
    slug text NOT NULL,
    whitelisted boolean NOT NULL,
    url text NOT NULL
);


--
-- Name: opinions; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.opinions (
    "case" bigint NOT NULL,
    type text NOT NULL,
    author jsonb NOT NULL,
    text text NOT NULL,
    id bigint NOT NULL
);


--
-- Name: COLUMN opinions.id; Type: COMMENT; Schema: cap; Owner: -
--

COMMENT ON COLUMN cap.opinions.id IS 'Surrogate key added by migration 20260926130000 (issue #74): ("case", type) is not unique, a case can carry several opinions of one type. Backfilled in heap order; new rows take the identity default.';


--
-- Name: opinions_id_seq; Type: SEQUENCE; Schema: cap; Owner: -
--

ALTER TABLE cap.opinions ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME cap.opinions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: reporter_abbreviations; Type: MATERIALIZED VIEW; Schema: cap; Owner: -
--

CREATE MATERIALIZED VIEW cap.reporter_abbreviations AS
 WITH extracted AS (
         SELECT COALESCE("substring"(c.cite, '^[0-9]+\s+(.+?)\s+[0-9]+[A-Za-z-]*$'::text), "substring"(c.cite, '^(.+?)\s+[0-9]+[A-Za-z-]*$'::text), "substring"(c.cite, '^[0-9]{4}-(.+?)-[0-9]+$'::text)) AS abbreviation
           FROM (cap.citations c
             JOIN cap.cases cs ON ((cs.id = c."case")))
          WHERE ((c.cite !~~ '%;%'::text) AND (cs.decision_year <= 1925))
        )
 SELECT abbreviation,
    count(*) AS n
   FROM extracted
  WHERE (abbreviation ~ '^[A-Za-z]'::text)
  GROUP BY abbreviation
 HAVING (count(*) > 1)
  ORDER BY abbreviation
  WITH NO DATA;


--
-- Name: reporters; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.reporters (
    id bigint NOT NULL,
    url text,
    full_name text,
    short_name text,
    start_year integer,
    end_year integer,
    frontend_url text
);


--
-- Name: reporters_to_jurisdictions; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.reporters_to_jurisdictions (
    reporter integer,
    jurisdiction integer
);


--
-- Name: volumes; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.volumes (
    barcode text NOT NULL,
    reporter text,
    volume_number integer,
    url text,
    volume_number_raw text,
    title text,
    publisher text,
    publication_year integer,
    start_year integer,
    end_year integer,
    nominative_volume_number text,
    nominative_name text,
    series_volume_number text,
    reporter_url text,
    pdf_url text,
    frontend_url text
);


--
-- Name: volumes_to_jurisdictions; Type: TABLE; Schema: cap; Owner: -
--

CREATE TABLE cap.volumes_to_jurisdictions (
    barcode text,
    jurisdiction integer
);


--
-- Name: citations; Type: TABLE; Schema: cap_citations; Owner: -
--

CREATE TABLE cap_citations.citations (
    cites_from integer,
    cites_to integer
);


--
-- Name: metadata; Type: TABLE; Schema: cap_citations; Owner: -
--

CREATE TABLE cap_citations.metadata (
    id integer NOT NULL,
    frontend_url text,
    jurisdiction_name text,
    jurisdiction_id integer,
    court_name_abbreviation text,
    court_id integer,
    reporter__short_name text,
    reporter_id integer,
    name_abbreviation text,
    decision_date_original text,
    cites text,
    decision_year integer,
    decision_date date
);


--
-- Name: cap_to_cap_citations; Type: MATERIALIZED VIEW; Schema: cap_citations; Owner: -
--

CREATE MATERIALIZED VIEW cap_citations.cap_to_cap_citations AS
 SELECT c.cites_from AS from_id,
    f.cites AS from_case_name,
    f.jurisdiction_name AS from_jurisdiction,
    f.jurisdiction_id AS from_jurisdiction_id,
    f.decision_year AS from_year,
    f.court_name_abbreviation AS from_court,
    f.court_id AS from_court_id,
    c.cites_to AS to_id,
    t.cites AS to_case_name,
    t.jurisdiction_name AS to_jurisdiction,
    t.jurisdiction_id AS to_jurisdiction_id,
    t.decision_year AS to_year,
    t.court_name_abbreviation AS to_court,
    t.court_id AS to_court_id
   FROM ((cap_citations.citations c
     LEFT JOIN cap_citations.metadata f ON ((c.cites_from = f.id)))
     LEFT JOIN cap_citations.metadata t ON ((c.cites_to = t.id)))
  WITH NO DATA;


--
-- Name: pagerank; Type: TABLE; Schema: cap_citations; Owner: -
--

CREATE TABLE cap_citations.pagerank (
    id integer,
    raw_score double precision,
    percentile double precision
);


--
-- Name: cases; Type: TABLE; Schema: english_reports; Owner: -
--

CREATE TABLE english_reports.cases (
    id text NOT NULL,
    er_name text,
    er_year integer NOT NULL,
    er_date date NOT NULL,
    er_cite text NOT NULL,
    er_cite_disambiguated text NOT NULL,
    er_parallel_cite text,
    murrell_uid text,
    murrell_year integer,
    murrell_title text,
    er_filename text NOT NULL,
    er_url text,
    court text,
    word_count integer
);


--
-- Name: murrell_title_moves; Type: TABLE; Schema: english_reports; Owner: -
--

CREATE TABLE english_reports.murrell_title_moves (
    id text NOT NULL,
    was_uid text,
    was_year integer,
    was_title text,
    was_word_count integer,
    entry_from text,
    outcome text NOT NULL,
    CONSTRAINT murrell_title_moves_check CHECK (((entry_from IS NULL) = (outcome = 'vacated'::text))),
    CONSTRAINT murrell_title_moves_outcome_check CHECK ((outcome = ANY (ARRAY['filled'::text, 'replaced'::text, 'replaced_unplaced'::text, 'vacated'::text])))
);


--
-- Name: TABLE murrell_title_moves; Type: COMMENT; Schema: english_reports; Owner: -
--

COMMENT ON TABLE english_reports.murrell_title_moves IS 'The records of english_reports.cases whose Murrell entry (murrell_uid, murrell_year, murrell_title, word_count) was moved because it named a neighbouring record on the same page of the reprint (issue #460), with the entry each had before.';


--
-- Name: COLUMN murrell_title_moves.entry_from; Type: COMMENT; Schema: english_reports; Owner: -
--

COMMENT ON COLUMN english_reports.murrell_title_moves.entry_from IS 'The record whose Murrell entry this record now carries; NULL when its entry was taken and none came.';


--
-- Name: COLUMN murrell_title_moves.outcome; Type: COMMENT; Schema: english_reports; Owner: -
--

COMMENT ON COLUMN english_reports.murrell_title_moves.outcome IS 'filled: had no entry and received one. replaced: received one, and its own went to another record. replaced_unplaced: received one, and its own had nowhere to go, so the was_ columns are its only copy. vacated: its entry went to another record and none came; it keeps murrell_year.';


--
-- Name: citations; Type: TABLE; Schema: freelaw; Owner: -
--

CREATE TABLE freelaw.citations (
    id bigint NOT NULL,
    volume text NOT NULL,
    reporter text NOT NULL,
    page text NOT NULL,
    cite text GENERATED ALWAYS AS (((((volume || ' '::text) || reporter) || ' '::text) || page)) STORED,
    type text NOT NULL,
    cluster_id bigint NOT NULL,
    date_created timestamp with time zone,
    date_modified timestamp with time zone,
    CONSTRAINT chk_freelaw_citations_type CHECK ((type = ANY (ARRAY['federal'::text, 'state'::text, 'state_regional'::text, 'specialty'::text, 'scotus_early'::text, 'lexis'::text, 'west'::text, 'neutral'::text, 'journal'::text])))
);


--
-- Name: clusters_to_cap; Type: TABLE; Schema: freelaw; Owner: -
--

CREATE TABLE freelaw.clusters_to_cap (
    cluster_id bigint NOT NULL,
    cap_case_id bigint
);


--
-- Name: cite_to_cap; Type: MATERIALIZED VIEW; Schema: freelaw; Owner: -
--

CREATE MATERIALIZED VIEW freelaw.cite_to_cap AS
 WITH relevant AS (
         SELECT citations.cite,
            citations.cluster_id
           FROM freelaw.citations
          WHERE (citations.type <> ALL (ARRAY['lexis'::text, 'west'::text, 'journal'::text]))
        ), cluster_cap AS (
         SELECT clusters_to_cap.cluster_id,
            clusters_to_cap.cap_case_id
           FROM freelaw.clusters_to_cap
          WHERE (clusters_to_cap.cap_case_id IS NOT NULL)
        UNION
         SELECT r.cluster_id,
            capc."case" AS cap_case_id
           FROM (relevant r
             JOIN cap.citations capc ON ((capc.cite = r.cite)))
          WHERE (NOT (EXISTS ( SELECT 1
                   FROM freelaw.clusters_to_cap a
                  WHERE ((a.cluster_id = r.cluster_id) AND (a.cap_case_id IS NOT NULL)))))
        ), cite_caps AS (
         SELECT r.cite,
            cc.cap_case_id
           FROM (relevant r
             JOIN cluster_cap cc ON ((cc.cluster_id = r.cluster_id)))
        )
 SELECT cite,
    min(cap_case_id) AS cap_case_id
   FROM cite_caps
  GROUP BY cite
 HAVING (count(DISTINCT cap_case_id) = 1)
  WITH NO DATA;


--
-- Name: reporters; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.reporters (
    reporter_standard text NOT NULL,
    reporter_title text,
    level text,
    jurisdiction text,
    year_start integer,
    year_end integer,
    single_vol boolean,
    type text,
    reporter_cap text,
    cited_by_year_from integer,
    paged_volumes integer
);


--
-- Name: COLUMN reporters.paged_volumes; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.reporters.paged_volumes IS 'Volumes 1 through paged_volumes are paginated as one run, so a cite to any of them is keyed by page alone ("2 Dick. 500" is "Dick 500"); NULL when the volumes are paged separately (issue #331).';


--
-- Name: reporters_abbreviations; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.reporters_abbreviations (
    reporter_standard text NOT NULL,
    alt_abbr text NOT NULL,
    CONSTRAINT reporters_abbreviations_distinct_check CHECK ((reporter_standard <> alt_abbr))
);


--
-- Name: all_abbreviations; Type: VIEW; Schema: legalhist; Owner: -
--

CREATE VIEW legalhist.all_abbreviations AS
 SELECT abbreviation,
    jurisdiction,
    (jurisdiction ~~ 'uk%'::text) AS uk
   FROM ( SELECT r.reporter_standard AS abbreviation,
            r.jurisdiction
           FROM legalhist.reporters r
        UNION
         SELECT ra.alt_abbr AS abbreviation,
            r.jurisdiction
           FROM (legalhist.reporters_abbreviations ra
             JOIN legalhist.reporters r ON ((r.reporter_standard = ra.reporter_standard)))
          WHERE (ra.alt_abbr IS NOT NULL)) u
  ORDER BY abbreviation;


--
-- Name: abbrs_cap_not_in_legalhist; Type: VIEW; Schema: legalhist; Owner: -
--

CREATE VIEW legalhist.abbrs_cap_not_in_legalhist AS
 SELECT abbreviation,
    n
   FROM cap.reporter_abbreviations
  WHERE (NOT (abbreviation IN ( SELECT all_abbreviations.abbreviation
           FROM legalhist.all_abbreviations
          WHERE (NOT all_abbreviations.uk))))
  ORDER BY abbreviation;


--
-- Name: abbrs_legalhist_not_in_cap; Type: VIEW; Schema: legalhist; Owner: -
--

CREATE VIEW legalhist.abbrs_legalhist_not_in_cap AS
 SELECT all_abbreviations.abbreviation
   FROM legalhist.all_abbreviations
  WHERE (NOT all_abbreviations.uk)
EXCEPT
 SELECT reporter_abbreviations.abbreviation
   FROM cap.reporter_abbreviations
  ORDER BY 1;


--
-- Name: page_ocrtext; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.page_ocrtext (
    pageid character varying(510) NOT NULL,
    psmid character varying(510) NOT NULL,
    ocrtext text
);


--
-- Name: all_page_id; Type: MATERIALIZED VIEW; Schema: legalhist; Owner: -
--

CREATE MATERIALIZED VIEW legalhist.all_page_id AS
 SELECT psmid,
    pageid
   FROM moml.page_ocrtext
  WITH NO DATA;


--
-- Name: cap_jurisdiction_codes; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.cap_jurisdiction_codes (
    cap_jurisdiction bigint NOT NULL,
    jurisdiction text NOT NULL
);


--
-- Name: TABLE cap_jurisdiction_codes; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON TABLE legalhist.cap_jurisdiction_codes IS 'CAP jurisdictions mapped to the codes legalhist.reporters.jurisdiction uses (us: and the postal code), so the linker can compare a citing opinion''s state with a reporter''s (issue #401).';


--
-- Name: code_reporter; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.code_reporter (
    id bigint NOT NULL,
    name text NOT NULL,
    name_abbreviation text NOT NULL,
    decision_year integer NOT NULL,
    first_page integer NOT NULL,
    last_page integer NOT NULL,
    volume_number integer NOT NULL,
    official_citation text NOT NULL,
    parallel_citation text,
    reporter text,
    court_name text,
    court_cap_id bigint,
    jurisdiction text,
    jurisdiction_slug text,
    author text,
    text text
);


--
-- Name: code_reporter_id_seq; Type: SEQUENCE; Schema: legalhist; Owner: -
--

ALTER TABLE legalhist.code_reporter ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME legalhist.code_reporter_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: ocr_corrections; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.ocr_corrections (
    mistake text,
    correction text
);


--
-- Name: reporters_diffvols; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.reporters_diffvols (
    reporter_title text,
    vol integer,
    cap_vol integer,
    cap_reporter text NOT NULL,
    reporter_standard text NOT NULL
);


--
-- Name: TABLE reporters_diffvols; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON TABLE legalhist.reporters_diffvols IS 'The mapping between volumes from our alternative reporters to the CAP reporter volume numbers';


--
-- Name: stub_case_metadata; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.stub_case_metadata (
    cite text NOT NULL,
    party_names text,
    year_decided integer,
    jurisdiction text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT stub_case_metadata_some_value_check CHECK (((party_names IS NOT NULL) OR (year_decided IS NOT NULL) OR (jurisdiction IS NOT NULL))),
    CONSTRAINT stub_case_metadata_year_decided_check CHECK (((year_decided >= 1000) AND (year_decided <= 2100)))
);


--
-- Name: stub_cases; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.stub_cases (
    cite text NOT NULL,
    reporter_standard text NOT NULL,
    volume integer,
    page integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    vol_year integer,
    CONSTRAINT stub_cases_page_check CHECK ((page > 0)),
    CONSTRAINT stub_cases_volume_or_vol_year_check CHECK ((((volume IS NOT NULL) AND (volume > 0)) OR (vol_year IS NOT NULL)))
);


--
-- Name: TABLE stub_cases; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON TABLE legalhist.stub_cases IS 'The registry of stub cases: cases no source holds, known only by their citation (issue #248). cite-linker and cite-linker-cap write it as they link (issue #533): for a citation with a volume and a page whose reporter is in no source (CAP, the FreeLaw crosswalk, the Code Reporter, the English Reports) the linker inserts the row of its cite string and links to it. A row therefore says only that the string was cited, once or many times, and most are cited once or twice. A stub case proper is a string cited five times or more in the two corpora together: make db-stubs takes the links to the rest back to no_match, so the stubs that count are the ones citation_links.stub_cite points at (moml_citations and opinion_citations both), and citation_links.stub_candidate points at the others. make db-stubs deletes a row neither column points at. A stub with a row in stub_case_metadata is a case someone identified: it is linked to however seldom it is cited, is never deleted, and can stand in for a case missing from a reporter a source does hold (issue #459).';


--
-- Name: COLUMN stub_cases.cite; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.stub_cases.cite IS 'The key: "[{vol_year}] {volume} {reporter_standard} {page}", the cite_cleaned of the citations that link to it. citation_links.stub_cite and stub_candidate refer to it, without a foreign key.';


--
-- Name: COLUMN stub_cases.volume; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.stub_cases.volume IS 'The volume cited; 1 for a single-volume reporter cited without one. NULL only for a citation by year alone.';


--
-- Name: COLUMN stub_cases.created_at; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.stub_cases.created_at IS 'When the stub was first made. A relink leaves an existing row as it is.';


--
-- Name: COLUMN stub_cases.vol_year; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.stub_cases.vol_year IS 'The citation year that keys a reporter cited by year (legalhist.reporters.cited_by_year_from), "[1905] 2 K.B. 1"; not the year decided. NULL for a reporter cited by volume.';


--
-- Name: textbooks_vols; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.textbooks_vols (
    bibliographicid text,
    psmid text,
    webid text,
    school text NOT NULL,
    title text NOT NULL,
    edition text,
    topic text,
    year_begin integer NOT NULL,
    year_end integer NOT NULL,
    course text,
    subtopic text,
    school_state text NOT NULL,
    region text,
    class_year text
);


--
-- Name: textbooks_works; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.textbooks_works (
    workid text NOT NULL,
    work_title text,
    moml_webids text[]
);


--
-- Name: citations_unlinked; Type: TABLE; Schema: moml_citations; Owner: -
--

CREATE TABLE moml_citations.citations_unlinked (
    id uuid NOT NULL,
    moml_treatise text NOT NULL,
    moml_page text NOT NULL,
    raw text NOT NULL,
    volume integer,
    reporter_abbr text NOT NULL,
    page integer NOT NULL,
    created_at timestamp without time zone NOT NULL,
    year integer,
    case_name text,
    case_name_source text,
    CONSTRAINT chk_citations_unlinked_case_name_pair CHECK (((case_name IS NULL) = (case_name_source IS NULL))),
    CONSTRAINT chk_citations_unlinked_case_name_source CHECK (((case_name_source IS NULL) OR (case_name_source = ANY (ARRAY['direct'::text, 'parallel'::text, 'table'::text]))))
);


--
-- Name: COLUMN citations_unlinked.case_name; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.citations_unlinked.case_name IS 'The case name printed before the citation, as the detector read it: "Plaintiff v. Defendant", "In re X", or a bare name; NULL when none was found (issue #387).';


--
-- Name: COLUMN citations_unlinked.case_name_source; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.citations_unlinked.case_name_source IS 'How case_name was found: direct (printed before this citation), parallel (inherited from the preceding parallel cite), table (plaintiff taken from the row above in a table of cases).';


--
-- Name: top_reporters; Type: MATERIALIZED VIEW; Schema: legalhist; Owner: -
--

CREATE MATERIALIZED VIEW legalhist.top_reporters AS
 SELECT reporter_abbr,
    count(*) AS n
   FROM moml_citations.citations_unlinked
  GROUP BY reporter_abbr
  ORDER BY (count(*)) DESC
  WITH NO DATA;


--
-- Name: whitelist; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.whitelist (
    reporter_found text NOT NULL,
    reporter_standard text,
    junk boolean NOT NULL,
    fallback_standard text,
    fallback_any_miss boolean DEFAULT false NOT NULL,
    junk_kind text,
    CONSTRAINT chk_whitelist_fallback CHECK (((fallback_standard IS NULL) OR ((reporter_standard IS NOT NULL) AND (fallback_standard <> reporter_standard)))),
    CONSTRAINT chk_whitelist_fallback_any_miss CHECK (((NOT fallback_any_miss) OR (fallback_standard IS NOT NULL))),
    CONSTRAINT chk_whitelist_junk_kind CHECK (((junk_kind IS NULL) OR (junk AND (junk_kind = ANY (ARRAY['treatise'::text, 'periodical'::text, 'crossref'::text, 'date'::text, 'noise'::text, 'fragment'::text]))))),
    CONSTRAINT chk_whitelist_junk_no_standard CHECK ((NOT (junk AND (reporter_standard IS NOT NULL)))),
    CONSTRAINT chk_whitelist_nonjunk_has_standard CHECK ((junk OR (reporter_standard IS NOT NULL)))
);


--
-- Name: COLUMN whitelist.fallback_any_miss; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.whitelist.fallback_any_miss IS 'Try fallback_standard after any miss of the spelling''s own reading, a page miss included, not only after a volume or anachronism miss (issue #331).';


--
-- Name: COLUMN whitelist.junk_kind; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.whitelist.junk_kind IS 'What a junk spelling is, where that is known: treatise, periodical, crossref, date, noise or fragment. NULL on a spelling that is not junk, and on a junk spelling nobody has classified.';


--
-- Name: whitelist_state_readings; Type: TABLE; Schema: legalhist; Owner: -
--

CREATE TABLE legalhist.whitelist_state_readings (
    reporter_found text NOT NULL,
    jurisdiction text NOT NULL,
    reporter_standard text NOT NULL,
    CONSTRAINT chk_whitelist_state_readings_jurisdiction CHECK ((jurisdiction ~ '^[a-z]+:[a-z]+$'::text))
);


--
-- Name: TABLE whitelist_state_readings; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON TABLE legalhist.whitelist_state_readings IS 'What a reporter spelling means in the opinions of one jurisdiction, where that is another reporter than legalhist.whitelist gives it: "How." is How. Pr. in us:ny and Howard in us:ms (issue #522). The linker tries this reading first for a citation whose citing document is of the jurisdiction, and the whitelist''s when it finds no case.';


--
-- Name: COLUMN whitelist_state_readings.jurisdiction; Type: COMMENT; Schema: legalhist; Owner: -
--

COMMENT ON COLUMN legalhist.whitelist_state_readings.jurisdiction IS 'The citing document''s jurisdiction, a code of legalhist.cap_jurisdiction_codes.jurisdiction (us:ny).';


--
-- Name: duplicate_copies; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.duplicate_copies (
    removed_psmid text NOT NULL,
    removed_bibliographicid text NOT NULL,
    kept_bibliographicid text NOT NULL,
    kept_psmid text NOT NULL,
    kind text NOT NULL,
    removed_linked integer NOT NULL,
    kept_linked integer NOT NULL,
    note text,
    CONSTRAINT duplicate_copies_check CHECK ((removed_psmid <> kept_psmid)),
    CONSTRAINT duplicate_copies_kind_check CHECK ((kind = ANY (ARRAY['twin_edition'::text, 'same_edition'::text, 'miscatalogued'::text])))
);


--
-- Name: TABLE duplicate_copies; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.duplicate_copies IS 'Volumes removed because MOML held a second copy of the same edition (issue #142), with the volume kept in their place; the removed data is in moml_archive.removed_*';


--
-- Name: COLUMN duplicate_copies.kind; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.duplicate_copies.kind IS 'twin_edition: the edition was catalogued twice and the whole removed edition is gone; same_edition: a second scan of one volume within an edition; miscatalogued: a volume catalogued under the wrong edition, a copy of a volume of the edition it belongs to';


--
-- Name: COLUMN duplicate_copies.removed_linked; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.duplicate_copies.removed_linked IS 'Linked citations in the removed copy when it was removed (for a twin edition, counted over the whole edition): 2026-09-25 for the rule''s decisions, 2026-11-17 for the reviewed ones';


--
-- Name: COLUMN duplicate_copies.note; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.duplicate_copies.note IS 'Why a copy was removed by hand rather than by the duplicate rule (issue #334); NULL for the rule''s own decisions';


--
-- Name: editions; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.editions (
    bibliographicid text NOT NULL,
    bibliographicid_type text,
    author text,
    author_role text,
    total_volumes integer,
    book_collation text,
    publication_place text,
    publication_city text,
    language text,
    language_ocr text,
    language_primary text,
    content_type text,
    document_type text,
    category_code text,
    category_code_source text,
    unit text,
    mcode text,
    faid text,
    colid text,
    dvi_collection_id text,
    release_date text,
    work_id integer NOT NULL,
    derivative boolean DEFAULT false NOT NULL,
    copy_of text,
    CONSTRAINT editions_copy_of_check CHECK ((copy_of <> bibliographicid)),
    CONSTRAINT editions_total_volumes_check CHECK ((total_volumes >= 0))
);


--
-- Name: TABLE editions; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.editions IS 'A MOML edition, identified by its bibliographicid; it has one or more volumes in moml.volumes. Only attributes shared by every volume of the edition are kept here.';


--
-- Name: COLUMN editions.author; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.editions.author IS 'The author line as catalogued (legal_treatises_metadata.author_by_line); NULL where it was empty.';


--
-- Name: COLUMN editions.total_volumes; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.editions.total_volumes IS 'Number of volumes the catalogue gives for the edition; 0 for a work not in numbered volumes. MOML may hold fewer.';


--
-- Name: COLUMN editions.work_id; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.editions.work_id IS 'The work this edition belongs to.';


--
-- Name: COLUMN editions.derivative; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.editions.derivative IS 'True when the edition is an abridgment, analysis, question book, supplement, adaptation or translation of its work rather than an edition of it.';


--
-- Name: COLUMN editions.copy_of; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.editions.copy_of IS 'NULL when this row is the official copy of its edition, the one shown and counted; otherwise the bibliographicid of the official copy, of which this row is another scan or another printing (issue #402). The official copy is never itself a copy, and is in the same work.';


--
-- Name: hathitrust_volumes; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.hathitrust_volumes (
    psmid text NOT NULL,
    htid text NOT NULL,
    ht_record text NOT NULL,
    oclc text,
    rights text NOT NULL,
    digitized_by text,
    moml_psmid text,
    relation text,
    note text,
    imported_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT hathitrust_volumes_check CHECK ((psmid <> moml_psmid)),
    CONSTRAINT hathitrust_volumes_check1 CHECK (((moml_psmid IS NULL) = (relation IS NULL))),
    CONSTRAINT hathitrust_volumes_relation_check CHECK ((relation = ANY (ARRAY['same_printing'::text, 'same_edition'::text])))
);


--
-- Name: TABLE hathitrust_volumes; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.hathitrust_volumes IS 'Provenance of the volumes in moml.volumes that were taken from HathiTrust rather than Gale (issue #402), and the MOML volume each one duplicates, if any';


--
-- Name: COLUMN hathitrust_volumes.htid; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.hathitrust_volumes.htid IS 'HathiTrust item id; the item is at https://hdl.handle.net/2027/<htid>, and page sequence n is the volume''s pageid n * 10';


--
-- Name: COLUMN hathitrust_volumes.ht_record; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.hathitrust_volumes.ht_record IS 'HathiTrust catalog record number, https://catalog.hathitrust.org/Record/<ht_record>';


--
-- Name: COLUMN hathitrust_volumes.rights; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.hathitrust_volumes.rights IS 'HathiTrust rights code when the volume was imported (pd: public domain)';


--
-- Name: COLUMN hathitrust_volumes.digitized_by; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.hathitrust_volumes.digitized_by IS 'Who scanned the item (google, ia, cornell-ms), which governs how the scans may be reused';


--
-- Name: COLUMN hathitrust_volumes.moml_psmid; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.hathitrust_volumes.moml_psmid IS 'The Gale volume of the same book, NULL when MOML has none';


--
-- Name: COLUMN hathitrust_volumes.relation; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.hathitrust_volumes.relation IS 'same_printing: the same edition, imprint and year as moml_psmid; same_edition: the same edition in another printing';


--
-- Name: volumes; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.volumes (
    psmid text NOT NULL,
    bibliographicid text NOT NULL,
    current_volume integer NOT NULL,
    display_title text NOT NULL,
    full_title text NOT NULL,
    edition_statement text,
    imprint text,
    year integer,
    pubdate_composed text,
    pubdate_start text,
    total_pages integer,
    source_library text,
    source_library_location text,
    gale_id text,
    asset_id text,
    asset_id_etoc text,
    webid text NOT NULL,
    product_link text NOT NULL,
    fiche_range text,
    ocr_confidence numeric,
    CONSTRAINT volumes_current_volume_check CHECK ((current_volume >= 0)),
    CONSTRAINT volumes_total_pages_check CHECK ((total_pages > 0))
);


--
-- Name: TABLE volumes; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.volumes IS 'A MOML volume, identified by its psmid, belonging to the edition moml.editions.bibliographicid. Attributes that can differ between the volumes of an edition (title, edition statement, imprint, dates) are kept here.';


--
-- Name: COLUMN volumes.current_volume; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.volumes.current_volume IS 'Volume number within the edition; 0 means the volume is not part of a numbered set. Not unique within an edition.';


--
-- Name: COLUMN volumes.edition_statement; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.volumes.edition_statement IS 'Edition statement as catalogued (legal_treatises_metadata.edition), e.g. ''9th ed., rev.''; NULL where it was empty.';


--
-- Name: COLUMN volumes.year; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.volumes.year IS 'Publication year of the volume, used by cite-linker''s anachronism rule.';


--
-- Name: COLUMN volumes.gale_id; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.volumes.gale_id IS 'Gale''s document id (book_info.id); NULL for the side-corpus volumes, which have no Gale record.';


--
-- Name: edition_copies; Type: VIEW; Schema: moml; Owner: -
--

CREATE VIEW moml.edition_copies AS
 SELECT bibliographicid,
    COALESCE(copy_of, bibliographicid) AS edition,
    (copy_of IS NULL) AS official,
        CASE
            WHEN (EXISTS ( SELECT 1
               FROM (moml.volumes v
                 JOIN moml.hathitrust_volumes h ON ((h.psmid = v.psmid)))
              WHERE (v.bibliographicid = e.bibliographicid))) THEN 'HathiTrust'::text
            WHEN (EXISTS ( SELECT 1
               FROM moml.volumes v
              WHERE ((v.bibliographicid = e.bibliographicid) AND (v.gale_id IS NOT NULL)))) THEN 'MOML'::text
            ELSE 'side corpus'::text
        END AS source,
    work_id
   FROM moml.editions e;


--
-- Name: VIEW edition_copies; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON VIEW moml.edition_copies IS 'Every row of moml.editions as a copy of an edition (issue #402): edition is the official copy''s bibliographicid (its own when official), and source is where the scan came from, MOML (Gale), HathiTrust or the side corpus. An edition''s copies are the rows sharing its edition.';


--
-- Name: edition_loc_subjects; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.edition_loc_subjects (
    bibliographicid text NOT NULL,
    "position" integer NOT NULL,
    type text NOT NULL,
    subfield text NOT NULL,
    locsubject text,
    CONSTRAINT edition_loc_subjects_position_check CHECK (("position" > 0))
);


--
-- Name: TABLE edition_loc_subjects; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.edition_loc_subjects IS 'Library of Congress subject headings of an edition, one row per MARC subfield in catalogue order; subfield ''a'' begins a heading. Rows may repeat.';


--
-- Name: edition_subjects; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.edition_subjects (
    bibliographicid text NOT NULL,
    "position" integer NOT NULL,
    subject text NOT NULL,
    source text,
    CONSTRAINT edition_subjects_position_check CHECK (("position" > 0))
);


--
-- Name: TABLE edition_subjects; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.edition_subjects IS 'Gale subject terms of an edition, in catalogue order (sub-topic, topic, jurisdiction).';


--
-- Name: page; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.page (
    pageid character varying(510) NOT NULL,
    psmid character varying(510) NOT NULL,
    type character varying(510),
    firstpage character varying(510),
    assetid character varying(510),
    ocrlanguage character varying(510),
    sourcepage character varying(510),
    ocr character varying(510),
    imagelink_pageindicator character varying(510),
    imagelink_width character varying(510),
    imagelink_height character varying(510),
    imagelink_type character varying(510),
    imagelink_colorimage character varying(510),
    imagelink character varying(510)
);


--
-- Name: page_content; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.page_content (
    pageid character varying(510),
    psmid character varying(510),
    sectionheader_type character varying(510),
    sectionheader character varying(510)
);


--
-- Name: treatises; Type: VIEW; Schema: moml; Owner: -
--

CREATE VIEW moml.treatises AS
 WITH edition AS (
         SELECT v.bibliographicid,
            min(v.year) AS year,
            min(v.display_title) AS title,
                CASE
                    WHEN (max(v.current_volume) = 0) THEN 1
                    ELSE max(v.current_volume)
                END AS vols,
            sum(v.total_pages) AS pages
           FROM moml.volumes v
          GROUP BY v.bibliographicid
        )
 SELECT e.bibliographicid,
    j.subject AS jurisdiction,
    e.year,
    e.title,
    e.vols
   FROM (edition e
     JOIN moml.edition_subjects j ON (((j.bibliographicid = e.bibliographicid) AND (j.subject = ANY (ARRAY['US'::text, 'UK'::text])))))
  WHERE ((NOT (EXISTS ( SELECT 1
           FROM moml.editions c
          WHERE ((c.bibliographicid = e.bibliographicid) AND (c.copy_of IS NOT NULL))))) AND (NOT (EXISTS ( SELECT 1
           FROM moml.edition_subjects s
          WHERE ((s.bibliographicid = e.bibliographicid) AND (s.subject = ANY (ARRAY['Biography'::text, 'Collected Essays'::text, 'Trials'::text])))))) AND (NOT (e.title ~* '\Wremarks of\W'::text)) AND (NOT (e.title ~* '\y(address|oration|eulogy|sermon|memorial|in memoriam|obituary)\y'::text)) AND ((e.title ~* '\ytreatise\y'::text) OR ((COALESCE(e.pages, (50)::bigint) >= 50) AND (NOT (e.title ~* ((((('^(the )?((first|second|third|fourth|fifth|final|annual|special|preliminary|majority|minority|supplementary) )*reports? (of|from|to) (the )?(\w+ ){0,6}(committee|commission|commissioners|board|council|delegates|attorney|secretary|comptroller|superintendent)'::text || '|^(the )?(hearings?|message|debates?|journal of the|proceedings of the (senate|house|convention|legislature))\y'::text) || '|^(the )?(argument|closing argument|opening argument|brief|reply brief)s? (of|for|on behalf of|in|by|against|submitted)\y'::text) || '|^in the (supreme )?court\y'::text) || '|(^|: )(the )?speech(es)? (of|delivered|in the|on)\y'::text) || '|(^|: )(a |an |the )?(second |third |open |plain )?letters? (to|addressed to)\y'::text))) AND (NOT (EXISTS ( SELECT 1
           FROM moml.edition_loc_subjects l
          WHERE ((l.bibliographicid = e.bibliographicid) AND (((l.subfield = ANY (ARRAY['v'::text, 'x'::text])) AND (btrim(l.locsubject) = ANY (ARRAY['Biography'::text, 'Speeches in Congress'::text]))) OR ((l.subfield = 'a'::text) AND ((l.locsubject = ANY (ARRAY['Campaign biography'::text, 'Forensic orations'::text, 'Fourth of July orations'::text, 'Baccalaureate addresses'::text])) OR (l.locsubject ~ '^Campaign speeches'::text)))))))))))
  ORDER BY e.year, e.title;


--
-- Name: VIEW treatises; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON VIEW moml.treatises IS 'Editions that count as legal treatises, one row for each by its official copy (editions.copy_of IS NULL), with their jurisdiction (US or UK); excludes pamphlets under 50 pages, public documents and arguments in a case, biographies, speeches, collected essays, trials and commemorative pieces, unless the title calls the work a treatise. Join moml.volumes on bibliographicid for the volumes.';


--
-- Name: volume_sets; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.volume_sets (
    psmid text NOT NULL,
    sibling_psmid text NOT NULL,
    filmed_volume integer NOT NULL,
    CONSTRAINT volume_sets_check CHECK ((psmid <> sibling_psmid))
);


--
-- Name: TABLE volume_sets; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.volume_sets IS 'For each volume of a multi-volume set, its sibling volumes as Gale records them. Siblings are usually volumes of the same edition, but a few pairs cross two editions (a work and its separately catalogued supplement).';


--
-- Name: works; Type: TABLE; Schema: moml; Owner: -
--

CREATE TABLE moml.works (
    work_id integer NOT NULL,
    author text,
    title text NOT NULL,
    gloss boolean DEFAULT false NOT NULL
);


--
-- Name: TABLE works; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON TABLE moml.works IS 'A treatise across all its editions, including later editors'' revisions, translations, and works derived from it (abridgments, analyses, question books, supplements); every edition belongs to one. See db/queries/work-candidates.sql.';


--
-- Name: COLUMN works.author; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.works.author IS 'First author of the work''s principal edition (its earliest edition that is not derivative); NULL for an anonymous work.';


--
-- Name: COLUMN works.title; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.works.title IS 'Main title of the work''s principal edition, or a title given by hand to a work that joins books with different titles.';


--
-- Name: COLUMN works.gloss; Type: COMMENT; Schema: moml; Owner: -
--

COMMENT ON COLUMN moml.works.gloss IS 'True when the work is a gloss: a book that presents itself as a separate work on another author''s text (founded on it, a commentary on it, an analysis of it or selections from it). A gloss is a work of its own, never an edition or a derivative of the work it glosses.';


--
-- Name: works_work_id_seq; Type: SEQUENCE; Schema: moml; Owner: -
--

ALTER TABLE moml.works ALTER COLUMN work_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME moml.works_work_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: book_citation; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.book_citation (
    psmid character varying(510),
    author_role character varying(510),
    author_composed character varying(510),
    author_first character varying(510),
    author_middle character varying(510),
    author_last character varying(510),
    author_birthdate character varying(510),
    author_deathdate character varying(510),
    fulltitle text,
    displaytitle text,
    varianttitle text,
    edition character varying(510),
    editionstatement character varying(510),
    currentvolume character varying(510),
    volume character varying(510),
    totalvolume character varying(510),
    imprintfull character varying(510),
    imprintpublisher character varying(510),
    book_collation character varying(510),
    publicationplacecity character varying(510),
    publicationplacecomposed character varying(510),
    totalpages character varying(510)
);


--
-- Name: book_info; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.book_info (
    psmid character varying(510) NOT NULL,
    contenttype character varying(510),
    id character varying(510),
    faid character varying(510),
    colid character varying(510),
    ocr character varying(510),
    assetid character varying(510),
    assetidetoc character varying(510),
    dvicollectionid character varying(510),
    bibliographicid character varying(510),
    bibliographicid_type character varying(510),
    unit character varying(510),
    ficherange character varying(510),
    mcode character varying(510),
    pubdate_year character varying(510),
    pubdate_composed character varying(510),
    pubdate_pubdatestart character varying(510),
    releasedate character varying(510),
    sourcelibrary_libraryname character varying(510),
    sourcelibrary_librarylocation character varying(510),
    language character varying(510),
    language_ocr character varying(510),
    language_primary character varying(510),
    documenttype character varying(510),
    notes character varying(510),
    categorycode character varying(510),
    categorycode_source character varying(510),
    productlink text,
    webid text,
    year integer
);


--
-- Name: book_locsubjecthead; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.book_locsubjecthead (
    psmid character varying(510),
    type character varying(510),
    subfield character varying(510),
    locsubject character varying(510)
);


--
-- Name: book_subject; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.book_subject (
    psmid character varying(510),
    subject character varying(510),
    source character varying(510)
);


--
-- Name: book_volumeset; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.book_volumeset (
    psmid character varying(510),
    volumeid character varying(510),
    assetid character varying(510),
    filmedvolume character varying(510)
);


--
-- Name: legal_treatises_metadata; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.legal_treatises_metadata (
    psmid character varying(510) NOT NULL,
    author_by_line text,
    title text,
    edition text,
    current_volume character varying(510),
    imprint character varying(510),
    book_collation character varying(510),
    pages character varying(510)
);


--
-- Name: removed_citation_links; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_citation_links (
    citation_id uuid NOT NULL,
    status text NOT NULL,
    cap_case_id bigint,
    code_reporter_id bigint,
    er_case_id text,
    cite_cleaned text,
    cite_normalized text,
    cite_linked text,
    created_at timestamp with time zone NOT NULL,
    match_tier text,
    stub_cite text
);


--
-- Name: removed_citations_unlinked; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_citations_unlinked (
    id uuid NOT NULL,
    moml_treatise text NOT NULL,
    moml_page text NOT NULL,
    raw text NOT NULL,
    volume integer,
    reporter_abbr text NOT NULL,
    page integer NOT NULL,
    created_at timestamp without time zone NOT NULL,
    year integer,
    case_name text,
    case_name_source text
);


--
-- Name: removed_edition_loc_subjects; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_edition_loc_subjects (
    bibliographicid text NOT NULL,
    "position" integer NOT NULL,
    type text NOT NULL,
    subfield text NOT NULL,
    locsubject text
);


--
-- Name: removed_edition_subjects; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_edition_subjects (
    bibliographicid text NOT NULL,
    "position" integer NOT NULL,
    subject text NOT NULL,
    source text
);


--
-- Name: removed_editions; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_editions (
    bibliographicid text NOT NULL,
    bibliographicid_type text,
    author text,
    author_role text,
    total_volumes integer,
    book_collation text,
    publication_place text,
    publication_city text,
    language text,
    language_ocr text,
    language_primary text,
    content_type text,
    document_type text,
    category_code text,
    category_code_source text,
    unit text,
    mcode text,
    faid text,
    colid text,
    dvi_collection_id text,
    release_date text,
    work_id integer,
    derivative boolean
);


--
-- Name: removed_page; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_page (
    pageid character varying(510) NOT NULL,
    psmid character varying(510) NOT NULL,
    type character varying(510),
    firstpage character varying(510),
    assetid character varying(510),
    ocrlanguage character varying(510),
    sourcepage character varying(510),
    ocr character varying(510),
    imagelink_pageindicator character varying(510),
    imagelink_width character varying(510),
    imagelink_height character varying(510),
    imagelink_type character varying(510),
    imagelink_colorimage character varying(510),
    imagelink character varying(510)
);


--
-- Name: removed_page_content; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_page_content (
    pageid character varying(510),
    psmid character varying(510),
    sectionheader_type character varying(510),
    sectionheader character varying(510)
);


--
-- Name: removed_page_ocrtext; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_page_ocrtext (
    pageid character varying(510) NOT NULL,
    psmid character varying(510) NOT NULL,
    ocrtext text
);


--
-- Name: removed_textbooks_vols; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_textbooks_vols (
    bibliographicid text,
    psmid text,
    webid text,
    school text NOT NULL,
    title text NOT NULL,
    edition text,
    topic text,
    year_begin integer NOT NULL,
    year_end integer NOT NULL,
    course text,
    subtopic text,
    school_state text NOT NULL,
    region text,
    class_year text
);


--
-- Name: removed_volume_sets; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_volume_sets (
    psmid text NOT NULL,
    sibling_psmid text NOT NULL,
    filmed_volume integer NOT NULL
);


--
-- Name: removed_volumes; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.removed_volumes (
    psmid text NOT NULL,
    bibliographicid text NOT NULL,
    current_volume integer NOT NULL,
    display_title text NOT NULL,
    full_title text NOT NULL,
    edition_statement text,
    imprint text,
    year integer,
    pubdate_composed text,
    pubdate_start text,
    total_pages integer,
    source_library text,
    source_library_location text,
    gale_id text,
    asset_id text,
    asset_id_etoc text,
    webid text NOT NULL,
    product_link text NOT NULL,
    fiche_range text,
    ocr_confidence numeric
);


--
-- Name: volume_year_changes; Type: TABLE; Schema: moml_archive; Owner: -
--

CREATE TABLE moml_archive.volume_year_changes (
    psmid text NOT NULL,
    old_year integer NOT NULL,
    new_year integer NOT NULL,
    CONSTRAINT volume_year_changes_check CHECK ((new_year > old_year))
);


--
-- Name: TABLE volume_year_changes; Type: COMMENT; Schema: moml_archive; Owner: -
--

COMMENT ON TABLE moml_archive.volume_year_changes IS 'Volumes of multi-year sets whose year was changed from the set''s first year to their own pubdate_start year (issue #142)';


--
-- Name: citation_links; Type: TABLE; Schema: moml_citations; Owner: -
--

CREATE TABLE moml_citations.citation_links (
    citation_id uuid NOT NULL,
    status text NOT NULL,
    cap_case_id bigint,
    code_reporter_id bigint,
    er_case_id text,
    cite_cleaned text,
    cite_normalized text,
    cite_linked text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    match_tier text,
    stub_cite text,
    name_check text,
    reporter_standard text,
    stub_candidate text,
    CONSTRAINT chk_citation_links_match_tier CHECK (((match_tier IS NULL) OR (match_tier = ANY (ARRAY['us_reporter_absent'::text, 'us_diffvols_missing'::text, 'us_volume_absent'::text, 'us_volume_missing'::text, 'us_page_absent'::text, 'us_page_ambiguous'::text, 'us_anachronistic'::text, 'us_name_mismatch'::text, 'uk_reporter_absent'::text, 'uk_volume_absent'::text, 'uk_volume_missing'::text, 'uk_page_absent'::text, 'uk_page_ambiguous'::text, 'uk_anachronistic'::text, 'uk_name_mismatch'::text, 'cap_direct'::text, 'cap_shared_longest'::text, 'cap_shared_name'::text, 'cap_name_pin'::text, 'cap_name_page'::text, 'cap_name_volume'::text, 'cap_pin_marked'::text, 'cap_name_spelling'::text, 'cap_freelaw'::text, 'cap_alt_spelling'::text, 'cap_freelaw_alt_spelling'::text, 'code_direct'::text, 'er_direct'::text, 'er_shared_name'::text, 'er_name_pin'::text, 'er_name_page'::text, 'er_name_volume'::text, 'er_name_spelling'::text, 'stub_direct'::text])))),
    CONSTRAINT chk_citation_links_name_check CHECK (((name_check IS NULL) OR (name_check = ANY (ARRAY['full'::text, 'single'::text, 'partial'::text, 'mismatch'::text]))))
);


--
-- Name: COLUMN citation_links.name_check; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.citation_links.name_check IS 'How the case name printed before the citation (citations_unlinked.case_name) compared with the recorded name of the case linked or refused: full, single, partial or mismatch; NULL when there was nothing to compare (issue #323)';


--
-- Name: COLUMN citation_links.reporter_standard; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.citation_links.reporter_standard IS 'The reporter the citation was read as (legalhist.reporters.reporter_standard): the one whose cascade made this link or this miss. Not always the reporter legalhist.whitelist lists the spelling for, since a spelling can be read as its fallback, as what it means in the citing state, loosely, or by the printed case name. A statute has its Stat. row; NULL for skipped_junk and skipped_not_whitelisted, which nothing read. Count citations by reporter with this, not through the whitelist (issues #530 and #531). No foreign key: like cite_cleaned it is as of the linker run that wrote the row.';


--
-- Name: COLUMN citation_links.stub_candidate; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.citation_links.stub_candidate IS 'The stub the linker made for this citation, a cite of legalhist.stub_cases, set when the citation''s reporter is in no source (issue #533). The link it comes with is provisional: make db-stubs counts the citations of each candidate in both corpora and sets the rows of one cited fewer than five times to no_match at reporter_absent, with stub_cite NULL, and sets them back to linked_stub when the count reaches five. So stub_cite says what the citation is linked to and stub_candidate what it would be linked to. NULL for every other row, a link to an identified stub included.';


--
-- Name: edition_case_citations; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.edition_case_citations AS
 SELECT v.bibliographicid,
        CASE
            WHEN (cl.cap_case_id IS NOT NULL) THEN 'cap'::text
            WHEN (cl.er_case_id IS NOT NULL) THEN 'er'::text
            WHEN (cl.code_reporter_id IS NOT NULL) THEN 'code'::text
            ELSE 'stub'::text
        END AS source,
    cl.cap_case_id,
    cl.er_case_id,
    cl.code_reporter_id,
    cl.stub_cite,
    count(*) AS cite_count
   FROM ((moml_citations.citation_links cl
     JOIN moml_citations.citations_unlinked cu ON ((cu.id = cl.citation_id)))
     JOIN moml.volumes v ON ((v.psmid = cu.moml_treatise)))
  WHERE (cl.status ~~ 'linked%'::text)
  GROUP BY v.bibliographicid, cl.cap_case_id, cl.er_case_id, cl.code_reporter_id, cl.stub_cite
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW edition_case_citations; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.edition_case_citations IS 'One row for each MOML edition and each case it cites, from the linked citations in citation_links (issue #213). Exactly one of cap_case_id, er_case_id, code_reporter_id and stub_cite is set. Refreshed by make db-maintenance.';


--
-- Name: COLUMN edition_case_citations.source; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.edition_case_citations.source IS 'Which column holds the case: cap, er, code or stub.';


--
-- Name: COLUMN edition_case_citations.cite_count; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.edition_case_citations.cite_count IS 'Number of linked citations from the edition to the case.';


--
-- Name: treatise_citation_counts; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.treatise_citation_counts AS
 SELECT cu.moml_treatise,
    count(*) AS n,
    count(*) FILTER (WHERE (cl.status ~~ 'linked_%'::text)) AS linked,
    count(*) FILTER (WHERE ((cl.status IS NULL) OR (cl.status !~~ 'linked_%'::text))) AS not_linked
   FROM (moml_citations.citations_unlinked cu
     LEFT JOIN moml_citations.citation_links cl ON ((cl.citation_id = cu.id)))
  GROUP BY cu.moml_treatise
  WITH NO DATA;


--
-- Name: edition_citation_counts; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.edition_citation_counts AS
 WITH vols AS (
         SELECT v.bibliographicid,
            count(*) AS volumes,
            sum(v.total_pages) AS pages,
            (COALESCE(sum(tcc.n), (0)::numeric))::bigint AS cites,
            (COALESCE(sum(tcc.linked), (0)::numeric))::bigint AS linked
           FROM (moml.volumes v
             LEFT JOIN moml_citations.treatise_citation_counts tcc ON ((tcc.moml_treatise = v.psmid)))
          GROUP BY v.bibliographicid
        ), cases AS (
         SELECT edition_case_citations.bibliographicid,
            count(*) AS cases
           FROM moml_citations.edition_case_citations
          GROUP BY edition_case_citations.bibliographicid
        )
 SELECT t.bibliographicid,
    e.work_id,
    t.jurisdiction,
    t.year,
    t.title,
    e.author,
    t.vols,
    vols.volumes,
    vols.pages,
    e.derivative,
    vols.cites,
    vols.linked,
    COALESCE(cases.cases, (0)::bigint) AS cases
   FROM (((moml.treatises t
     JOIN moml.editions e ON ((e.bibliographicid = t.bibliographicid)))
     JOIN vols ON ((vols.bibliographicid = t.bibliographicid)))
     LEFT JOIN cases ON ((cases.bibliographicid = t.bibliographicid)))
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW edition_citation_counts; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.edition_citation_counts IS 'One row per treatise edition (moml.treatises, materialized) with its work, jurisdiction, year, title, volumes, pages, detected and linked citations, and the distinct cases it cites (issue #305). Refreshed by make db-maintenance.';


--
-- Name: case_edition_counts; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.case_edition_counts AS
 WITH agg AS (
         SELECT c.source,
            c.cap_case_id,
            c.er_case_id,
            c.code_reporter_id,
            c.stub_cite,
            count(*) AS editions,
            count(DISTINCT ecc.work_id) AS works,
            (sum(c.cite_count))::bigint AS cites,
            count(*) FILTER (WHERE (ecc.jurisdiction = 'US'::text)) AS us_editions,
            min(ecc.year) AS first_cited,
            max(ecc.year) AS last_cited
           FROM (moml_citations.edition_case_citations c
             JOIN moml_citations.edition_citation_counts ecc ON ((ecc.bibliographicid = c.bibliographicid)))
          GROUP BY c.source, c.cap_case_id, c.er_case_id, c.code_reporter_id, c.stub_cite
        )
 SELECT a.source,
    ((a.source || ':'::text) || COALESCE((a.cap_case_id)::text, a.er_case_id, (a.code_reporter_id)::text, a.stub_cite)) AS case_key,
    a.cap_case_id,
    a.er_case_id,
    a.code_reporter_id,
    a.stub_cite,
    COALESCE(cc.name_abbreviation, er.murrell_title, er.er_name, code.name, sm.party_names) AS name,
    COALESCE(cc.decision_year, er.murrell_year, er.er_year, code.decision_year, sm.year_decided) AS year,
    COALESCE(capcite.cite, er.er_cite, code.official_citation, a.stub_cite) AS cite,
    a.editions,
    a.works,
    a.cites,
    a.us_editions,
    a.first_cited,
    a.last_cited
   FROM (((((agg a
     LEFT JOIN cap.cases cc ON ((cc.id = a.cap_case_id)))
     LEFT JOIN LATERAL ( SELECT ci.cite
           FROM cap.citations ci
          WHERE (ci."case" = a.cap_case_id)
          ORDER BY (ci.type = 'official'::text) DESC, ci.cite
         LIMIT 1) capcite ON (true))
     LEFT JOIN english_reports.cases er ON ((er.id = a.er_case_id)))
     LEFT JOIN legalhist.code_reporter code ON ((code.id = a.code_reporter_id)))
     LEFT JOIN legalhist.stub_case_metadata sm ON ((sm.cite = a.stub_cite)))
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW case_edition_counts; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.case_edition_counts IS 'One row per case cited by treatise editions, with the case''s name, year and citation copied from its source, and the treatise editions, works and citations behind it (issue #305). case_key is source:id. Refreshed by make db-maintenance.';


--
-- Name: COLUMN case_edition_counts.works; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.case_edition_counts.works IS 'Distinct works the citing editions belong to.';


--
-- Name: case_name_summary; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.case_name_summary AS
 SELECT COALESCE(cl.status, 'unprocessed'::text) AS status,
    cl.match_tier,
    cu.case_name_source,
    count(*) AS n
   FROM (moml_citations.citations_unlinked cu
     LEFT JOIN moml_citations.citation_links cl ON ((cl.citation_id = cu.id)))
  GROUP BY COALESCE(cl.status, 'unprocessed'::text), cl.match_tier, cu.case_name_source
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW case_name_summary; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.case_name_summary IS 'Citations per link status, match tier and case_name_source over the MOML corpus; a NULL source is a citation with no detected case name (issues #387, #392). Refreshed by make db-maintenance.';


--
-- Name: citation_links_detail; Type: VIEW; Schema: moml_citations; Owner: -
--

CREATE VIEW moml_citations.citation_links_detail AS
 SELECT cl.citation_id,
    cl.status,
    cu.raw AS cite_raw,
    cl.cite_cleaned,
    cl.cite_normalized,
    cl.cite_linked,
    COALESCE(cc.name, cr.name, er.er_name) AS case_name,
    cl.cap_case_id,
    cl.code_reporter_id,
    cl.er_case_id
   FROM ((((moml_citations.citation_links cl
     JOIN moml_citations.citations_unlinked cu ON ((cu.id = cl.citation_id)))
     LEFT JOIN cap.cases cc ON ((cc.id = cl.cap_case_id)))
     LEFT JOIN legalhist.code_reporter cr ON ((cr.id = cl.code_reporter_id)))
     LEFT JOIN english_reports.cases er ON ((er.id = cl.er_case_id)));


--
-- Name: citation_links_status; Type: VIEW; Schema: moml_citations; Owner: -
--

CREATE VIEW moml_citations.citation_links_status AS
 SELECT citation_links.status,
    count(*) AS n
   FROM moml_citations.citation_links
  GROUP BY citation_links.status
UNION ALL
 SELECT 'unprocessed'::text AS status,
    (( SELECT count(*) AS count
           FROM moml_citations.citations_unlinked) - ( SELECT count(*) AS count
           FROM moml_citations.citation_links)) AS n
  ORDER BY 2 DESC;


--
-- Name: citations_unmatched_top; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.citations_unmatched_top AS
 SELECT cu.volume,
    COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
    cu.page,
    count(*) AS n
   FROM ((moml_citations.citations_unlinked cu
     LEFT JOIN moml_citations.citation_links cl ON ((cl.citation_id = cu.id)))
     LEFT JOIN legalhist.whitelist wl ON (((cl.citation_id IS NULL) AND (wl.reporter_found = cu.reporter_abbr) AND (wl.junk = false))))
  WHERE (((cl.citation_id IS NULL) OR (cl.status = 'no_match'::text)) AND (COALESCE(cl.reporter_standard, wl.reporter_standard) IS NOT NULL))
  GROUP BY cu.volume, COALESCE(cl.reporter_standard, wl.reporter_standard), cu.page
 HAVING (count(*) >= 5)
  ORDER BY (count(*)) DESC
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW citations_unmatched_top; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.citations_unmatched_top IS 'The volume, reporter and page of citations that did not match or are not yet linked, five times or more, by the reporter each was read as (citation_links.reporter_standard, issue #531). Refreshed by make db-maintenance.';


--
-- Name: edition_reporter_citations; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.edition_reporter_citations AS
 SELECT v.bibliographicid,
    COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
    count(*) AS cites,
    count(*) FILTER (WHERE (cl.status ~~ 'linked%'::text)) AS linked
   FROM (((moml_citations.citations_unlinked cu
     JOIN moml.volumes v ON ((v.psmid = cu.moml_treatise)))
     LEFT JOIN moml_citations.citation_links cl ON ((cl.citation_id = cu.id)))
     LEFT JOIN legalhist.whitelist wl ON (((cl.citation_id IS NULL) AND (wl.reporter_found = cu.reporter_abbr) AND (wl.junk = false))))
  WHERE (COALESCE(cl.reporter_standard, wl.reporter_standard) IS NOT NULL)
  GROUP BY v.bibliographicid, COALESCE(cl.reporter_standard, wl.reporter_standard)
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW edition_reporter_citations; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.edition_reporter_citations IS 'Citations from each MOML edition to each reporter, by the reporter each citation was read as (citation_links.reporter_standard), with how many linked (issues #305 and #531). Refreshed by make db-maintenance.';


--
-- Name: linking_dashboard_reporters; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.linking_dashboard_reporters AS
 SELECT r.reporter_standard,
    count(*) FILTER (WHERE (cl.status ~~ 'linked%'::text)) AS linked,
    count(*) FILTER (WHERE (cl.status = 'no_match'::text)) AS no_match,
    count(*) FILTER (WHERE (cl.status IS NULL)) AS unprocessed,
    COALESCE(bool_or((r.jurisdiction ~~ 'uk:%'::text)), false) AS uk
   FROM (((moml_citations.citations_unlinked cu
     LEFT JOIN moml_citations.citation_links cl ON ((cl.citation_id = cu.id)))
     LEFT JOIN legalhist.whitelist wl ON (((cl.citation_id IS NULL) AND (wl.reporter_found = cu.reporter_abbr) AND (wl.junk = false))))
     JOIN legalhist.reporters r ON ((r.reporter_standard = COALESCE(cl.reporter_standard, wl.reporter_standard))))
  WHERE (COALESCE(r.type, ''::text) <> 'statute'::text)
  GROUP BY r.reporter_standard
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW linking_dashboard_reporters; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.linking_dashboard_reporters IS 'Linked, no_match and unprocessed citations per reporter, statutes left out, by the reporter each citation was read as (citation_links.reporter_standard, issue #531). Refreshed by make db-maintenance.';


--
-- Name: linking_dashboard_summary; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.linking_dashboard_summary AS
 SELECT 'total_raw_cites'::text AS metric,
    count(*) AS n
   FROM moml_citations.citations_unlinked
UNION ALL
 SELECT citation_links.status AS metric,
    count(*) AS n
   FROM moml_citations.citation_links
  GROUP BY citation_links.status
UNION ALL
 SELECT 'unprocessed'::text AS metric,
    (( SELECT count(*) AS count
           FROM moml_citations.citations_unlinked) - ( SELECT count(*) AS count
           FROM moml_citations.citation_links)) AS n
  WITH NO DATA;


--
-- Name: linking_dashboard_tiers; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.linking_dashboard_tiers AS
 SELECT COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
    cl.status,
    cl.match_tier,
    count(*) AS n
   FROM ((moml_citations.citations_unlinked cu
     LEFT JOIN moml_citations.citation_links cl ON ((cl.citation_id = cu.id)))
     LEFT JOIN legalhist.whitelist wl ON (((cl.citation_id IS NULL) AND (wl.reporter_found = cu.reporter_abbr) AND (wl.junk = false))))
  GROUP BY COALESCE(cl.reporter_standard, wl.reporter_standard), cl.status, cl.match_tier
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW linking_dashboard_tiers; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.linking_dashboard_tiers IS 'Every detected citation by the reporter it was read as (citation_links.reporter_standard), status and match tier. The reporter is NULL for citations nothing read (skipped_junk, skipped_not_whitelisted); a citation not yet linked is counted under the reporter its spelling is listed for (issue #531). Refreshed by make db-maintenance.';


--
-- Name: linking_tier_summary; Type: VIEW; Schema: moml_citations; Owner: -
--

CREATE VIEW moml_citations.linking_tier_summary AS
 SELECT COALESCE(status, 'unprocessed'::text) AS status,
    match_tier,
    sum(n) AS n,
    round(((100.0 * sum(n)) / sum(sum(n)) OVER (PARTITION BY linking_dashboard_tiers.status)), 2) AS pct_of_status
   FROM moml_citations.linking_dashboard_tiers
  WHERE ((status IS NULL) OR (status <> ALL (ARRAY['skipped_junk'::text, 'skipped_not_whitelisted'::text])))
  GROUP BY status, match_tier
  ORDER BY (sum(n)) DESC;


--
-- Name: VIEW linking_tier_summary; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON VIEW moml_citations.linking_tier_summary IS 'Citations per status and match tier over the treatises, with each tier''s share of its status. Leaves out skipped_junk and skipped_not_whitelisted, which reach no tier (issue #531).';


--
-- Name: llm_links; Type: TABLE; Schema: moml_citations; Owner: -
--

CREATE TABLE moml_citations.llm_links (
    psmid text NOT NULL,
    pageid text NOT NULL,
    seq integer NOT NULL,
    raw text NOT NULL,
    case_name text,
    volume integer,
    reporter_abbr text,
    page integer,
    year integer,
    status text NOT NULL,
    cap_case_id bigint,
    er_case_id text,
    code_reporter_id bigint,
    stub_cite text,
    pincite boolean DEFAULT false NOT NULL,
    confidence text NOT NULL,
    note text,
    CONSTRAINT chk_llm_links_confidence CHECK ((confidence = ANY (ARRAY['high'::text, 'medium'::text, 'low'::text]))),
    CONSTRAINT chk_llm_links_status CHECK ((status = ANY (ARRAY['linked_cap'::text, 'linked_english_reports'::text, 'linked_code_reporter'::text, 'linked_stub'::text, 'no_match'::text]))),
    CONSTRAINT chk_llm_links_target CHECK ((((((((cap_case_id IS NOT NULL))::integer + ((er_case_id IS NOT NULL))::integer) + ((code_reporter_id IS NOT NULL))::integer) + ((stub_cite IS NOT NULL))::integer) =
CASE
    WHEN (status = 'no_match'::text) THEN 0
    ELSE 1
END) AND ((status <> 'linked_cap'::text) OR (cap_case_id IS NOT NULL)) AND ((status <> 'linked_english_reports'::text) OR (er_case_id IS NOT NULL)) AND ((status <> 'linked_code_reporter'::text) OR (code_reporter_id IS NOT NULL)) AND ((status <> 'linked_stub'::text) OR (stub_cite IS NOT NULL)))),
    CONSTRAINT llm_links_seq_check CHECK ((seq > 0))
);


--
-- Name: TABLE llm_links; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON TABLE moml_citations.llm_links IS 'Citations of cases Claude found and linked by reading a MOML page (issue #439), independent of citations_unlinked and citation_links.';


--
-- Name: COLUMN llm_links.raw; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.llm_links.raw IS 'The citation as printed on the page (OCR errors and all).';


--
-- Name: COLUMN llm_links.case_name; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.llm_links.case_name IS 'The case name as printed, or as the reader inferred it from context; NULL when none is given.';


--
-- Name: COLUMN llm_links.pincite; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.llm_links.pincite IS 'True when the cited page is inside the case rather than its first page.';


--
-- Name: COLUMN llm_links.note; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON COLUMN moml_citations.llm_links.note IS 'The reader''s reasoning when it is not obvious: an OCR correction, a disambiguation, why no case was found.';


--
-- Name: llm_pages; Type: TABLE; Schema: moml_citations; Owner: -
--

CREATE TABLE moml_citations.llm_pages (
    psmid text NOT NULL,
    pageid text NOT NULL,
    model text NOT NULL,
    read_at timestamp with time zone NOT NULL,
    citation_count integer NOT NULL,
    note text,
    loaded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT llm_pages_citation_count_check CHECK ((citation_count >= 0))
);


--
-- Name: TABLE llm_pages; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON TABLE moml_citations.llm_pages IS 'MOML pages Claude has read for citations (issue #439), one row per page, including pages with none. Loaded from llm-reader/results by llm-reader load.';


--
-- Name: reporter_case_citations; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.reporter_case_citations AS
 WITH links AS (
         SELECT cl.reporter_standard,
            v.bibliographicid,
                CASE
                    WHEN (cl.cap_case_id IS NOT NULL) THEN 'cap'::text
                    WHEN (cl.er_case_id IS NOT NULL) THEN 'er'::text
                    WHEN (cl.code_reporter_id IS NOT NULL) THEN 'code'::text
                    ELSE 'stub'::text
                END AS source,
            cl.cap_case_id,
            cl.er_case_id,
            cl.code_reporter_id,
            cl.stub_cite,
            count(*) AS cites
           FROM ((moml_citations.citation_links cl
             JOIN moml_citations.citations_unlinked cu ON ((cu.id = cl.citation_id)))
             JOIN moml.volumes v ON ((v.psmid = cu.moml_treatise)))
          WHERE ((cl.status ~~ 'linked%'::text) AND (cl.reporter_standard IS NOT NULL))
          GROUP BY cl.reporter_standard, v.bibliographicid,
                CASE
                    WHEN (cl.cap_case_id IS NOT NULL) THEN 'cap'::text
                    WHEN (cl.er_case_id IS NOT NULL) THEN 'er'::text
                    WHEN (cl.code_reporter_id IS NOT NULL) THEN 'code'::text
                    ELSE 'stub'::text
                END, cl.cap_case_id, cl.er_case_id, cl.code_reporter_id, cl.stub_cite
        )
 SELECT l.reporter_standard,
    l.source,
    ((l.source || ':'::text) || COALESCE((l.cap_case_id)::text, l.er_case_id, (l.code_reporter_id)::text, l.stub_cite)) AS case_key,
    l.cap_case_id,
    l.er_case_id,
    l.code_reporter_id,
    l.stub_cite,
    count(*) AS editions,
    (sum(l.cites))::bigint AS cites
   FROM (links l
     JOIN moml.treatises t ON ((t.bibliographicid = l.bibliographicid)))
  GROUP BY l.reporter_standard, l.source, l.cap_case_id, l.er_case_id, l.code_reporter_id, l.stub_cite
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW reporter_case_citations; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.reporter_case_citations IS 'For each reporter and each case reached through a citation read as that reporter (citation_links.reporter_standard), the treatise editions and citations behind the link (issues #305 and #531). Refreshed by make db-maintenance.';


--
-- Name: work_citation_counts; Type: MATERIALIZED VIEW; Schema: moml_citations; Owner: -
--

CREATE MATERIALIZED VIEW moml_citations.work_citation_counts AS
 WITH cases AS (
         SELECT ecc_1.work_id,
            count(DISTINCT ((c.source || ':'::text) || COALESCE((c.cap_case_id)::text, c.er_case_id, (c.code_reporter_id)::text, c.stub_cite))) AS cases
           FROM (moml_citations.edition_case_citations c
             JOIN moml_citations.edition_citation_counts ecc_1 ON ((ecc_1.bibliographicid = c.bibliographicid)))
          GROUP BY ecc_1.work_id
        ), all_editions AS (
         SELECT editions.work_id,
            count(*) AS n
           FROM moml.editions
          WHERE (editions.copy_of IS NULL)
          GROUP BY editions.work_id
        )
 SELECT ecc.work_id,
    count(*) AS editions,
    ae.n AS all_editions,
    count(*) FILTER (WHERE ecc.derivative) AS derivative_editions,
    min(ecc.year) AS first_year,
    max(ecc.year) AS last_year,
    bool_or((ecc.jurisdiction = 'US'::text)) AS us,
    bool_or((ecc.jurisdiction = 'UK'::text)) AS uk,
    (sum(ecc.cites))::bigint AS cites,
    (sum(ecc.linked))::bigint AS linked,
    COALESCE(max(cases.cases), (0)::bigint) AS cases
   FROM ((moml_citations.edition_citation_counts ecc
     JOIN all_editions ae ON ((ae.work_id = ecc.work_id)))
     LEFT JOIN cases ON ((cases.work_id = ecc.work_id)))
  GROUP BY ecc.work_id, ae.n
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW work_citation_counts; Type: COMMENT; Schema: moml_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW moml_citations.work_citation_counts IS 'One row per work with at least one treatise edition: its treatise editions, all its editions (each counted once, by its official copy), the span of years, jurisdictions, citation totals and distinct cases cited (issue #305). Refreshed by make db-maintenance.';


--
-- Name: cap_graph_scope; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.cap_graph_scope AS
 SELECT id,
    decision_year,
    jurisdiction,
    court
   FROM cap.cases c
  WHERE ((decision_year <= 1920) AND (EXISTS ( SELECT 1
           FROM cap_citations.metadata m
          WHERE (m.id = c.id))) AND (EXISTS ( SELECT 1
           FROM cap.opinions o
          WHERE (o."case" = c.id))))
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW cap_graph_scope; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.cap_graph_scope IS 'The citing CAP cases the comparison with CAP''s citation graph covers: decided by 1920, with an opinion, and in cap_citations.metadata (issue #349). Refreshed by make db-maintenance.';


--
-- Name: citation_links; Type: TABLE; Schema: opinion_citations; Owner: -
--

CREATE TABLE opinion_citations.citation_links (
    citation_id uuid NOT NULL,
    status text NOT NULL,
    match_tier text,
    cap_case_id bigint,
    code_reporter_id bigint,
    er_case_id text,
    stub_cite text,
    cite_cleaned text,
    cite_normalized text,
    cite_linked text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    name_check text,
    reporter_standard text,
    stub_candidate text,
    CONSTRAINT chk_citation_links_match_tier CHECK (((match_tier IS NULL) OR (match_tier = ANY (ARRAY['us_reporter_absent'::text, 'us_diffvols_missing'::text, 'us_volume_absent'::text, 'us_volume_missing'::text, 'us_page_absent'::text, 'us_page_ambiguous'::text, 'us_anachronistic'::text, 'us_name_mismatch'::text, 'uk_reporter_absent'::text, 'uk_volume_absent'::text, 'uk_volume_missing'::text, 'uk_page_absent'::text, 'uk_page_ambiguous'::text, 'uk_anachronistic'::text, 'uk_name_mismatch'::text, 'cap_direct'::text, 'cap_shared_longest'::text, 'cap_shared_name'::text, 'cap_name_pin'::text, 'cap_name_page'::text, 'cap_name_volume'::text, 'cap_pin_marked'::text, 'cap_name_spelling'::text, 'cap_freelaw'::text, 'cap_alt_spelling'::text, 'cap_freelaw_alt_spelling'::text, 'code_direct'::text, 'er_direct'::text, 'er_shared_name'::text, 'er_name_pin'::text, 'er_name_page'::text, 'er_name_volume'::text, 'er_name_spelling'::text, 'stub_direct'::text])))),
    CONSTRAINT chk_citation_links_name_check CHECK (((name_check IS NULL) OR (name_check = ANY (ARRAY['full'::text, 'single'::text, 'partial'::text, 'mismatch'::text]))))
);


--
-- Name: TABLE citation_links; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON TABLE opinion_citations.citation_links IS 'What each citation in citations_unlinked linked to, written by cite-linker-cap: the twin of moml_citations.citation_links, with the same columns, statuses and tiers. A self-citation, cap_case_id = citations_unlinked.cap_case (an opinion citing its own case, as by a parallel cite), is kept and not refused: the anachronism gate admits the same year. A link to a stub (linked_stub) points at legalhist.stub_cases, which this corpus''s linker and the treatises'' both write (issue #533), and stands only while the stub is cited five times or more in the two corpora together (stub_candidate).';


--
-- Name: COLUMN citation_links.name_check; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.citation_links.name_check IS 'How the case name printed before the citation (citations_unlinked.case_name) compared with the recorded name of the case linked or refused: full, single, partial or mismatch; NULL when there was nothing to compare (issue #323)';


--
-- Name: COLUMN citation_links.reporter_standard; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.citation_links.reporter_standard IS 'The reporter the citation was read as (legalhist.reporters.reporter_standard): the one whose cascade made this link or this miss. Not always the reporter legalhist.whitelist lists the spelling for, since a spelling can be read as its fallback, as what it means in the citing state, loosely, or by the printed case name. A statute has its Stat. row; NULL for skipped_junk and skipped_not_whitelisted, which nothing read. Count citations by reporter with this, not through the whitelist (issues #530 and #531). No foreign key: like cite_cleaned it is as of the linker run that wrote the row.';


--
-- Name: COLUMN citation_links.stub_candidate; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.citation_links.stub_candidate IS 'The stub the linker made for this citation, a cite of legalhist.stub_cases, set when the citation''s reporter is in no source (issue #533). The link it comes with is provisional: make db-stubs counts the citations of each candidate in both corpora and sets the rows of one cited fewer than five times to no_match at reporter_absent, with stub_cite NULL, and sets them back to linked_stub when the count reaches five. So stub_cite says what the citation is linked to and stub_candidate what it would be linked to. NULL for every other row, a link to an identified stub included.';


--
-- Name: citations_unlinked; Type: TABLE; Schema: opinion_citations; Owner: -
--

CREATE TABLE opinion_citations.citations_unlinked (
    id uuid NOT NULL,
    cap_case bigint NOT NULL,
    cap_opinion bigint NOT NULL,
    raw text NOT NULL,
    volume integer,
    reporter_abbr text NOT NULL,
    page integer NOT NULL,
    year integer,
    created_at timestamp without time zone NOT NULL,
    case_name text,
    case_name_source text,
    CONSTRAINT chk_citations_unlinked_case_name_pair CHECK (((case_name IS NULL) = (case_name_source IS NULL))),
    CONSTRAINT chk_citations_unlinked_case_name_source CHECK (((case_name_source IS NULL) OR (case_name_source = ANY (ARRAY['direct'::text, 'parallel'::text, 'table'::text]))))
);


--
-- Name: TABLE citations_unlinked; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON TABLE opinion_citations.citations_unlinked IS 'Our detections from the text of cap.opinions, written by cite-detector-cap for the cases decided by the run''s --max-year: one row per opinion and distinct cite (volume, reporter spelling, page, year). The twin of moml_citations.citations_unlinked. Not CAP''s own citation graph, which is cap_citations.citations. The foreign keys onto cap.cases and cap.opinions mean a TRUNCATE of cap.opinions needs CASCADE and empties the detections.';


--
-- Name: COLUMN citations_unlinked.case_name; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.citations_unlinked.case_name IS 'The case name printed before the citation, as the detector read it: "Plaintiff v. Defendant", "In re X", or a bare name; NULL when none was found (issue #387).';


--
-- Name: COLUMN citations_unlinked.case_name_source; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.citations_unlinked.case_name_source IS 'How case_name was found: direct (printed before this citation), parallel (inherited from the preceding parallel cite), table (plaintiff taken from the row above in a table of cases).';


--
-- Name: case_case_citations; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.case_case_citations AS
 SELECT cu.cap_case AS citing_case_id,
        CASE
            WHEN (cl.cap_case_id IS NOT NULL) THEN 'cap'::text
            WHEN (cl.er_case_id IS NOT NULL) THEN 'er'::text
            WHEN (cl.code_reporter_id IS NOT NULL) THEN 'code'::text
            ELSE 'stub'::text
        END AS source,
    cl.cap_case_id,
    cl.er_case_id,
    cl.code_reporter_id,
    cl.stub_cite,
    count(*) AS cite_count,
    count(DISTINCT cu.cap_opinion) AS opinion_count,
    COALESCE((cl.cap_case_id = cu.cap_case), false) AS self_cite
   FROM (opinion_citations.citation_links cl
     JOIN opinion_citations.citations_unlinked cu ON ((cu.id = cl.citation_id)))
  WHERE (cl.status ~~ 'linked%'::text)
  GROUP BY cu.cap_case, cl.cap_case_id, cl.er_case_id, cl.code_reporter_id, cl.stub_cite
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW case_case_citations; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.case_case_citations IS 'One row for each CAP case and each case its opinions cite, from the linked citations in opinion_citations.citation_links (issue #74); the twin of moml_citations.edition_case_citations. Exactly one of cap_case_id, er_case_id, code_reporter_id and stub_cite is set. Refreshed by make db-maintenance.';


--
-- Name: COLUMN case_case_citations.citing_case_id; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.case_case_citations.citing_case_id IS 'The citing case, cap.cases.id.';


--
-- Name: COLUMN case_case_citations.source; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.case_case_citations.source IS 'Which column holds the cited case: cap, er, code or stub.';


--
-- Name: COLUMN case_case_citations.cite_count; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.case_case_citations.cite_count IS 'Number of linked citations from the citing case''s opinions to the case.';


--
-- Name: COLUMN case_case_citations.opinion_count; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.case_case_citations.opinion_count IS 'Number of the citing case''s opinions that cite the case.';


--
-- Name: COLUMN case_case_citations.self_cite; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.case_case_citations.self_cite IS 'True when the cited CAP case is the citing case: an opinion citing its own case. Kept by the linker, left out of the comparison with CAP''s graph.';


--
-- Name: cap_graph_edges; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.cap_graph_edges AS
 WITH ours AS (
         SELECT ccc.citing_case_id AS citing,
            ccc.cap_case_id AS cited,
            ccc.cite_count
           FROM (opinion_citations.case_case_citations ccc
             JOIN opinion_citations.cap_graph_scope s_1 ON ((s_1.id = ccc.citing_case_id)))
          WHERE ((ccc.source = 'cap'::text) AND (NOT ccc.self_cite))
        ), theirs AS (
         SELECT DISTINCT (cc.cites_from)::bigint AS citing,
            (cc.cites_to)::bigint AS cited
           FROM (cap_citations.citations cc
             JOIN opinion_citations.cap_graph_scope s_1 ON ((s_1.id = cc.cites_from)))
          WHERE (cc.cites_from <> cc.cites_to)
        )
 SELECT COALESCE(o.citing, t.citing) AS citing_case_id,
    COALESCE(o.cited, t.cited) AS cited_case_id,
    (o.citing IS NOT NULL) AS in_ours,
    (t.citing IS NOT NULL) AS in_theirs,
    o.cite_count,
    s.decision_year AS citing_year,
    s.jurisdiction AS citing_jurisdiction,
    k.decision_year AS cited_year,
    k.jurisdiction AS cited_jurisdiction,
    k.reporter AS cited_reporter
   FROM (((ours o
     FULL JOIN theirs t ON (((t.citing = o.citing) AND (t.cited = o.cited))))
     JOIN opinion_citations.cap_graph_scope s ON ((s.id = COALESCE(o.citing, t.citing))))
     JOIN cap.cases k ON ((k.id = COALESCE(o.cited, t.cited))))
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW cap_graph_edges; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.cap_graph_edges IS 'One row per edge from a citing case in cap_graph_scope to a CAP case, in our links (case_case_citations, self-cites left out), in CAP''s graph (cap_citations.citations), or both (issue #349). cite_count is NULL on an edge we lack. Refreshed by make db-maintenance.';


--
-- Name: COLUMN cap_graph_edges.in_ours; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.cap_graph_edges.in_ours IS 'True when our links have the edge.';


--
-- Name: COLUMN cap_graph_edges.in_theirs; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.cap_graph_edges.in_theirs IS 'True when CAP''s graph has the edge.';


--
-- Name: COLUMN cap_graph_edges.cited_reporter; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON COLUMN opinion_citations.cap_graph_edges.cited_reporter IS 'The cited case''s reporter, cap.reporters.id.';


--
-- Name: cap_graph_agreement; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.cap_graph_agreement AS
 SELECT citing_year,
    citing_jurisdiction,
    cited_jurisdiction,
    cited_reporter,
    count(*) FILTER (WHERE (in_ours AND in_theirs)) AS in_both,
    count(*) FILTER (WHERE (in_ours AND (NOT in_theirs))) AS ours_only,
    count(*) FILTER (WHERE (in_theirs AND (NOT in_ours))) AS theirs_only
   FROM opinion_citations.cap_graph_edges
  GROUP BY citing_year, citing_jurisdiction, cited_jurisdiction, cited_reporter
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW cap_graph_agreement; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.cap_graph_agreement IS 'Edges in both graphs, ours only and theirs only, by the citing case''s year and jurisdiction and the cited case''s jurisdiction and reporter (issue #349). Refreshed by make db-maintenance.';


--
-- Name: cap_graph_case_agreement; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.cap_graph_case_agreement AS
 SELECT s.id AS citing_case_id,
    s.decision_year AS citing_year,
    s.jurisdiction AS citing_jurisdiction,
    count(e.citing_case_id) FILTER (WHERE (e.in_ours AND e.in_theirs)) AS in_both,
    count(e.citing_case_id) FILTER (WHERE (e.in_ours AND (NOT e.in_theirs))) AS ours_only,
    count(e.citing_case_id) FILTER (WHERE (e.in_theirs AND (NOT e.in_ours))) AS theirs_only
   FROM (opinion_citations.cap_graph_scope s
     LEFT JOIN opinion_citations.cap_graph_edges e ON ((e.citing_case_id = s.id)))
  GROUP BY s.id, s.decision_year, s.jurisdiction
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW cap_graph_case_agreement; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.cap_graph_case_agreement IS 'Edges in both graphs, ours only and theirs only, for each citing case in cap_graph_scope, zeros included (issue #349). Refreshed by make db-maintenance.';


--
-- Name: case_name_summary; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.case_name_summary AS
 SELECT COALESCE(cl.status, 'unprocessed'::text) AS status,
    cl.match_tier,
    cu.case_name_source,
    count(*) AS n
   FROM (opinion_citations.citations_unlinked cu
     LEFT JOIN opinion_citations.citation_links cl ON ((cl.citation_id = cu.id)))
  GROUP BY COALESCE(cl.status, 'unprocessed'::text), cl.match_tier, cu.case_name_source
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW case_name_summary; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.case_name_summary IS 'Citations per link status, match tier and case_name_source over the CAP corpus; the twin of moml_citations.case_name_summary (issues #387, #392). Refreshed by make db-maintenance.';


--
-- Name: jurisdiction_citations; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.jurisdiction_citations AS
 SELECT c.decision_year AS citing_year,
    cj.slug AS citing_jurisdiction,
        CASE
            WHEN (ccc.source = 'cap'::text) THEN kj.slug
            ELSE 'uk'::text
        END AS cited_jurisdiction,
    (sum(ccc.opinion_count))::bigint AS citations,
    count(DISTINCT ccc.citing_case_id) AS citing_cases
   FROM ((((opinion_citations.case_case_citations ccc
     JOIN cap.cases c ON ((c.id = ccc.citing_case_id)))
     JOIN cap.jurisdictions cj ON ((cj.id = c.jurisdiction)))
     LEFT JOIN cap.cases k ON ((k.id = ccc.cap_case_id)))
     LEFT JOIN cap.jurisdictions kj ON ((kj.id = k.jurisdiction)))
  WHERE ((ccc.source = ANY (ARRAY['cap'::text, 'er'::text])) AND (NOT ccc.self_cite) AND (c.decision_year IS NOT NULL))
  GROUP BY c.decision_year, cj.slug,
        CASE
            WHEN (ccc.source = 'cap'::text) THEN kj.slug
            ELSE 'uk'::text
        END
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW jurisdiction_citations; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.jurisdiction_citations IS 'Our CAP citation links rolled up by the citing case''s jurisdiction and decision year and the cited case''s jurisdiction (cap.jurisdictions slugs; a cited English Reports case is uk), with the citations (one per opinion and cited case, however many strings cite it) and the distinct citing cases (issue #216). Self-cites, stubs and Code Reporter cases are left out. Read by chambers'' /viz/jurisdictions. Refreshed by make db-maintenance.';


--
-- Name: linking_dashboard_reporters; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.linking_dashboard_reporters AS
 SELECT r.reporter_standard,
    count(*) FILTER (WHERE (cl.status ~~ 'linked%'::text)) AS linked,
    count(*) FILTER (WHERE (cl.status = 'no_match'::text)) AS no_match,
    count(*) FILTER (WHERE (cl.status IS NULL)) AS unprocessed,
    COALESCE(bool_or((r.jurisdiction ~~ 'uk:%'::text)), false) AS uk
   FROM (((opinion_citations.citations_unlinked cu
     LEFT JOIN opinion_citations.citation_links cl ON ((cl.citation_id = cu.id)))
     LEFT JOIN legalhist.whitelist wl ON (((cl.citation_id IS NULL) AND (wl.reporter_found = cu.reporter_abbr) AND (wl.junk = false))))
     JOIN legalhist.reporters r ON ((r.reporter_standard = COALESCE(cl.reporter_standard, wl.reporter_standard))))
  WHERE (COALESCE(r.type, ''::text) <> 'statute'::text)
  GROUP BY r.reporter_standard
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW linking_dashboard_reporters; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_reporters IS 'Linked, no_match and unprocessed citations per reporter for the CAP corpus, by the reporter each citation was read as; the twin of moml_citations.linking_dashboard_reporters (issues #347 and #531). Refreshed by make db-maintenance.';


--
-- Name: linking_dashboard_summary; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.linking_dashboard_summary AS
 SELECT 'total_raw_cites'::text AS metric,
    count(*) AS n
   FROM opinion_citations.citations_unlinked
UNION ALL
 SELECT citation_links.status AS metric,
    count(*) AS n
   FROM opinion_citations.citation_links
  GROUP BY citation_links.status
UNION ALL
 SELECT 'unprocessed'::text AS metric,
    (( SELECT count(*) AS count
           FROM opinion_citations.citations_unlinked) - ( SELECT count(*) AS count
           FROM opinion_citations.citation_links)) AS n
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW linking_dashboard_summary; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_summary IS 'Citation counts by linking status for the CAP corpus, with total_raw_cites and unprocessed; the twin of moml_citations.linking_dashboard_summary (issue #347). Refreshed by make db-maintenance.';


--
-- Name: linking_dashboard_tiers; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.linking_dashboard_tiers AS
 SELECT COALESCE(cl.reporter_standard, wl.reporter_standard) AS reporter_standard,
    cl.status,
    cl.match_tier,
    count(*) AS n
   FROM ((opinion_citations.citations_unlinked cu
     LEFT JOIN opinion_citations.citation_links cl ON ((cl.citation_id = cu.id)))
     LEFT JOIN legalhist.whitelist wl ON (((cl.citation_id IS NULL) AND (wl.reporter_found = cu.reporter_abbr) AND (wl.junk = false))))
  GROUP BY COALESCE(cl.reporter_standard, wl.reporter_standard), cl.status, cl.match_tier
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW linking_dashboard_tiers; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.linking_dashboard_tiers IS 'Every citation detected in the CAP opinions by the reporter it was read as (citation_links.reporter_standard), status and match tier; the twin of moml_citations.linking_dashboard_tiers (issues #347 and #531). Refreshed by make db-maintenance.';


--
-- Name: linking_tier_summary; Type: VIEW; Schema: opinion_citations; Owner: -
--

CREATE VIEW opinion_citations.linking_tier_summary AS
 SELECT COALESCE(status, 'unprocessed'::text) AS status,
    match_tier,
    sum(n) AS n,
    round(((100.0 * sum(n)) / sum(sum(n)) OVER (PARTITION BY linking_dashboard_tiers.status)), 2) AS pct_of_status
   FROM opinion_citations.linking_dashboard_tiers
  WHERE ((status IS NULL) OR (status <> ALL (ARRAY['skipped_junk'::text, 'skipped_not_whitelisted'::text])))
  GROUP BY status, match_tier
  ORDER BY (sum(n)) DESC;


--
-- Name: VIEW linking_tier_summary; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON VIEW opinion_citations.linking_tier_summary IS 'Citations per status and match tier over the CAP corpus, with each tier''s share of its status; the twin of moml_citations.linking_tier_summary (issues #347 and #531).';


--
-- Name: top_reporters; Type: MATERIALIZED VIEW; Schema: opinion_citations; Owner: -
--

CREATE MATERIALIZED VIEW opinion_citations.top_reporters AS
 SELECT reporter_abbr,
    count(*) AS n,
    count(DISTINCT cap_case) AS citing_cases
   FROM opinion_citations.citations_unlinked
  GROUP BY reporter_abbr
  WITH NO DATA;


--
-- Name: MATERIALIZED VIEW top_reporters; Type: COMMENT; Schema: opinion_citations; Owner: -
--

COMMENT ON MATERIALIZED VIEW opinion_citations.top_reporters IS 'Each reporter spelling detected in the CAP opinions, with its citations and citing cases; the twin of legalhist.top_reporters (issue #347). Refreshed by make db-maintenance.';


--
-- Name: database_size; Type: VIEW; Schema: stats; Owner: -
--

CREATE VIEW stats.database_size AS
 SELECT pg_size_pretty(pg_database_size('law'::name)) AS pg_size_pretty;


--
-- Name: table_row_counts; Type: VIEW; Schema: stats; Owner: -
--

CREATE VIEW stats.table_row_counts AS
 WITH tbl AS (
         SELECT tables.table_schema,
            tables.table_name
           FROM information_schema.tables
          WHERE (((tables.table_name)::name !~~ 'pg_%'::text) AND ((tables.table_schema)::name <> ALL (ARRAY['information_schema'::name, 'stats'::name])))
        )
 SELECT table_schema,
    table_name,
    (((xpath('/row/c/text()'::text, query_to_xml(format('select count(*) as c from %I.%I'::text, table_schema, table_name), false, true, ''::text)))[1])::text)::integer AS row_count
   FROM tbl
  ORDER BY table_schema, (((xpath('/row/c/text()'::text, query_to_xml(format('select count(*) as c from %I.%I'::text, table_schema, table_name), false, true, ''::text)))[1])::text)::integer DESC;


--
-- Name: table_sizes; Type: VIEW; Schema: stats; Owner: -
--

CREATE VIEW stats.table_sizes AS
 SELECT (n.nspname)::text AS namespace,
    (c.relname)::text AS tablename,
    c.relkind AS type,
    pg_size_pretty(pg_total_relation_size((c.oid)::regclass)) AS total_size,
    pg_total_relation_size((c.oid)::regclass) AS size
   FROM (pg_class c
     LEFT JOIN pg_namespace n ON ((n.oid = c.relnamespace)))
  WHERE ((n.nspname <> ALL (ARRAY['pg_catalog'::name, 'information_schema'::name])) AND (c.relkind <> 'i'::"char") AND (n.nspname !~ '^pg_toast'::text))
  ORDER BY (pg_total_relation_size((c.oid)::regclass)) DESC;


--
-- Name: migrations_dbmate; Type: TABLE; Schema: sys_admin; Owner: -
--

CREATE TABLE sys_admin.migrations_dbmate (
    version character varying(128) NOT NULL
);


--
-- Name: schools_to_textbooks; Type: VIEW; Schema: textbooks; Owner: -
--

CREATE VIEW textbooks.schools_to_textbooks AS
 SELECT DISTINCT tv.school,
    tw.workid,
    tw.title
   FROM (( SELECT textbooks_works.workid,
            textbooks_works.work_title AS title,
            unnest(textbooks_works.moml_webids) AS moml_webid
           FROM legalhist.textbooks_works) tw
     LEFT JOIN legalhist.textbooks_vols tv ON ((tw.moml_webid = tv.webid)))
  ORDER BY tw.workid;


--
-- Name: reporters_alt_diffvols_abbreviations; Type: TABLE; Schema: to_delete; Owner: -
--

CREATE TABLE to_delete.reporters_alt_diffvols_abbreviations (
    cap_abbr text,
    alt_abbr text,
    reporter_title text
);


--
-- Name: TABLE reporters_alt_diffvols_abbreviations; Type: COMMENT; Schema: to_delete; Owner: -
--

COMMENT ON TABLE to_delete.reporters_alt_diffvols_abbreviations IS 'The mapping between abbreviations and CAP reporters and our alternative reporters';


--
-- Name: reporters_alt_samevols_abbreviations; Type: TABLE; Schema: to_delete; Owner: -
--

CREATE TABLE to_delete.reporters_alt_samevols_abbreviations (
    cap_abbr text NOT NULL,
    alt_abbr text NOT NULL
);


--
-- Name: TABLE reporters_alt_samevols_abbreviations; Type: COMMENT; Schema: to_delete; Owner: -
--

COMMENT ON TABLE to_delete.reporters_alt_samevols_abbreviations IS 'Alternative reporters to reporters in CAP, where the volume numbers are the same as CAP but abbreviations/names are different';


--
-- Name: reporters_nominate; Type: TABLE; Schema: to_delete; Owner: -
--

CREATE TABLE to_delete.reporters_nominate (
    reporter_title text NOT NULL,
    level text,
    jurisdiction text,
    single_vol boolean NOT NULL,
    year_start integer,
    year_end integer,
    reporter_standard text
);


--
-- Name: TABLE reporters_nominate; Type: COMMENT; Schema: to_delete; Owner: -
--

COMMENT ON TABLE to_delete.reporters_nominate IS 'Alternative reporters to reporters in CAP, where the volume numbers are different from CAP';


--
-- Name: reporters_single_volume_abbr; Type: VIEW; Schema: to_delete; Owner: -
--

CREATE VIEW to_delete.reporters_single_volume_abbr AS
 SELECT a.alt_abbr,
    r.reporter_title
   FROM (to_delete.reporters_nominate r
     LEFT JOIN to_delete.reporters_alt_diffvols_abbreviations a ON ((r.reporter_title = a.reporter_title)))
  WHERE (r.single_vol = true);


--
-- Name: citations cap_citations_unique; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.citations
    ADD CONSTRAINT cap_citations_unique UNIQUE (cite, type, "case");


--
-- Name: cases cases_pkey; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.cases
    ADD CONSTRAINT cases_pkey PRIMARY KEY (id);


--
-- Name: courts courts_pkey; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.courts
    ADD CONSTRAINT courts_pkey PRIMARY KEY (id);


--
-- Name: jurisdictions jurisdictions_pkey; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.jurisdictions
    ADD CONSTRAINT jurisdictions_pkey PRIMARY KEY (id);


--
-- Name: opinions opinions_pkey; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.opinions
    ADD CONSTRAINT opinions_pkey PRIMARY KEY (id);


--
-- Name: reporters reporters_pkey; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.reporters
    ADD CONSTRAINT reporters_pkey PRIMARY KEY (id);


--
-- Name: volumes volumes_pkey; Type: CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.volumes
    ADD CONSTRAINT volumes_pkey PRIMARY KEY (barcode);


--
-- Name: metadata metadata_pkey1; Type: CONSTRAINT; Schema: cap_citations; Owner: -
--

ALTER TABLE ONLY cap_citations.metadata
    ADD CONSTRAINT metadata_pkey1 PRIMARY KEY (id);


--
-- Name: cases cases_pkey; Type: CONSTRAINT; Schema: english_reports; Owner: -
--

ALTER TABLE ONLY english_reports.cases
    ADD CONSTRAINT cases_pkey PRIMARY KEY (id);


--
-- Name: murrell_title_moves murrell_title_moves_pkey; Type: CONSTRAINT; Schema: english_reports; Owner: -
--

ALTER TABLE ONLY english_reports.murrell_title_moves
    ADD CONSTRAINT murrell_title_moves_pkey PRIMARY KEY (id);


--
-- Name: citations citations_pkey; Type: CONSTRAINT; Schema: freelaw; Owner: -
--

ALTER TABLE ONLY freelaw.citations
    ADD CONSTRAINT citations_pkey PRIMARY KEY (id);


--
-- Name: clusters_to_cap clusters_to_cap_pkey; Type: CONSTRAINT; Schema: freelaw; Owner: -
--

ALTER TABLE ONLY freelaw.clusters_to_cap
    ADD CONSTRAINT clusters_to_cap_pkey PRIMARY KEY (cluster_id);


--
-- Name: cap_jurisdiction_codes cap_jurisdiction_codes_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.cap_jurisdiction_codes
    ADD CONSTRAINT cap_jurisdiction_codes_pkey PRIMARY KEY (cap_jurisdiction);


--
-- Name: code_reporter code_reporter_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.code_reporter
    ADD CONSTRAINT code_reporter_pkey PRIMARY KEY (id);


--
-- Name: ocr_corrections ocr_corrections_unique; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.ocr_corrections
    ADD CONSTRAINT ocr_corrections_unique UNIQUE (mistake, correction);


--
-- Name: whitelist reporters_citation_to_cap_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.whitelist
    ADD CONSTRAINT reporters_citation_to_cap_pkey PRIMARY KEY (reporter_found);


--
-- Name: reporters reporters_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.reporters
    ADD CONSTRAINT reporters_pkey PRIMARY KEY (reporter_standard);


--
-- Name: stub_case_metadata stub_case_metadata_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.stub_case_metadata
    ADD CONSTRAINT stub_case_metadata_pkey PRIMARY KEY (cite);


--
-- Name: stub_cases stub_cases_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.stub_cases
    ADD CONSTRAINT stub_cases_pkey PRIMARY KEY (cite);


--
-- Name: stub_cases stub_cases_reporter_vol_year_volume_page_uq; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.stub_cases
    ADD CONSTRAINT stub_cases_reporter_vol_year_volume_page_uq UNIQUE NULLS NOT DISTINCT (reporter_standard, vol_year, volume, page);


--
-- Name: textbooks_works textbooks_works_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.textbooks_works
    ADD CONSTRAINT textbooks_works_pkey PRIMARY KEY (workid);


--
-- Name: whitelist_state_readings whitelist_state_readings_pkey; Type: CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.whitelist_state_readings
    ADD CONSTRAINT whitelist_state_readings_pkey PRIMARY KEY (reporter_found, jurisdiction);


--
-- Name: duplicate_copies duplicate_copies_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.duplicate_copies
    ADD CONSTRAINT duplicate_copies_pkey PRIMARY KEY (removed_psmid);


--
-- Name: edition_loc_subjects edition_loc_subjects_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.edition_loc_subjects
    ADD CONSTRAINT edition_loc_subjects_pkey PRIMARY KEY (bibliographicid, "position");


--
-- Name: edition_subjects edition_subjects_bibliographicid_position_key; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.edition_subjects
    ADD CONSTRAINT edition_subjects_bibliographicid_position_key UNIQUE (bibliographicid, "position");


--
-- Name: edition_subjects edition_subjects_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.edition_subjects
    ADD CONSTRAINT edition_subjects_pkey PRIMARY KEY (bibliographicid, subject);


--
-- Name: editions editions_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.editions
    ADD CONSTRAINT editions_pkey PRIMARY KEY (bibliographicid);


--
-- Name: hathitrust_volumes hathitrust_volumes_htid_key; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.hathitrust_volumes
    ADD CONSTRAINT hathitrust_volumes_htid_key UNIQUE (htid);


--
-- Name: hathitrust_volumes hathitrust_volumes_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.hathitrust_volumes
    ADD CONSTRAINT hathitrust_volumes_pkey PRIMARY KEY (psmid);


--
-- Name: page_ocrtext moml_page_ocrtext_pk; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.page_ocrtext
    ADD CONSTRAINT moml_page_ocrtext_pk PRIMARY KEY (psmid, pageid);


--
-- Name: page page_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.page
    ADD CONSTRAINT page_pkey PRIMARY KEY (pageid, psmid);


--
-- Name: volume_sets volume_sets_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volume_sets
    ADD CONSTRAINT volume_sets_pkey PRIMARY KEY (psmid, sibling_psmid);


--
-- Name: volumes volumes_asset_id_key; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volumes
    ADD CONSTRAINT volumes_asset_id_key UNIQUE (asset_id);


--
-- Name: volumes volumes_gale_id_key; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volumes
    ADD CONSTRAINT volumes_gale_id_key UNIQUE (gale_id);


--
-- Name: volumes volumes_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volumes
    ADD CONSTRAINT volumes_pkey PRIMARY KEY (psmid);


--
-- Name: volumes volumes_webid_key; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volumes
    ADD CONSTRAINT volumes_webid_key UNIQUE (webid);


--
-- Name: works works_pkey; Type: CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.works
    ADD CONSTRAINT works_pkey PRIMARY KEY (work_id);


--
-- Name: book_info book_info_pkey; Type: CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.book_info
    ADD CONSTRAINT book_info_pkey PRIMARY KEY (psmid);


--
-- Name: legal_treatises_metadata legal_treatises_metadata_pkey; Type: CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.legal_treatises_metadata
    ADD CONSTRAINT legal_treatises_metadata_pkey PRIMARY KEY (psmid);


--
-- Name: volume_year_changes volume_year_changes_pkey; Type: CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.volume_year_changes
    ADD CONSTRAINT volume_year_changes_pkey PRIMARY KEY (psmid);


--
-- Name: citation_links citation_links_pkey; Type: CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citation_links
    ADD CONSTRAINT citation_links_pkey PRIMARY KEY (citation_id);


--
-- Name: citations_unlinked citations_unlinked_pkey; Type: CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citations_unlinked
    ADD CONSTRAINT citations_unlinked_pkey PRIMARY KEY (id);


--
-- Name: llm_links llm_links_pkey; Type: CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_links
    ADD CONSTRAINT llm_links_pkey PRIMARY KEY (psmid, pageid, seq);


--
-- Name: llm_pages llm_pages_pkey; Type: CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_pages
    ADD CONSTRAINT llm_pages_pkey PRIMARY KEY (psmid, pageid);


--
-- Name: citations_unlinked moml_citations_id_key; Type: CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citations_unlinked
    ADD CONSTRAINT moml_citations_id_key UNIQUE (id);


--
-- Name: citation_links citation_links_pkey; Type: CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citation_links
    ADD CONSTRAINT citation_links_pkey PRIMARY KEY (citation_id);


--
-- Name: citations_unlinked citations_unlinked_pkey; Type: CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citations_unlinked
    ADD CONSTRAINT citations_unlinked_pkey PRIMARY KEY (id);


--
-- Name: migrations_dbmate migrations_dbmate_pkey; Type: CONSTRAINT; Schema: sys_admin; Owner: -
--

ALTER TABLE ONLY sys_admin.migrations_dbmate
    ADD CONSTRAINT migrations_dbmate_pkey PRIMARY KEY (version);


--
-- Name: reporters_alt_samevols_abbreviations reporter_alt_abbr_unique; Type: CONSTRAINT; Schema: to_delete; Owner: -
--

ALTER TABLE ONLY to_delete.reporters_alt_samevols_abbreviations
    ADD CONSTRAINT reporter_alt_abbr_unique UNIQUE (cap_abbr, alt_abbr);


--
-- Name: reporters_alt_diffvols_abbreviations reporter_alt_diff_vols_abbr_unique; Type: CONSTRAINT; Schema: to_delete; Owner: -
--

ALTER TABLE ONLY to_delete.reporters_alt_diffvols_abbreviations
    ADD CONSTRAINT reporter_alt_diff_vols_abbr_unique UNIQUE (cap_abbr, alt_abbr);


--
-- Name: reporters_nominate reporters_alt_diff_vols_pkey; Type: CONSTRAINT; Schema: to_delete; Owner: -
--

ALTER TABLE ONLY to_delete.reporters_nominate
    ADD CONSTRAINT reporters_alt_diff_vols_pkey PRIMARY KEY (reporter_title);


--
-- Name: cap_case_first_page_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_case_first_page_idx ON cap.cases USING btree (first_page);


--
-- Name: cap_case_jurisdiction_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_case_jurisdiction_idx ON cap.cases USING btree (jurisdiction);


--
-- Name: cap_case_last_page_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_case_last_page_idx ON cap.cases USING btree (last_page);


--
-- Name: cap_case_reporter_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_case_reporter_idx ON cap.cases USING btree (reporter);


--
-- Name: cap_case_volume_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_case_volume_idx ON cap.cases USING btree (volume);


--
-- Name: cap_case_year_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_case_year_idx ON cap.cases USING btree (decision_year);


--
-- Name: cap_citations_case_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_citations_case_idx ON cap.citations USING btree ("case");


--
-- Name: cap_citations_cite_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX cap_citations_cite_idx ON cap.citations USING btree (cite);


--
-- Name: cap_reporters_to_jurisdictions_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE UNIQUE INDEX cap_reporters_to_jurisdictions_idx ON cap.reporters_to_jurisdictions USING btree (reporter, jurisdiction);


--
-- Name: cap_volumes_to_jurisdictions_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE UNIQUE INDEX cap_volumes_to_jurisdictions_idx ON cap.volumes_to_jurisdictions USING btree (barcode, jurisdiction);


--
-- Name: opinions_case_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX opinions_case_idx ON cap.opinions USING btree ("case");


--
-- Name: reporter_abbreviations_abbreviation_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE UNIQUE INDEX reporter_abbreviations_abbreviation_idx ON cap.reporter_abbreviations USING btree (abbreviation);


--
-- Name: reporters_short_name_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX reporters_short_name_idx ON cap.reporters USING btree (short_name);


--
-- Name: reporters_to_jurisdictions_jurisdiction_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX reporters_to_jurisdictions_jurisdiction_idx ON cap.reporters_to_jurisdictions USING btree (jurisdiction);


--
-- Name: reporters_to_jurisdictions_reporter_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX reporters_to_jurisdictions_reporter_idx ON cap.reporters_to_jurisdictions USING btree (reporter);


--
-- Name: volumes_volume_number_idx; Type: INDEX; Schema: cap; Owner: -
--

CREATE INDEX volumes_volume_number_idx ON cap.volumes USING btree (volume_number);


--
-- Name: citations_cites_from_idx; Type: INDEX; Schema: cap_citations; Owner: -
--

CREATE INDEX citations_cites_from_idx ON cap_citations.citations USING btree (cites_from);


--
-- Name: citations_cites_to_idx; Type: INDEX; Schema: cap_citations; Owner: -
--

CREATE INDEX citations_cites_to_idx ON cap_citations.citations USING btree (cites_to);


--
-- Name: metadata_decision_year_idx; Type: INDEX; Schema: cap_citations; Owner: -
--

CREATE INDEX metadata_decision_year_idx ON cap_citations.metadata USING btree (decision_year);


--
-- Name: metadata_jurisdiction__name_idx; Type: INDEX; Schema: cap_citations; Owner: -
--

CREATE INDEX metadata_jurisdiction__name_idx ON cap_citations.metadata USING btree (jurisdiction_name);


--
-- Name: er_cases_er_cite_idx; Type: INDEX; Schema: english_reports; Owner: -
--

CREATE INDEX er_cases_er_cite_idx ON english_reports.cases USING btree (er_cite);


--
-- Name: er_cases_er_parallel_cite_idx; Type: INDEX; Schema: english_reports; Owner: -
--

CREATE INDEX er_cases_er_parallel_cite_idx ON english_reports.cases USING btree (er_parallel_cite);


--
-- Name: er_cases_er_year_idx; Type: INDEX; Schema: english_reports; Owner: -
--

CREATE INDEX er_cases_er_year_idx ON english_reports.cases USING btree (er_year);


--
-- Name: freelaw_cite_to_cap_uq; Type: INDEX; Schema: freelaw; Owner: -
--

CREATE UNIQUE INDEX freelaw_cite_to_cap_uq ON freelaw.cite_to_cap USING btree (cite);


--
-- Name: idx_freelaw_citations_cite; Type: INDEX; Schema: freelaw; Owner: -
--

CREATE INDEX idx_freelaw_citations_cite ON freelaw.citations USING btree (cite);


--
-- Name: idx_freelaw_citations_cluster_id; Type: INDEX; Schema: freelaw; Owner: -
--

CREATE INDEX idx_freelaw_citations_cluster_id ON freelaw.citations USING btree (cluster_id);


--
-- Name: idx_freelaw_clusters_to_cap_cap_case_id; Type: INDEX; Schema: freelaw; Owner: -
--

CREATE INDEX idx_freelaw_clusters_to_cap_cap_case_id ON freelaw.clusters_to_cap USING btree (cap_case_id) WHERE (cap_case_id IS NOT NULL);


--
-- Name: code_reporter_court_cap_id_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX code_reporter_court_cap_id_idx ON legalhist.code_reporter USING btree (court_cap_id);


--
-- Name: code_reporter_decision_year_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX code_reporter_decision_year_idx ON legalhist.code_reporter USING btree (decision_year);


--
-- Name: code_reporter_official_citation_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX code_reporter_official_citation_idx ON legalhist.code_reporter USING btree (official_citation);


--
-- Name: code_reporter_volume_number_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX code_reporter_volume_number_idx ON legalhist.code_reporter USING btree (volume_number);


--
-- Name: idx_reporters_jurisdiction; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX idx_reporters_jurisdiction ON legalhist.reporters USING btree (jurisdiction text_pattern_ops);


--
-- Name: reporters_alt_diffvols_volumes_cap_reporter_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX reporters_alt_diffvols_volumes_cap_reporter_idx ON legalhist.reporters_diffvols USING btree (cap_reporter);


--
-- Name: reporters_alt_diffvols_volumes_vol_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX reporters_alt_diffvols_volumes_vol_idx ON legalhist.reporters_diffvols USING btree (vol);


--
-- Name: reporters_citation_to_cap_reporter_standard_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX reporters_citation_to_cap_reporter_standard_idx ON legalhist.whitelist USING btree (reporter_standard);


--
-- Name: textbooks_bibliographicid2_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX textbooks_bibliographicid2_idx ON legalhist.textbooks_vols USING btree (bibliographicid);


--
-- Name: textbooks_bibliographicid_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX textbooks_bibliographicid_idx ON legalhist.textbooks_vols USING btree (bibliographicid);


--
-- Name: textbooks_psmid2_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX textbooks_psmid2_idx ON legalhist.textbooks_vols USING btree (psmid);


--
-- Name: textbooks_psmid_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX textbooks_psmid_idx ON legalhist.textbooks_vols USING btree (psmid);


--
-- Name: top_reporters_n_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX top_reporters_n_idx ON legalhist.top_reporters USING btree (n DESC);


--
-- Name: top_reporters_reporter_abbr_idx; Type: INDEX; Schema: legalhist; Owner: -
--

CREATE INDEX top_reporters_reporter_abbr_idx ON legalhist.top_reporters USING btree (reporter_abbr);


--
-- Name: edition_subjects_subject_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX edition_subjects_subject_idx ON moml.edition_subjects USING btree (subject);


--
-- Name: editions_copy_of_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX editions_copy_of_idx ON moml.editions USING btree (copy_of) WHERE (copy_of IS NOT NULL);


--
-- Name: editions_work_id_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX editions_work_id_idx ON moml.editions USING btree (work_id);


--
-- Name: hathitrust_volumes_moml_psmid_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX hathitrust_volumes_moml_psmid_idx ON moml.hathitrust_volumes USING btree (moml_psmid);


--
-- Name: page_bodytype_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX page_bodytype_idx ON moml.page USING btree (type) WHERE ((type)::text = 'bodyPage'::text);


--
-- Name: page_content_psmid_pageid_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX page_content_psmid_pageid_idx ON moml.page_content USING btree (psmid, pageid);


--
-- Name: page_psmid_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX page_psmid_idx ON moml.page USING btree (psmid);


--
-- Name: volume_sets_sibling_psmid_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX volume_sets_sibling_psmid_idx ON moml.volume_sets USING btree (sibling_psmid);


--
-- Name: volumes_bibliographicid_idx; Type: INDEX; Schema: moml; Owner: -
--

CREATE INDEX volumes_bibliographicid_idx ON moml.volumes USING btree (bibliographicid);


--
-- Name: book_info_bibliographicid_idx; Type: INDEX; Schema: moml_archive; Owner: -
--

CREATE INDEX book_info_bibliographicid_idx ON moml_archive.book_info USING btree (bibliographicid);


--
-- Name: book_info_webid_idx; Type: INDEX; Schema: moml_archive; Owner: -
--

CREATE INDEX book_info_webid_idx ON moml_archive.book_info USING btree (webid);


--
-- Name: book_subject_subject_idx; Type: INDEX; Schema: moml_archive; Owner: -
--

CREATE INDEX book_subject_subject_idx ON moml_archive.book_subject USING btree (subject);


--
-- Name: case_edition_counts_cite_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX case_edition_counts_cite_idx ON moml_citations.case_edition_counts USING btree (cite);


--
-- Name: case_edition_counts_cites_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX case_edition_counts_cites_idx ON moml_citations.case_edition_counts USING btree (cites DESC, case_key);


--
-- Name: case_edition_counts_editions_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX case_edition_counts_editions_idx ON moml_citations.case_edition_counts USING btree (editions DESC, case_key);


--
-- Name: case_edition_counts_key_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX case_edition_counts_key_uq ON moml_citations.case_edition_counts USING btree (case_key);


--
-- Name: case_edition_counts_name_trgm_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX case_edition_counts_name_trgm_idx ON moml_citations.case_edition_counts USING gin (name public.gin_trgm_ops);


--
-- Name: case_edition_counts_source_editions_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX case_edition_counts_source_editions_idx ON moml_citations.case_edition_counts USING btree (source, editions DESC, case_key);


--
-- Name: case_edition_counts_works_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX case_edition_counts_works_idx ON moml_citations.case_edition_counts USING btree (works DESC, case_key);


--
-- Name: case_name_summary_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX case_name_summary_uq ON moml_citations.case_name_summary USING btree (status, match_tier, case_name_source) NULLS NOT DISTINCT;


--
-- Name: citation_links_cite_normalized_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX citation_links_cite_normalized_idx ON moml_citations.citation_links USING btree (cite_normalized);


--
-- Name: citations_unlinked_reporter_abbr_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX citations_unlinked_reporter_abbr_idx ON moml_citations.citations_unlinked USING btree (reporter_abbr);


--
-- Name: citations_unlinked_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX citations_unlinked_uq ON moml_citations.citations_unlinked USING btree (moml_treatise, moml_page, COALESCE(volume, '-1'::integer), reporter_abbr, page, COALESCE(year, '-1'::integer));


--
-- Name: citations_unmatched_top_n_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX citations_unmatched_top_n_idx ON moml_citations.citations_unmatched_top USING btree (n DESC);


--
-- Name: citations_unmatched_top_reporter_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX citations_unmatched_top_reporter_idx ON moml_citations.citations_unmatched_top USING btree (reporter_standard, n DESC);


--
-- Name: citations_unmatched_top_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX citations_unmatched_top_uq ON moml_citations.citations_unmatched_top USING btree (volume, reporter_standard, page) NULLS NOT DISTINCT;


--
-- Name: edition_case_citations_cap_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_case_citations_cap_idx ON moml_citations.edition_case_citations USING btree (cap_case_id) WHERE (cap_case_id IS NOT NULL);


--
-- Name: edition_case_citations_code_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_case_citations_code_idx ON moml_citations.edition_case_citations USING btree (code_reporter_id) WHERE (code_reporter_id IS NOT NULL);


--
-- Name: edition_case_citations_er_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_case_citations_er_idx ON moml_citations.edition_case_citations USING btree (er_case_id) WHERE (er_case_id IS NOT NULL);


--
-- Name: edition_case_citations_stub_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_case_citations_stub_idx ON moml_citations.edition_case_citations USING btree (stub_cite) WHERE (stub_cite IS NOT NULL);


--
-- Name: edition_case_citations_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX edition_case_citations_uq ON moml_citations.edition_case_citations USING btree (bibliographicid, cap_case_id, er_case_id, code_reporter_id, stub_cite) NULLS NOT DISTINCT;


--
-- Name: edition_citation_counts_cites_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_citation_counts_cites_idx ON moml_citations.edition_citation_counts USING btree (cites DESC);


--
-- Name: edition_citation_counts_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX edition_citation_counts_uq ON moml_citations.edition_citation_counts USING btree (bibliographicid);


--
-- Name: edition_citation_counts_work_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_citation_counts_work_idx ON moml_citations.edition_citation_counts USING btree (work_id);


--
-- Name: edition_reporter_citations_reporter_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX edition_reporter_citations_reporter_idx ON moml_citations.edition_reporter_citations USING btree (reporter_standard, cites DESC);


--
-- Name: edition_reporter_citations_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX edition_reporter_citations_uq ON moml_citations.edition_reporter_citations USING btree (bibliographicid, reporter_standard);


--
-- Name: idx_citation_links_cap; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_cap ON moml_citations.citation_links USING btree (cap_case_id) WHERE (cap_case_id IS NOT NULL);


--
-- Name: idx_citation_links_code; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_code ON moml_citations.citation_links USING btree (code_reporter_id) WHERE (code_reporter_id IS NOT NULL);


--
-- Name: idx_citation_links_er; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_er ON moml_citations.citation_links USING btree (er_case_id) WHERE (er_case_id IS NOT NULL);


--
-- Name: idx_citation_links_reporter; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_reporter ON moml_citations.citation_links USING btree (reporter_standard, status, match_tier);


--
-- Name: idx_citation_links_status; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_status ON moml_citations.citation_links USING btree (status);


--
-- Name: idx_citation_links_stub; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_stub ON moml_citations.citation_links USING btree (stub_cite) WHERE (stub_cite IS NOT NULL);


--
-- Name: idx_citation_links_stub_candidate; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX idx_citation_links_stub_candidate ON moml_citations.citation_links USING btree (stub_candidate) WHERE (stub_candidate IS NOT NULL);


--
-- Name: linking_dashboard_reporters_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX linking_dashboard_reporters_uq ON moml_citations.linking_dashboard_reporters USING btree (reporter_standard);


--
-- Name: linking_dashboard_summary_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX linking_dashboard_summary_uq ON moml_citations.linking_dashboard_summary USING btree (metric);


--
-- Name: linking_dashboard_tiers_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX linking_dashboard_tiers_uq ON moml_citations.linking_dashboard_tiers USING btree (reporter_standard, status, match_tier) NULLS NOT DISTINCT;


--
-- Name: llm_links_cap_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX llm_links_cap_idx ON moml_citations.llm_links USING btree (cap_case_id) WHERE (cap_case_id IS NOT NULL);


--
-- Name: llm_links_code_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX llm_links_code_idx ON moml_citations.llm_links USING btree (code_reporter_id) WHERE (code_reporter_id IS NOT NULL);


--
-- Name: llm_links_er_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX llm_links_er_idx ON moml_citations.llm_links USING btree (er_case_id) WHERE (er_case_id IS NOT NULL);


--
-- Name: llm_links_stub_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX llm_links_stub_idx ON moml_citations.llm_links USING btree (stub_cite) WHERE (stub_cite IS NOT NULL);


--
-- Name: reporter_case_citations_editions_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX reporter_case_citations_editions_idx ON moml_citations.reporter_case_citations USING btree (reporter_standard, editions DESC);


--
-- Name: reporter_case_citations_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX reporter_case_citations_uq ON moml_citations.reporter_case_citations USING btree (reporter_standard, case_key);


--
-- Name: treatise_citation_counts_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX treatise_citation_counts_uq ON moml_citations.treatise_citation_counts USING btree (moml_treatise);


--
-- Name: work_citation_counts_cites_idx; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE INDEX work_citation_counts_cites_idx ON moml_citations.work_citation_counts USING btree (cites DESC);


--
-- Name: work_citation_counts_uq; Type: INDEX; Schema: moml_citations; Owner: -
--

CREATE UNIQUE INDEX work_citation_counts_uq ON moml_citations.work_citation_counts USING btree (work_id);


--
-- Name: cap_graph_agreement_reporter_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX cap_graph_agreement_reporter_idx ON opinion_citations.cap_graph_agreement USING btree (cited_reporter);


--
-- Name: cap_graph_agreement_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX cap_graph_agreement_uq ON opinion_citations.cap_graph_agreement USING btree (citing_year, citing_jurisdiction, cited_jurisdiction, cited_reporter);


--
-- Name: cap_graph_case_agreement_ours_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX cap_graph_case_agreement_ours_idx ON opinion_citations.cap_graph_case_agreement USING btree (ours_only DESC);


--
-- Name: cap_graph_case_agreement_pkey; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX cap_graph_case_agreement_pkey ON opinion_citations.cap_graph_case_agreement USING btree (citing_case_id);


--
-- Name: cap_graph_case_agreement_theirs_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX cap_graph_case_agreement_theirs_idx ON opinion_citations.cap_graph_case_agreement USING btree (theirs_only DESC);


--
-- Name: cap_graph_edges_disagree_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX cap_graph_edges_disagree_idx ON opinion_citations.cap_graph_edges USING btree (cited_reporter, in_ours, cited_case_id, citing_case_id) WHERE (in_ours <> in_theirs);


--
-- Name: cap_graph_edges_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX cap_graph_edges_uq ON opinion_citations.cap_graph_edges USING btree (citing_case_id, cited_case_id);


--
-- Name: cap_graph_scope_pkey; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX cap_graph_scope_pkey ON opinion_citations.cap_graph_scope USING btree (id);


--
-- Name: case_case_citations_cap_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX case_case_citations_cap_idx ON opinion_citations.case_case_citations USING btree (cap_case_id) WHERE (cap_case_id IS NOT NULL);


--
-- Name: case_case_citations_code_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX case_case_citations_code_idx ON opinion_citations.case_case_citations USING btree (code_reporter_id) WHERE (code_reporter_id IS NOT NULL);


--
-- Name: case_case_citations_er_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX case_case_citations_er_idx ON opinion_citations.case_case_citations USING btree (er_case_id) WHERE (er_case_id IS NOT NULL);


--
-- Name: case_case_citations_stub_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX case_case_citations_stub_idx ON opinion_citations.case_case_citations USING btree (stub_cite) WHERE (stub_cite IS NOT NULL);


--
-- Name: case_case_citations_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX case_case_citations_uq ON opinion_citations.case_case_citations USING btree (citing_case_id, cap_case_id, er_case_id, code_reporter_id, stub_cite) NULLS NOT DISTINCT;


--
-- Name: case_name_summary_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX case_name_summary_uq ON opinion_citations.case_name_summary USING btree (status, match_tier, case_name_source) NULLS NOT DISTINCT;


--
-- Name: citation_links_cite_normalized_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX citation_links_cite_normalized_idx ON opinion_citations.citation_links USING btree (cite_normalized);


--
-- Name: citations_unlinked_cap_case_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX citations_unlinked_cap_case_idx ON opinion_citations.citations_unlinked USING btree (cap_case);


--
-- Name: citations_unlinked_reporter_abbr_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX citations_unlinked_reporter_abbr_idx ON opinion_citations.citations_unlinked USING btree (reporter_abbr);


--
-- Name: citations_unlinked_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX citations_unlinked_uq ON opinion_citations.citations_unlinked USING btree (cap_opinion, COALESCE(volume, '-1'::integer), reporter_abbr, page, COALESCE(year, '-1'::integer));


--
-- Name: idx_citation_links_cap; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_cap ON opinion_citations.citation_links USING btree (cap_case_id) WHERE (cap_case_id IS NOT NULL);


--
-- Name: idx_citation_links_code; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_code ON opinion_citations.citation_links USING btree (code_reporter_id) WHERE (code_reporter_id IS NOT NULL);


--
-- Name: idx_citation_links_er; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_er ON opinion_citations.citation_links USING btree (er_case_id) WHERE (er_case_id IS NOT NULL);


--
-- Name: idx_citation_links_reporter; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_reporter ON opinion_citations.citation_links USING btree (reporter_standard, status, match_tier);


--
-- Name: idx_citation_links_status; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_status ON opinion_citations.citation_links USING btree (status);


--
-- Name: idx_citation_links_stub; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_stub ON opinion_citations.citation_links USING btree (stub_cite) WHERE (stub_cite IS NOT NULL);


--
-- Name: idx_citation_links_stub_candidate; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX idx_citation_links_stub_candidate ON opinion_citations.citation_links USING btree (stub_candidate) WHERE (stub_candidate IS NOT NULL);


--
-- Name: jurisdiction_citations_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX jurisdiction_citations_uq ON opinion_citations.jurisdiction_citations USING btree (citing_jurisdiction, cited_jurisdiction, citing_year);


--
-- Name: linking_dashboard_reporters_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX linking_dashboard_reporters_uq ON opinion_citations.linking_dashboard_reporters USING btree (reporter_standard);


--
-- Name: linking_dashboard_summary_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX linking_dashboard_summary_uq ON opinion_citations.linking_dashboard_summary USING btree (metric);


--
-- Name: linking_dashboard_tiers_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX linking_dashboard_tiers_uq ON opinion_citations.linking_dashboard_tiers USING btree (reporter_standard, status, match_tier) NULLS NOT DISTINCT;


--
-- Name: top_reporters_n_idx; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE INDEX top_reporters_n_idx ON opinion_citations.top_reporters USING btree (n DESC);


--
-- Name: top_reporters_reporter_abbr_uq; Type: INDEX; Schema: opinion_citations; Owner: -
--

CREATE UNIQUE INDEX top_reporters_reporter_abbr_uq ON opinion_citations.top_reporters USING btree (reporter_abbr);


--
-- Name: reporter_alt_same_vols_alt_abbr_idx; Type: INDEX; Schema: to_delete; Owner: -
--

CREATE INDEX reporter_alt_same_vols_alt_abbr_idx ON to_delete.reporters_alt_samevols_abbreviations USING btree (alt_abbr);


--
-- Name: reporter_alt_same_vols_cap_abbr_idx; Type: INDEX; Schema: to_delete; Owner: -
--

CREATE INDEX reporter_alt_same_vols_cap_abbr_idx ON to_delete.reporters_alt_samevols_abbreviations USING btree (cap_abbr);


--
-- Name: reporters_alt_diff_vols_single_vol_idx; Type: INDEX; Schema: to_delete; Owner: -
--

CREATE INDEX reporters_alt_diff_vols_single_vol_idx ON to_delete.reporters_nominate USING btree (single_vol);


--
-- Name: reporters_alt_diffvols_abbreviations_alt_abbr_idx; Type: INDEX; Schema: to_delete; Owner: -
--

CREATE INDEX reporters_alt_diffvols_abbreviations_alt_abbr_idx ON to_delete.reporters_alt_diffvols_abbreviations USING btree (alt_abbr);


--
-- Name: reporters_alt_diffvols_abbreviations_cap_abbr_idx; Type: INDEX; Schema: to_delete; Owner: -
--

CREATE INDEX reporters_alt_diffvols_abbreviations_cap_abbr_idx ON to_delete.reporters_alt_diffvols_abbreviations USING btree (cap_abbr);


--
-- Name: reporters_alt_diffvols_abbreviations_reporter_title_idx; Type: INDEX; Schema: to_delete; Owner: -
--

CREATE INDEX reporters_alt_diffvols_abbreviations_reporter_title_idx ON to_delete.reporters_alt_diffvols_abbreviations USING btree (reporter_title);


--
-- Name: editions editions_copy_check; Type: TRIGGER; Schema: moml; Owner: -
--

CREATE CONSTRAINT TRIGGER editions_copy_check AFTER INSERT OR UPDATE ON moml.editions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION moml.check_edition_copy();


--
-- Name: cases cap_cases_court_fk; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.cases
    ADD CONSTRAINT cap_cases_court_fk FOREIGN KEY (court) REFERENCES cap.courts(id);


--
-- Name: cases cap_cases_jurisdiction_fk; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.cases
    ADD CONSTRAINT cap_cases_jurisdiction_fk FOREIGN KEY (jurisdiction) REFERENCES cap.jurisdictions(id);


--
-- Name: cases cap_cases_reporter_fk; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.cases
    ADD CONSTRAINT cap_cases_reporter_fk FOREIGN KEY (reporter) REFERENCES cap.reporters(id);


--
-- Name: cases cap_cases_volume_fk; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.cases
    ADD CONSTRAINT cap_cases_volume_fk FOREIGN KEY (volume) REFERENCES cap.volumes(barcode);


--
-- Name: citations cap_citations_case_fk; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.citations
    ADD CONSTRAINT cap_citations_case_fk FOREIGN KEY ("case") REFERENCES cap.cases(id);


--
-- Name: opinions cap_opinions_case_fk; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.opinions
    ADD CONSTRAINT cap_opinions_case_fk FOREIGN KEY ("case") REFERENCES cap.cases(id);


--
-- Name: reporters_to_jurisdictions reporters_to_jurisdictions_reporter_fkey; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.reporters_to_jurisdictions
    ADD CONSTRAINT reporters_to_jurisdictions_reporter_fkey FOREIGN KEY (reporter) REFERENCES cap.reporters(id);


--
-- Name: volumes_to_jurisdictions volumes_to_jurisdictions_barcode_fkey; Type: FK CONSTRAINT; Schema: cap; Owner: -
--

ALTER TABLE ONLY cap.volumes_to_jurisdictions
    ADD CONSTRAINT volumes_to_jurisdictions_barcode_fkey FOREIGN KEY (barcode) REFERENCES cap.volumes(barcode);


--
-- Name: citations citations_cites_from_fkey; Type: FK CONSTRAINT; Schema: cap_citations; Owner: -
--

ALTER TABLE ONLY cap_citations.citations
    ADD CONSTRAINT citations_cites_from_fkey FOREIGN KEY (cites_from) REFERENCES cap_citations.metadata(id);


--
-- Name: citations citations_cites_to_fkey; Type: FK CONSTRAINT; Schema: cap_citations; Owner: -
--

ALTER TABLE ONLY cap_citations.citations
    ADD CONSTRAINT citations_cites_to_fkey FOREIGN KEY (cites_to) REFERENCES cap_citations.metadata(id);


--
-- Name: pagerank pagerank_id_fkey; Type: FK CONSTRAINT; Schema: cap_citations; Owner: -
--

ALTER TABLE ONLY cap_citations.pagerank
    ADD CONSTRAINT pagerank_id_fkey FOREIGN KEY (id) REFERENCES cap_citations.metadata(id);


--
-- Name: murrell_title_moves murrell_title_moves_entry_from_fkey; Type: FK CONSTRAINT; Schema: english_reports; Owner: -
--

ALTER TABLE ONLY english_reports.murrell_title_moves
    ADD CONSTRAINT murrell_title_moves_entry_from_fkey FOREIGN KEY (entry_from) REFERENCES english_reports.cases(id);


--
-- Name: murrell_title_moves murrell_title_moves_id_fkey; Type: FK CONSTRAINT; Schema: english_reports; Owner: -
--

ALTER TABLE ONLY english_reports.murrell_title_moves
    ADD CONSTRAINT murrell_title_moves_id_fkey FOREIGN KEY (id) REFERENCES english_reports.cases(id);


--
-- Name: clusters_to_cap clusters_to_cap_cap_case_id_fkey; Type: FK CONSTRAINT; Schema: freelaw; Owner: -
--

ALTER TABLE ONLY freelaw.clusters_to_cap
    ADD CONSTRAINT clusters_to_cap_cap_case_id_fkey FOREIGN KEY (cap_case_id) REFERENCES cap.cases(id);


--
-- Name: cap_jurisdiction_codes cap_jurisdiction_codes_cap_jurisdiction_fkey; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.cap_jurisdiction_codes
    ADD CONSTRAINT cap_jurisdiction_codes_cap_jurisdiction_fkey FOREIGN KEY (cap_jurisdiction) REFERENCES cap.jurisdictions(id);


--
-- Name: code_reporter code_reporter_court_cap_id_fk; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.code_reporter
    ADD CONSTRAINT code_reporter_court_cap_id_fk FOREIGN KEY (court_cap_id) REFERENCES cap.courts(id);


--
-- Name: reporters_diffvols fk_reporters_diffvols_reporter_standard; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.reporters_diffvols
    ADD CONSTRAINT fk_reporters_diffvols_reporter_standard FOREIGN KEY (reporter_standard) REFERENCES legalhist.reporters(reporter_standard);


--
-- Name: whitelist fk_whitelist_fallback_standard; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.whitelist
    ADD CONSTRAINT fk_whitelist_fallback_standard FOREIGN KEY (fallback_standard) REFERENCES legalhist.reporters(reporter_standard);


--
-- Name: whitelist fk_whitelist_reporter_standard; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.whitelist
    ADD CONSTRAINT fk_whitelist_reporter_standard FOREIGN KEY (reporter_standard) REFERENCES legalhist.reporters(reporter_standard);


--
-- Name: whitelist_state_readings fk_whitelist_state_readings_found; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.whitelist_state_readings
    ADD CONSTRAINT fk_whitelist_state_readings_found FOREIGN KEY (reporter_found) REFERENCES legalhist.whitelist(reporter_found) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: whitelist_state_readings fk_whitelist_state_readings_standard; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.whitelist_state_readings
    ADD CONSTRAINT fk_whitelist_state_readings_standard FOREIGN KEY (reporter_standard) REFERENCES legalhist.reporters(reporter_standard) ON UPDATE CASCADE;


--
-- Name: reporters_abbreviations reporters_abbreviations_reporter_standard_fk; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.reporters_abbreviations
    ADD CONSTRAINT reporters_abbreviations_reporter_standard_fk FOREIGN KEY (reporter_standard) REFERENCES legalhist.reporters(reporter_standard);


--
-- Name: stub_case_metadata stub_case_metadata_cite_fkey; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.stub_case_metadata
    ADD CONSTRAINT stub_case_metadata_cite_fkey FOREIGN KEY (cite) REFERENCES legalhist.stub_cases(cite) ON UPDATE CASCADE;


--
-- Name: stub_cases stub_cases_reporter_standard_fkey; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.stub_cases
    ADD CONSTRAINT stub_cases_reporter_standard_fkey FOREIGN KEY (reporter_standard) REFERENCES legalhist.reporters(reporter_standard);


--
-- Name: textbooks_vols textbooks_psmid_fkey; Type: FK CONSTRAINT; Schema: legalhist; Owner: -
--

ALTER TABLE ONLY legalhist.textbooks_vols
    ADD CONSTRAINT textbooks_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml.volumes(psmid);


--
-- Name: duplicate_copies duplicate_copies_kept_bibliographicid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.duplicate_copies
    ADD CONSTRAINT duplicate_copies_kept_bibliographicid_fkey FOREIGN KEY (kept_bibliographicid) REFERENCES moml.editions(bibliographicid);


--
-- Name: duplicate_copies duplicate_copies_kept_psmid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.duplicate_copies
    ADD CONSTRAINT duplicate_copies_kept_psmid_fkey FOREIGN KEY (kept_psmid) REFERENCES moml.volumes(psmid);


--
-- Name: edition_loc_subjects edition_loc_subjects_bibliographicid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.edition_loc_subjects
    ADD CONSTRAINT edition_loc_subjects_bibliographicid_fkey FOREIGN KEY (bibliographicid) REFERENCES moml.editions(bibliographicid);


--
-- Name: edition_subjects edition_subjects_bibliographicid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.edition_subjects
    ADD CONSTRAINT edition_subjects_bibliographicid_fkey FOREIGN KEY (bibliographicid) REFERENCES moml.editions(bibliographicid);


--
-- Name: editions editions_copy_of_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.editions
    ADD CONSTRAINT editions_copy_of_fkey FOREIGN KEY (copy_of) REFERENCES moml.editions(bibliographicid);


--
-- Name: editions editions_work_id_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.editions
    ADD CONSTRAINT editions_work_id_fkey FOREIGN KEY (work_id) REFERENCES moml.works(work_id);


--
-- Name: hathitrust_volumes hathitrust_volumes_moml_psmid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.hathitrust_volumes
    ADD CONSTRAINT hathitrust_volumes_moml_psmid_fkey FOREIGN KEY (moml_psmid) REFERENCES moml.volumes(psmid);


--
-- Name: hathitrust_volumes hathitrust_volumes_psmid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.hathitrust_volumes
    ADD CONSTRAINT hathitrust_volumes_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml.volumes(psmid);


--
-- Name: page_content page_content_pageid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.page_content
    ADD CONSTRAINT page_content_pageid_fkey FOREIGN KEY (pageid, psmid) REFERENCES moml.page(pageid, psmid);


--
-- Name: page_ocrtext page_ocrtext_pageid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.page_ocrtext
    ADD CONSTRAINT page_ocrtext_pageid_fkey FOREIGN KEY (pageid, psmid) REFERENCES moml.page(pageid, psmid);


--
-- Name: page page_psmid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.page
    ADD CONSTRAINT page_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml.volumes(psmid);


--
-- Name: volume_sets volume_sets_psmid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volume_sets
    ADD CONSTRAINT volume_sets_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml.volumes(psmid);


--
-- Name: volume_sets volume_sets_sibling_psmid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volume_sets
    ADD CONSTRAINT volume_sets_sibling_psmid_fkey FOREIGN KEY (sibling_psmid) REFERENCES moml.volumes(psmid);


--
-- Name: volumes volumes_bibliographicid_fkey; Type: FK CONSTRAINT; Schema: moml; Owner: -
--

ALTER TABLE ONLY moml.volumes
    ADD CONSTRAINT volumes_bibliographicid_fkey FOREIGN KEY (bibliographicid) REFERENCES moml.editions(bibliographicid);


--
-- Name: book_citation book_citation_psmid_fkey; Type: FK CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.book_citation
    ADD CONSTRAINT book_citation_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml_archive.book_info(psmid);


--
-- Name: book_locsubjecthead book_locsubjecthead_psmid_fkey; Type: FK CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.book_locsubjecthead
    ADD CONSTRAINT book_locsubjecthead_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml_archive.book_info(psmid);


--
-- Name: book_subject book_subject_psmid_fkey; Type: FK CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.book_subject
    ADD CONSTRAINT book_subject_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml_archive.book_info(psmid);


--
-- Name: book_volumeset book_volumeset_psmid_fkey; Type: FK CONSTRAINT; Schema: moml_archive; Owner: -
--

ALTER TABLE ONLY moml_archive.book_volumeset
    ADD CONSTRAINT book_volumeset_psmid_fkey FOREIGN KEY (psmid) REFERENCES moml_archive.book_info(psmid);


--
-- Name: citation_links citation_links_cap_case_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citation_links
    ADD CONSTRAINT citation_links_cap_case_id_fkey FOREIGN KEY (cap_case_id) REFERENCES cap.cases(id);


--
-- Name: citation_links citation_links_citation_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citation_links
    ADD CONSTRAINT citation_links_citation_id_fkey FOREIGN KEY (citation_id) REFERENCES moml_citations.citations_unlinked(id);


--
-- Name: citation_links citation_links_code_reporter_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citation_links
    ADD CONSTRAINT citation_links_code_reporter_id_fkey FOREIGN KEY (code_reporter_id) REFERENCES legalhist.code_reporter(id);


--
-- Name: citation_links citation_links_er_case_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.citation_links
    ADD CONSTRAINT citation_links_er_case_id_fkey FOREIGN KEY (er_case_id) REFERENCES english_reports.cases(id);


--
-- Name: llm_links llm_links_cap_case_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_links
    ADD CONSTRAINT llm_links_cap_case_id_fkey FOREIGN KEY (cap_case_id) REFERENCES cap.cases(id);


--
-- Name: llm_links llm_links_code_reporter_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_links
    ADD CONSTRAINT llm_links_code_reporter_id_fkey FOREIGN KEY (code_reporter_id) REFERENCES legalhist.code_reporter(id);


--
-- Name: llm_links llm_links_er_case_id_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_links
    ADD CONSTRAINT llm_links_er_case_id_fkey FOREIGN KEY (er_case_id) REFERENCES english_reports.cases(id);


--
-- Name: llm_links llm_links_page_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_links
    ADD CONSTRAINT llm_links_page_fkey FOREIGN KEY (psmid, pageid) REFERENCES moml_citations.llm_pages(psmid, pageid) ON DELETE CASCADE;


--
-- Name: llm_links llm_links_stub_cite_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_links
    ADD CONSTRAINT llm_links_stub_cite_fkey FOREIGN KEY (stub_cite) REFERENCES legalhist.stub_cases(cite) ON UPDATE CASCADE;


--
-- Name: llm_pages llm_pages_page_fkey; Type: FK CONSTRAINT; Schema: moml_citations; Owner: -
--

ALTER TABLE ONLY moml_citations.llm_pages
    ADD CONSTRAINT llm_pages_page_fkey FOREIGN KEY (pageid, psmid) REFERENCES moml.page(pageid, psmid);


--
-- Name: citation_links citation_links_cap_case_id_fkey; Type: FK CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citation_links
    ADD CONSTRAINT citation_links_cap_case_id_fkey FOREIGN KEY (cap_case_id) REFERENCES cap.cases(id);


--
-- Name: citation_links citation_links_citation_id_fkey; Type: FK CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citation_links
    ADD CONSTRAINT citation_links_citation_id_fkey FOREIGN KEY (citation_id) REFERENCES opinion_citations.citations_unlinked(id);


--
-- Name: citation_links citation_links_code_reporter_id_fkey; Type: FK CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citation_links
    ADD CONSTRAINT citation_links_code_reporter_id_fkey FOREIGN KEY (code_reporter_id) REFERENCES legalhist.code_reporter(id);


--
-- Name: citation_links citation_links_er_case_id_fkey; Type: FK CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citation_links
    ADD CONSTRAINT citation_links_er_case_id_fkey FOREIGN KEY (er_case_id) REFERENCES english_reports.cases(id);


--
-- Name: citations_unlinked citations_unlinked_cap_case_fkey; Type: FK CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citations_unlinked
    ADD CONSTRAINT citations_unlinked_cap_case_fkey FOREIGN KEY (cap_case) REFERENCES cap.cases(id);


--
-- Name: citations_unlinked citations_unlinked_cap_opinion_fkey; Type: FK CONSTRAINT; Schema: opinion_citations; Owner: -
--

ALTER TABLE ONLY opinion_citations.citations_unlinked
    ADD CONSTRAINT citations_unlinked_cap_opinion_fkey FOREIGN KEY (cap_opinion) REFERENCES cap.opinions(id);


--
-- PostgreSQL database dump complete
--

\unrestrict dbmate


--
-- Dbmate schema migrations
--

INSERT INTO sys_admin.migrations_dbmate (version) VALUES
    ('0005'),
    ('0006'),
    ('0007'),
    ('0008'),
    ('0015'),
    ('0031'),
    ('0051'),
    ('0052'),
    ('20250227185605'),
    ('20260211115029'),
    ('20260220221029'),
    ('20260304120000'),
    ('20260310120000'),
    ('20260310190222'),
    ('20260310191741'),
    ('20260310193513'),
    ('20260310213126'),
    ('20260311001814'),
    ('20260312155141'),
    ('20260312181004'),
    ('20260313120000'),
    ('20260325003434'),
    ('20260325004157'),
    ('20260521114705'),
    ('20260521131903'),
    ('20260522151323'),
    ('20260522152000'),
    ('20260522170000'),
    ('20260522170100'),
    ('20260522170200'),
    ('20260522170300'),
    ('20260609115030'),
    ('20260609133000'),
    ('20260610120000'),
    ('20260610130000'),
    ('20260610140000'),
    ('20260611182350'),
    ('20260612205502'),
    ('20260727212625'),
    ('20260728162040'),
    ('20260728174121'),
    ('20260729133619'),
    ('20260729191037'),
    ('20260729212710'),
    ('20260904202221'),
    ('20260905120000'),
    ('20260905120100'),
    ('20260905120200'),
    ('20260905120300'),
    ('20260905120400'),
    ('20260905120500'),
    ('20260905120600'),
    ('20260906120000'),
    ('20260906120100'),
    ('20260906120200'),
    ('20260906120300'),
    ('20260906130000'),
    ('20260906140000'),
    ('20260906140100'),
    ('20260907120000'),
    ('20260907130000'),
    ('20260918120000'),
    ('20260918130000'),
    ('20260925120000'),
    ('20260925140000'),
    ('20260925140100'),
    ('20260925140200'),
    ('20260925150000'),
    ('20260925160000'),
    ('20260925170000'),
    ('20260925180000'),
    ('20260926120000'),
    ('20260926130000'),
    ('20260926130100'),
    ('20260926130200'),
    ('20261020120000'),
    ('20261020120100'),
    ('20261021120000'),
    ('20261021130000'),
    ('20261021140000'),
    ('20261023120000'),
    ('20261023150000'),
    ('20261023180000'),
    ('20261023200000'),
    ('20261023210000'),
    ('20261106193524'),
    ('20261106201422'),
    ('20261117203658'),
    ('20261118164617'),
    ('20261120020229'),
    ('20261120163920'),
    ('20261120214024'),
    ('20261122190321'),
    ('20261201014306'),
    ('20261201020808'),
    ('20261201023152'),
    ('20261201023744'),
    ('20261201024043'),
    ('20261201045402'),
    ('20261201045403'),
    ('20261201045404'),
    ('20261201110535'),
    ('20261218163124'),
    ('20261218163834'),
    ('20261218164356'),
    ('20261218180914'),
    ('20261218182034'),
    ('20261218185113'),
    ('20261218191033'),
    ('20261218191035'),
    ('20261219161311'),
    ('20261219161325'),
    ('20261219163738'),
    ('20261219163931'),
    ('20261219212451');
