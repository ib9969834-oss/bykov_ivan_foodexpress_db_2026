-- Учебный пароль из FOOD-109 используется только при создании роли.
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_roles
        WHERE rolname = 'inspector'
    ) THEN
        CREATE ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    END IF;
END
$$;

GRANT ALL ON SCHEMA bykov_food TO inspector;
GRANT USAGE ON SCHEMA exts, information_schema, pg_catalog TO inspector;
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA bykov_food FROM inspector;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA bykov_food TO inspector;
GRANT ALL ON ALL SEQUENCES IN SCHEMA bykov_food TO inspector;
GRANT EXECUTE ON ALL ROUTINES IN SCHEMA bykov_food TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;

COMMIT;
