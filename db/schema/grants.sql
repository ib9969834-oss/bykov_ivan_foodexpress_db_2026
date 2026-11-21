-- Учебный пароль задан контрактом FOOD-109.
BEGIN;
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='inspector') THEN
  CREATE ROLE inspector LOGIN;
 END IF;
END $$;
ALTER ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
GRANT ALL ON SCHEMA bykov_food TO inspector;
GRANT USAGE ON SCHEMA exts,information_schema,pg_catalog TO inspector;
GRANT ALL ON ALL TABLES IN SCHEMA bykov_food TO inspector;
GRANT ALL ON ALL SEQUENCES IN SCHEMA bykov_food TO inspector;
GRANT EXECUTE ON ALL ROUTINES IN SCHEMA bykov_food TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;
COMMIT;
