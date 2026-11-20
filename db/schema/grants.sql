-- Запуск psql: пароль из FOOD-109 передаётся переменной inspector_password.
SELECT 'CREATE ROLE inspector LOGIN' WHERE NOT EXISTS (
 SELECT 1 FROM pg_roles WHERE rolname='inspector') \gexec
ALTER ROLE inspector PASSWORD :'inspector_password';
GRANT ALL ON SCHEMA bykov_food TO inspector;
GRANT USAGE ON SCHEMA exts,information_schema,pg_catalog TO inspector;
GRANT ALL ON ALL TABLES IN SCHEMA bykov_food TO inspector;
GRANT ALL ON ALL SEQUENCES IN SCHEMA bykov_food TO inspector;
GRANT EXECUTE ON ALL ROUTINES IN SCHEMA bykov_food TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;
