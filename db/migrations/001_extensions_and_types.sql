-- 001_extensions_and_types.sql
-- GorevAkis — Eklentiler ve Dusuk Yetkili Uygulama Rolu (IOG-02, IOG-04, R4)

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Dusuk yetkili uygulama DB rolu: NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'gorevakis_app') THEN
        CREATE ROLE gorevakis_app
            NOLOGIN
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE
            NOINHERIT
            NOBYPASSRLS;
    ELSE
        ALTER ROLE gorevakis_app
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE
            NOBYPASSRLS;
    END IF;
END
$$;

GRANT USAGE ON SCHEMA public TO gorevakis_app;
