# Протокол проверки FoodExpress

20.11.2026, PostgreSQL 17.11, 127.0.0.1:55432. Проверки выполнялись отдельным подключением inspector (кроме создания баз, установки SQL, dump и restore владельцем food_owner).

## Окончательный прогон

Исходные SQL выполнены по номерам на пустой базе foodexpress_build_20261120205704, затем grants.sql. Из неё создан pg_dump -Fc -n bykov_food. Архив восстановлен с pg_restore --exit-on-error в новую базу foodexpress_restore_20261120205704, где заранее подготовлены exts и uuid-ossp. grants.sql применён повторно. В обеих базах успешно выполнены шесть наборов SQL ниже. Итог сценария: FINAL_PIPELINE_OK.

SHA-256 db/foodexpress_bykov.backup: F72DF26FE558994A9DDAC3AF338728A32D864AA262C5C48B9EB2DE612A646A94.

## Создание inspector с нуля — 21.11.2026

Создан новый временный экземпляр PostgreSQL 17.11 с отдельным каталогом данных и listen_addresses=127.0.0.1, port=55433. Рабочий экземпляр на 55432 и его роль inspector не изменялись. Перед восстановлением выполнено SELECT count(*) FROM pg_roles WHERE rolname='inspector': факт 0, ожидание 0 — OK.

Проверенный порядок развёртывания на чистом экземпляре:

1. Создать пустую базу foodexpress_clean и подготовить exts/uuid-ossp.
2. Выполнить pg_restore --exit-on-error --no-owner --no-privileges -d foodexpress_clean db/foodexpress_bykov.backup. Факт: код 0. Параметры отключают перенос владельца и ACL из архива: inspector ещё отсутствует, права будут выданы следующим шагом. Это существенно для восстановления до создания роли.
3. Выполнить неизменённый db/schema/grants.sql администратором без переменных psql. Факт: COMMIT, код 0; отсутствующая роль создана.
4. Повторить grants.sql. Факт: COMMIT, код 0, ошибок существующей роли нет.
5. Подключиться отдельным соединением как inspector с учебным паролем FOOD-109 и выполнить проверки.

После создания SELECT rolname,rolcanlogin,rolsuper FROM pg_roles WHERE rolname='inspector' вернул inspector, true, false. Пароль проверен фактическим SCRAM-подключением, не SET ROLE. Под inspector успешно выполнены приведённые ниже наборы test_generator, test_operations, test_final и protocol. Маркеры: GENERATOR_TESTS_OK, OPERATIONS_OK, GUARDS_RIGHTS_OK, FINANCE_OK, FINAL_CHECKS_OK. G.1 вернул USAGE=true и CREATE=true; проверены права таблиц, EXECUTE функций/процедур, USAGE exts и чтение каталогов. Генератор, очистка, add_product, rating_change, courier_salary, get_statistic и how_much_money работают после восстановления. I.3 вернул 50 заказов.

Итог: NEW_INSPECTOR_OK. Ветка CREATE ROLE и повторная настройка теперь обе проверены фактически. Временный экземпляр после тестирования остановлен: server stopped. SQL проекта и backup не изменены; SHA-256 архива прежний. Первый служебный запуск задержался на ожидании процесса pg_ctl; тестовый экземпляр остановлен, способ запуска исправлен вне репозитория и весь тест повторён в новом кластере. Первый запуск не считается успешным.

## Автономная настройка inspector — 21.11.2026

Изменён только grants.sql: вместо переменной inspector_password и метакоманды gexec используются SQL-блок DO, ALTER ROLE LOGIN PASSWORD и GRANT в одной транзакции. Пароль взят из FOOD-109. Файлы 01–07 не изменены: пять отложенных триггеров проверяют межтабличную целостность, три проверки агрегатов обеспечивают согласованные BR-9.6/9.7 и BR-8.7.

Создана новая база foodexpress_grants_20261121180928 в отдельном кластере FOOD на 127.0.0.1:55432. Подготовлены exts/uuid-ossp, существующий финальный backup восстановлен с pg_restore --exit-on-error (код 0). Новый grants.sql выполнен дважды без передачи inspector_password: оба запуска завершились COMMIT, код 0. В кластере inspector уже существовал, поэтому фактически проверена ветка настройки существующей роли и повторное выполнение; ветка первоначального CREATE ROLE в этом прогоне не выполнялась.

Через новое парольное подключение inspector выполнены прежние SQL-наборы test_generator, test_operations, test_final и protocol. Получены GENERATOR_TESTS_OK, OPERATIONS_OK, GUARDS_RIGHTS_OK, FINANCE_OK, FINAL_CHECKS_OK. Проверены генерация и очистка, добавление блюда и ошибки, изменения рейтингов, зарплата и повторный вызов, статистика, финансовое представление, чтение каталогов, EXECUTE routines и права таблиц. Исправленный G.1 вернул true/true; I.3 после очистки и генерации вернул 50 заказов. Все эти результаты получены после восстановления архива, а не только на основной базе.

Итог локального сценария: GRANTS_RESTORE_OK. Backup не изменён: права на объекты остались прежними, роли и их пароли не входят в архив отдельной схемы. SHA-256 остаётся F72DF26FE558994A9DDAC3AF338728A32D864AA262C5C48B9EB2DE612A646A94. Обновлены только настройка прав и её документация; предыдущие сведения об использовании переменной относятся к историческим прогонам старой версии grants.sql.

## Заключительный аудит 21.11.2026

После перерыва Git был чистым, четыре коммита реализации присутствовали. Незавершёнными оставались дополнительный подсчёт BASE TABLE и независимая сверка схемы архива с текущими SQL. Первое подключение получило Connection refused: остановленный изолированный кластер FOOD запущен повторно, старый кластер не затрагивался.

Под inspector в восстановленной базе выполнено:

```sql
SELECT table_type, count(*)
FROM information_schema.tables
WHERE table_schema = 'bykov_food'
GROUP BY table_type ORDER BY table_type;

SELECT count(*) AS base_tables
FROM information_schema.tables
WHERE table_schema = 'bykov_food' AND table_type = 'BASE TABLE';
```

Ожидание: 12 базовых таблиц и одно представление; отдельный подсчёт — 12. Факт: BASE TABLE=12, VIEW=1, base_tables=12. OK. Причина расхождений B.3/G.3 подтверждена; оригинальные запросы и templates/tests.md не изменены.

Все текущие db/schema/*.sql заново выполнены в новой отдельной базе по порядку, включая grants.sql. pg_dump --schema-only -n bykov_food сравнен с pg_restore --schema-only текущего backup. Исключены только комментарии, пустые строки и случайные служебные команды restrict/unrestrict. Сравнение остальных строк точное: SCHEMA_MATCH=True. SHA-256 backup совпал с приведённым выше. Схема, процедуры, функции, триггеры и права архива соответствуют исходникам. Данные архива проверялись предыдущим восстановлением; в этом аудите файл не изменялся.

Просмотрены все восемь сдаваемых SQL-файлов и объяснения. Новых подтверждённых функциональных ошибок не найдено. Защита агрегатов проверяет BR-9.6/9.7 и BR-8.7, не изменяет данные сама и не добавляет нового процесса. Основания остальных вспомогательных триггеров: межтабличные правила и согласованная историческая цена. Повторно изучены журналы штатных операций после установки защиты; новых прогонов этих операций в данном аудите не заявляется.

Исправления только в документации: устаревший заголовок constraints.md и явное обоснование ограничений unit_price. Состав сдачи — 8 SQL, constraints.md, tests.md, один обязательный backup; прочие отслеживаемые материалы унаследованы от преподавателя. Временные кластеры, журналы, вспомогательные PowerShell и пароль владельца находятся вне репозитория. В проверенных сдаваемых текстах приватные ключи, токены и локальные пароли не обнаружены; тестовые MD5 в backup предусмотрены FOOD-102.

Полный перечень конструкций, изученных на занятиях, не предоставлен, поэтому совпадение с ним не подтверждается. Применение CTE, массивов, агрегатов, PL/pgSQL, триггеров и LAG обосновано в constraints.md. Полные сканы в отложенной проверке целостности остаются ограничением производительности, а не основанием переписывать прошедшую учебные проверки реализацию.

## A–I: 54 пункта

52 пункта подтверждены, включая E.1–E.4 с заполненными параметрами/адаптацией синтаксиса. В двух пунктах B.3 и G.3 буквальное ожидание шаблона расходится с результатом: запрос учитывает представление. Они не отмечены OK. Невыполненных пунктов по назначению проверки нет; буквальный CALL E.1 с подзапросами не исполнялся в окончательном прогоне, поскольку PostgreSQL его не допускает.

| Пункты | Ожидание и фактический результат | Вердикт |
|---|---|---|
| A.1 | Восстановление без ошибок, exit 0, затем повтор всех наборов | OK |
| A.2 | current_user=inspector | OK |
| B.1–B.2 | bykov_food; uuid-ossp в exts | OK |
| B.3 | Ожидались 12 таблиц; запрос вернул 13 объектов: 12 таблиц и how_much_money | Расхождение шаблона |
| B.4 | Не-UUID столбцов с суффиксом _id нет | OK |
| B.5 | 8 enum с точными значениями BR | OK |
| B.6 | 16 FK, все связи ERD присутствуют | OK |
| B.7 | 5 проверенных паролей: 32 hex-символа | OK |
| C.1–C.2 | Очистка и генерация без ошибок | OK |
| C.3 | client/courier/category/restaurant: по 10; address/product/order/review/payment: по 50 | OK |
| C.4 | 10 ресторанных адресов, 50 всего | OK |
| C.5–C.6 | Запросы пустых строк и запрещённых NULL вернули 0 | OK |
| C.7 | В восстановленной базе 8 активных курьеров, требуется минимум 1 | OK |
| C.8 | Выплаты равны сумме комиссий × coefficient_used; дополнительно проверены все 60 выплат | OK |
| C.9 | 10 последовательных вызовов без очистки выполнены; 110 ресторанов после исходного набора | OK |
| D.1 | Все 7 проверок orphan: 0 | OK |
| D.2–D.7 | Нарушения сумм, комиссии, дат, адресов, ресторанов: 0 | OK |
| D.8 | Нет повторных успешных оплат; дополнительный тест проверил наличие успешной у каждого заказа | OK |
| D.9 | Суммы платежей совпадают с total_amount | OK |
| D.10–D.11 | Дубликатов связей нет | OK |
| D.12–D.13 | Нарушений графика ресторана и дат курьера нет | OK |
| D.14 | Все 20 строк выборки совпали с AVG; отдельные тесты изменения рейтингов прошли | OK |
| E.1 | UUID получены в переменные DO, вызов с p_rating=4.5 добавил одну строку с rating=NULL по согласованному решению | OK, адаптация |
| E.2 | Несуществующий ресторан: 23503, запись не появилась | OK |
| E.3–E.4 | Отзывы взяты для согласованных заказов, вставка/удаление пересчитали рейтинг | OK, заполненные параметры |
| E.5 | 110 строк для 110 ресторанов после C.9, login вместо ФИО; после G.5 — 10 строк | OK |
| E.6–E.7 | Зарплаты и повторный вызов проверены также на 14 граничных сценариях | OK |
| F.1 | Точные 8 имён колонок: text, затем 7 numeric | OK |
| F.2 | Ряд июнь–ноябрь без пропусков в восстановленном прогоне | OK |
| F.3 | Специальный набор январь/март включает нулевой февраль | OK |
| F.4 | Комиссия, разница и прибыль проверены; первая prev_commission=NULL | OK |
| G.1 | Исправленный запрос: USAGE=true, CREATE=true | OK |
| G.2 | Все права на 12 таблиц; дополнительно проверены EXECUTE всех routines и USAGE exts | OK |
| G.3 | information_schema.tables возвращает 13 из-за представления | Расхождение шаблона |
| G.4 | pg_tables возвращает 12 | OK |
| G.5 | Все вызовы выполнены под inspector без permission denied | OK |
| H.1 | Два SubPlan, 0.119 ms в восстановленной базе | OK |
| H.2 | JOIN и агрегация, 0.045 ms | OK |
| H.3 | Function Scan 0.993 ms; отдельно раскрыт SQL функции: один скан order, без LATERAL/окон, 0.607 ms | OK |
| I.1–I.2 | Все 12 таблиц пусты; повторная очистка без ошибки | OK |
| I.3 | После повторной генерации 50 заказов | OK |

## Дополнительные проверки

- 14 отрицательных проверок схемы: ожидаемые SQLSTATE 23502/23503/23505/23514 получены; итог SCHEMA_TESTS_OK.
- 5 переходов статуса оплаты, включая несколько попыток и удаление успешной/всех попыток: OK.
- Историческая цена: product.price изменена с 1000 до 2000, unit_price и order_amount остались 1000, total_amount и платежи — 1100: OK.
- Генератор: точные количества, 60 выплат, суммы всех заказов, повторный вызов (100 заказов/120 выплат), value=1 (5 заказов), отклонение 0/-1/NULL, двойная очистка и повторная генерация: GENERATOR_TESTS_OK.
- FOOD-104: успешное добавление с p_rating=4.5 сохраняет NULL; четыре отрицательных сценария — ресторан, категория, цена, обязательное имя — откатили вставку. В NOTICE осталась прежняя надпись «5 failures», фактически в окончательном тесте четыре, что видно в SQL.
- FOOD-105: 3/4/5 → 4; удаление 3 → 4.5; UPDATE рейтинга → 4; перенос entity_id обновил оба блюда; перенос entity_type на ресторан и заказ пересчитал старую сущность; удаление последнего дало NULL; рейтинга заказа в модели нет. Семь переходов и проверка структуры: OK.
- FOOD-107: 0/150/151/250/251/500/501 доставок × работающий/уволенный = 14 сценариев. coefficient_used=0.3; зарплата=число доставок×100×0.3; коэффициент работающего на следующий месяц 0.1/0.2/0.3/0.5, уволенного остаётся 0.3. Повторный вызов сохранил коэффициент выплаты и сумму, дубликатов нет.
- Защита агрегатов: три некорректных UPDATE рейтингов/статуса оплаты отклонены с 23514. Обычные триггеры пересчёта работают, рекурсии в выполненных сценариях нет.
- Проверены права таблиц, routines, схем и наличие ненулевого рейтинга для E.3; FINAL_CHECKS_OK.

## Исправления и пределы проверки

Исправлены возможность некорректного прямого изменения агрегатов, сохранение рейтинга нового блюда без отзывов, случайное отсутствие кандидата E.3. Ранее исправлено имя внешней ссылки транзакции для B.4. Синтаксическая ошибка CASE была в тесте, не в реализации; повторный запуск прошёл. Ошибка экранирования пробной команды устранена запуском SQL из файла.

Нагрузочное и многосессионное конкурентное тестирование не выполнялись. Статистические свойства случайного выбора при равенстве не измерялись. Формальное расхождение B.3/G.3 и синтаксическая адаптация E.1 требуют учитывать пояснения, а не утверждать буквальные 54/54. Агрегаты являются предусмотренной контрактами контролируемой денормализацией; утверждение о строгой 3НФ всех хранимых вычисляемых колонок не делается.

## Выполненный SQL

Ниже приведены точные локальные сценарии окончательного прогона. Исходный templates/tests.md не изменён. PostgreSQL выводит результаты исходного протокола; дополнительные сценарии используют RAISE EXCEPTION при несовпадении. Проверки схемы, операций и границ откатывают свои данные.

### protocol

```sql
\set ON_ERROR_STOP on
SET search_path=bykov_food,exts;
\echo TEST A.2
SET ROLE inspector;
SET search_path TO bykov_food, exts;
SELECT current_user;

\echo TEST B.1
SELECT schema_name FROM information_schema.schemata
WHERE schema_name LIKE '%_food';

\echo TEST B.2
SELECT extname, extnamespace::regnamespace AS schema
FROM pg_extension WHERE extname = 'uuid-ossp';

\echo TEST B.3
SELECT table_name FROM information_schema.tables
WHERE table_schema = 'bykov_food'
ORDER BY table_name;

\echo TEST B.4
SELECT table_name, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'bykov_food'
  AND column_name LIKE '%_id'
  AND data_type != 'uuid';

\echo TEST B.5
SELECT t.typname, array_agg(e.enumlabel ORDER BY e.enumsortorder) AS values
FROM pg_type t
JOIN pg_enum e ON t.oid = e.enumtypid
JOIN pg_namespace n ON n.oid = t.typnamespace
WHERE n.nspname = 'bykov_food'
GROUP BY t.typname
ORDER BY t.typname;

\echo TEST B.6
SELECT conname, conrelid::regclass AS tbl, confrelid::regclass AS ref
FROM pg_constraint
WHERE contype = 'f'
  AND connamespace = 'bykov_food'::regnamespace
ORDER BY tbl, conname;

\echo TEST B.7
SELECT length(password) AS len, password
FROM client LIMIT 5;

\echo TEST C.1
CALL erase_test_data();

\echo TEST C.2
CALL insert_test_data(10);

\echo TEST C.3
SELECT 'client' AS tbl, count(*) FROM client
UNION ALL SELECT 'courier', count(*) FROM courier
UNION ALL SELECT 'product_category', count(*) FROM product_category
UNION ALL SELECT 'restaurant', count(*) FROM restaurant
UNION ALL SELECT 'address', count(*) FROM address
UNION ALL SELECT 'product', count(*) FROM product
UNION ALL SELECT 'order', count(*) FROM "order"
UNION ALL SELECT 'review', count(*) FROM review
UNION ALL SELECT 'payment', count(*) FROM payment
ORDER BY tbl;

\echo TEST C.4
SELECT 'restaurant addresses' AS cat, count(*) FROM restaurant WHERE address_id IS NOT NULL
UNION ALL
SELECT 'total addresses', count(*) FROM address;

\echo TEST C.5
SELECT count(*) FROM client WHERE login = '' OR password = '' OR phone_number = '';
-- и аналогично для других varchar-полей с NOT NULL

\echo TEST C.6
SELECT count(*) FROM "order" WHERE client_id IS NULL OR restaurant_id IS NULL
  OR courier_id IS NULL OR address_id IS NULL OR total_amount IS NULL;
-- и аналогично для других NOT NULL полей

\echo TEST C.7
SELECT count(*) FROM courier WHERE status != 'уволен';

\echo TEST C.8
SELECT cp.year, cp.month, cp.courier_id, cp.amount, cp.coefficient_used,
       round(coalesce((
           SELECT sum(o.commission)
           FROM "order" o
           WHERE o.courier_id = cp.courier_id
             AND o.status = 'доставлен'
             AND extract(year  from o.order_timestamp) = cp.year
             AND extract(month from o.order_timestamp) = cp.month
       ), 0) * cp.coefficient_used, 2) AS expected_amount
FROM courier_pay cp
LIMIT 20;

\echo TEST C.9
DO $$
BEGIN
    FOR i IN 1..10 LOOP
        CALL insert_test_data(10);
    END LOOP;
END $$;

\echo TEST D.1
SELECT 'order_structure → order' AS fk, count(*) AS orphans
FROM order_structure os
LEFT JOIN "order" o ON os.order_id = o.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'order_structure → product', count(*)
FROM order_structure os
LEFT JOIN product p ON os.product_id = p.product_id
WHERE p.product_id IS NULL
UNION ALL
SELECT 'payment → order', count(*)
FROM payment pmt
LEFT JOIN "order" o ON pmt.order_id = o.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'review → order', count(*)
FROM review r
LEFT JOIN "order" o ON r.order_id = o.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'courier_pay → courier', count(*)
FROM courier_pay cp
LEFT JOIN courier c ON cp.courier_id = c.courier_id
WHERE c.courier_id IS NULL
UNION ALL
SELECT 'client_address → client', count(*)
FROM client_address ca
LEFT JOIN client c ON ca.client_id = c.client_id
WHERE c.client_id IS NULL
UNION ALL
SELECT 'client_address → address', count(*)
FROM client_address ca
LEFT JOIN address a ON ca.address_id = a.address_id
WHERE a.address_id IS NULL;

\echo TEST D.2
SELECT count(*) FROM "order" WHERE total_amount < 1000;

\echo TEST D.3
SELECT count(*) FROM "order" WHERE round(order_amount * 0.10, 2) != commission;

\echo TEST D.4
SELECT count(*) FROM "order"
WHERE round(order_amount + commission, 2) != total_amount;

\echo TEST D.5
SELECT count(*) FROM "order"
WHERE delivery_timestamp IS NOT NULL AND delivery_timestamp < order_timestamp;

\echo TEST D.6
SELECT count(*) FROM "order" o
LEFT JOIN client_address ca
  ON ca.client_id = o.client_id AND ca.address_id = o.address_id
WHERE ca.client_id IS NULL;

\echo TEST D.7
SELECT count(DISTINCT os.order_id)
FROM order_structure os
JOIN "order" o ON os.order_id = o.order_id
JOIN product p ON os.product_id = p.product_id
WHERE p.restaurant_id != o.restaurant_id;

\echo TEST D.8
SELECT order_id, count(*) AS cnt
FROM payment
WHERE status = 'успех'
GROUP BY order_id
HAVING count(*) != 1;

\echo TEST D.9
SELECT count(*) FROM payment p
JOIN "order" o ON p.order_id = o.order_id
WHERE p.amount != o.total_amount;

\echo TEST D.10
SELECT client_id, address_id, count(*)
FROM client_address
GROUP BY client_id, address_id
HAVING count(*) > 1;

\echo TEST D.11
SELECT order_id, product_id, count(*)
FROM order_structure
GROUP BY order_id, product_id
HAVING count(*) > 1;

\echo TEST D.12
SELECT count(*) FROM restaurant WHERE work_end <= work_start;

\echo TEST D.13
SELECT count(*) FROM courier
WHERE dismissal_date IS NOT NULL AND dismissal_date < hire_date;

\echo TEST D.14
-- product.rating = AVG(review.rating) по отзывам на блюдо
SELECT p.product_id, p.rating,
       (SELECT round(avg(r.rating), 2) FROM review r
        WHERE r.entity_type = 'блюдо' AND r.entity_id = p.product_id) AS expected
FROM product p
WHERE p.rating IS NOT NULL
LIMIT 20;

\echo TEST E.5
SELECT * FROM get_statistic();

\echo TEST E.6
-- До
SELECT courier_id, coefficient FROM courier ORDER BY courier_id;

CALL courier_salary();

-- После
SELECT courier_id, coefficient FROM courier ORDER BY courier_id;
SELECT year, month, courier_id, amount, coefficient_used
FROM courier_pay
ORDER BY year DESC, month DESC, courier_id
LIMIT 20;

\echo TEST E.7
CALL courier_salary();
SELECT count(*) FROM courier_pay
WHERE year = extract(year from current_date)
  AND month = extract(month from current_date);

\echo TEST F.1
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'bykov_food'
  AND table_name = 'how_much_money'
ORDER BY ordinal_position;

\echo TEST F.2
SELECT * FROM how_much_money ORDER BY year_month;

\echo TEST F.3
SELECT year_month FROM how_much_money
WHERE sum_no_commission = 0 OR sum_no_commission IS NULL;

\echo TEST F.4
SELECT year_month,
       sum_no_commission,
       sum_with_commission,
       commission,
       prev_commission,
       commission_diff,
       courier_pay,
       net_profit
FROM how_much_money
ORDER BY year_month
LIMIT 10;

\echo TEST G.1
SELECT
    nspname AS schema_name,
    has_schema_privilege('inspector', nspname, 'USAGE')  AS usage,
    has_schema_privilege('inspector', nspname, 'CREATE') AS create
FROM pg_namespace
WHERE nspname = 'bykov_food';

\echo TEST G.2
SELECT table_name, string_agg(privilege_type, ', ') AS privs
FROM information_schema.role_table_grants
WHERE grantee = 'inspector' AND table_schema = 'bykov_food'
GROUP BY table_name;

\echo TEST G.3
SET ROLE inspector;
SELECT count(*) FROM information_schema.tables
WHERE table_schema = 'bykov_food';
RESET ROLE;

\echo TEST G.4
SET ROLE inspector;
SELECT count(*) FROM pg_catalog.pg_tables
WHERE schemaname = 'bykov_food';
RESET ROLE;

\echo TEST G.5
SET ROLE inspector;
SET search_path TO bykov_food, exts;

CALL erase_test_data();
CALL insert_test_data(10);
CALL courier_salary();
SELECT * FROM get_statistic();
SELECT * FROM how_much_money LIMIT 5;

RESET ROLE;

\echo TEST H.1
EXPLAIN ANALYZE
SELECT c.courier_id,
       (SELECT count(*) FROM "order" o WHERE o.courier_id = c.courier_id AND o.status = 'доставлен') AS cnt,
       (SELECT coalesce(sum(commission), 0) FROM "order" o WHERE o.courier_id = c.courier_id AND o.status = 'доставлен') AS commission_sum
FROM courier c;

\echo TEST H.2
EXPLAIN ANALYZE
SELECT c.courier_id,
       count(o.order_id) AS cnt,
       coalesce(sum(o.commission), 0) AS commission_sum
FROM courier c
LEFT JOIN "order" o ON o.courier_id = c.courier_id AND o.status = 'доставлен'
GROUP BY c.courier_id;

\echo TEST H.3
EXPLAIN ANALYZE SELECT * FROM get_statistic();

\echo TEST I.1
CALL erase_test_data();

SELECT 'client' AS tbl, count(*) FROM client
UNION ALL SELECT 'courier', count(*) FROM courier
UNION ALL SELECT 'product_category', count(*) FROM product_category
UNION ALL SELECT 'restaurant', count(*) FROM restaurant
UNION ALL SELECT 'address', count(*) FROM address
UNION ALL SELECT 'product', count(*) FROM product
UNION ALL SELECT 'order', count(*) FROM "order"
UNION ALL SELECT 'review', count(*) FROM review
UNION ALL SELECT 'payment', count(*) FROM payment
UNION ALL SELECT 'order_structure', count(*) FROM order_structure
UNION ALL SELECT 'client_address', count(*) FROM client_address
UNION ALL SELECT 'courier_pay', count(*) FROM courier_pay;

\echo TEST I.2
CALL erase_test_data();

\echo TEST I.3
CALL insert_test_data(10);
SELECT count(*) FROM "order";


```

### test_generator

```sql
\set ON_ERROR_STOP on
SET search_path=bykov_food,exts;
CALL erase_test_data();
CALL erase_test_data();
CALL insert_test_data(10);
DO $$
DECLARE t text; expected int; actual bigint;
BEGIN
 FOREACH t IN ARRAY ARRAY['client','courier','product_category','restaurant','address','product','order','review','payment','courier_pay'] LOOP
  expected := CASE WHEN t IN ('client','courier','product_category','restaurant') THEN 10 WHEN t='courier_pay' THEN 60 ELSE 50 END;
  EXECUTE format('SELECT count(*) FROM %I',t) INTO actual;
  IF actual<>expected THEN RAISE EXCEPTION '%: % instead of %',t,actual,expected; END IF;
  RAISE NOTICE 'OK %: %',t,actual;
 END LOOP;
 IF EXISTS (SELECT 1 FROM "order" o JOIN (
   SELECT order_id,round(sum(unit_price*quantity),2) amount FROM order_structure GROUP BY order_id
  ) s USING(order_id) WHERE o.order_amount<>s.amount OR o.commission<>round(s.amount*0.1,2)
    OR o.total_amount<>s.amount+round(s.amount*0.1,2)) THEN RAISE EXCEPTION 'order totals'; END IF;
 IF EXISTS (SELECT 1 FROM courier_pay cp LEFT JOIN (
   SELECT courier_id,extract(year FROM order_timestamp) y,extract(month FROM order_timestamp) m,sum(commission) commission
   FROM "order" WHERE status='доставлен' GROUP BY courier_id,y,m
  ) o ON cp.courier_id=o.courier_id AND cp.year=o.y AND cp.month=o.m
  WHERE cp.amount<>round(coalesce(o.commission,0)*cp.coefficient_used,2)) THEN RAISE EXCEPTION 'salary totals'; END IF;
 IF NOT EXISTS (SELECT 1 FROM courier WHERE status<>'уволен') THEN RAISE EXCEPTION 'active courier'; END IF;
 IF EXISTS (SELECT 1 FROM "order" o LEFT JOIN payment p ON o.order_id=p.order_id AND p.status='успех'
  WHERE p.payment_id IS NULL OR p.amount<>o.total_amount) THEN RAISE EXCEPTION 'payments'; END IF;
END $$;
CALL insert_test_data(10);
DO $$ BEGIN IF (SELECT count(*) FROM "order")<>100 OR (SELECT count(*) FROM courier_pay)<>120
 THEN RAISE EXCEPTION 'repeat generation'; END IF; END $$;
DO $$ DECLARE v int; BEGIN
 FOREACH v IN ARRAY ARRAY[0,-1,NULL] LOOP
  BEGIN CALL insert_test_data(v); RAISE EXCEPTION 'invalid parameter accepted';
  EXCEPTION WHEN invalid_parameter_value THEN RAISE NOTICE 'OK invalid parameter %',v; END;
 END LOOP;
END $$;
CALL erase_test_data();
DO $$ DECLARE t record; n bigint; BEGIN
 FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='bykov_food' LOOP
  EXECUTE format('SELECT count(*) FROM bykov_food.%I',t.tablename) INTO n;
  IF n<>0 THEN RAISE EXCEPTION 'not empty: %',t.tablename; END IF;
 END LOOP;
END $$;
CALL insert_test_data(1);
DO $$ BEGIN IF (SELECT count(*) FROM "order")<>5 THEN RAISE EXCEPTION 'value=1'; END IF; END $$;
CALL erase_test_data();
CALL insert_test_data(10);
DO $$ BEGIN IF (SELECT count(*) FROM "order")<>50 THEN RAISE EXCEPTION 'regeneration'; END IF; END $$;
\echo GENERATOR_TESTS_OK

```

### test_schema

```sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = bykov_food, exts;
CALL erase_test_data();
CREATE FUNCTION pg_temp.must_fail(statement text, expected_state text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE caught text;
BEGIN
 BEGIN
  EXECUTE statement;
  SET CONSTRAINTS ALL IMMEDIATE;
 EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS caught = RETURNED_SQLSTATE;
 END;
 IF caught IS DISTINCT FROM expected_state THEN
  RAISE EXCEPTION 'Expected %, got %: %', expected_state, caught, statement;
 END IF;
 RAISE NOTICE 'OK SQLSTATE %: %', caught, statement;
END $$;
INSERT INTO client(login,password,phone_number) VALUES ('test',md5('test'),'123');
INSERT INTO address(street,house_number) VALUES ('street','1'),('street','2');
INSERT INTO client_address SELECT client_id,address_id FROM client CROSS JOIN address;
INSERT INTO restaurant(restaurant_name,address_id,description,work_start,work_end,company_details,status)
 SELECT house_number,address_id,'test','09:00','22:00','test','активен' FROM address;
INSERT INTO courier(fio,phone_number,status,hire_date) VALUES ('test','1','свободен',current_date);
INSERT INTO product_category(product_category_name) VALUES ('test');
INSERT INTO product(product_name,product_category_id,price,restaurant_id,status,description)
 SELECT restaurant_name,product_category_id,1000,restaurant_id,'доступно','test'
 FROM restaurant CROSS JOIN product_category;
INSERT INTO "order"(courier_id,client_id,address_id,restaurant_id,order_amount,status,description)
 SELECT courier_id,client_id,r.address_id,restaurant_id,1000,'создан','test'
 FROM courier CROSS JOIN client CROSS JOIN restaurant r WHERE restaurant_name='1';
INSERT INTO order_structure(order_id,product_id,quantity) SELECT order_id,product_id,1 FROM "order" JOIN product USING(restaurant_id);
SET CONSTRAINTS ALL IMMEDIATE;
SELECT pg_temp.must_fail($q$INSERT INTO client(login,password,phone_number) VALUES ('test',md5('x'),'456')$q$,'23505');
SELECT pg_temp.must_fail($q$INSERT INTO client(login,password,phone_number) VALUES (NULL,md5('x'),'456')$q$,'23502');
SELECT pg_temp.must_fail($q$INSERT INTO client(login,password,phone_number) VALUES ('new','invalid','456')$q$,'23514');
SELECT pg_temp.must_fail($q$UPDATE product SET price=-1$q$,'23514');
SELECT pg_temp.must_fail($q$UPDATE restaurant SET work_end=work_start$q$,'23514');
SELECT pg_temp.must_fail($q$UPDATE courier SET status='уволен'$q$,'23514');
SELECT pg_temp.must_fail($q$UPDATE "order" SET client_id=exts.uuid_generate_v4()$q$,'23503');
SELECT pg_temp.must_fail($q$UPDATE order_structure SET quantity=0$q$,'23514');
SELECT pg_temp.must_fail($q$DELETE FROM order_structure$q$,'23514');
SELECT pg_temp.must_fail($q$UPDATE product SET restaurant_id=(SELECT restaurant_id FROM restaurant WHERE restaurant_name='2') WHERE product_name='1'$q$,'23514');
SELECT pg_temp.must_fail($q$INSERT INTO payment(order_id,type,amount,transaction_reference,transaction_timestamp,status) SELECT order_id,'карта',1,'wrong',localtimestamp,'ошибка' FROM "order"$q$,'23514');
INSERT INTO payment(order_id,type,amount,transaction_reference,transaction_timestamp,status)
 SELECT order_id,'карта',total_amount,'attempt1',localtimestamp,'ошибка' FROM "order";
DO $$ BEGIN IF (SELECT pay_status FROM "order") <> 'ошибка' THEN RAISE EXCEPTION 'failed status'; END IF; END $$;
INSERT INTO payment(order_id,type,amount,transaction_reference,transaction_timestamp,status)
 SELECT order_id,'наличные',total_amount,'attempt2',localtimestamp,'в_обработке' FROM "order";
DO $$ BEGIN IF (SELECT pay_status FROM "order") <> 'ожидает' THEN RAISE EXCEPTION 'pending status'; END IF; END $$;
UPDATE payment SET status='успех' WHERE transaction_reference='attempt2';
UPDATE product SET price=2000 WHERE product_name='1';
DO $$ BEGIN
 IF (SELECT unit_price FROM order_structure) <> 1000
 OR (SELECT order_amount FROM "order") <> 1000
 OR (SELECT total_amount FROM "order") <> 1100
 OR EXISTS (SELECT 1 FROM payment WHERE amount <> 1100)
 THEN RAISE EXCEPTION 'historical price changed'; END IF;
END $$;
DO $$ BEGIN IF (SELECT pay_status FROM "order") <> 'оплачен' THEN RAISE EXCEPTION 'paid status'; END IF; END $$;
SELECT pg_temp.must_fail($q$UPDATE payment SET status='успех' WHERE transaction_reference='attempt1'$q$,'23505');
INSERT INTO review(client_id,entity_id,entity_type,order_id,description,rating)
 SELECT client_id,order_id,'заказ',order_id,'test',4 FROM "order";
SELECT pg_temp.must_fail($q$UPDATE review SET rating=6$q$,'23514');
SELECT pg_temp.must_fail($q$UPDATE review SET entity_id=exts.uuid_generate_v4()$q$,'23514');
DELETE FROM payment WHERE transaction_reference='attempt2';
DO $$ BEGIN IF (SELECT pay_status FROM "order") <> 'ошибка' THEN RAISE EXCEPTION 'delete status'; END IF; END $$;
DELETE FROM payment;
DO $$ BEGIN IF (SELECT pay_status FROM "order") <> 'ожидает' THEN RAISE EXCEPTION 'empty status'; END IF; END $$;
ROLLBACK;
\echo SCHEMA_TESTS_OK

```

### test_operations

```sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path=bykov_food,exts;
CALL erase_test_data();
CALL insert_test_data(1);
DELETE FROM review;
DELETE FROM payment;
DO $$
DECLARE r uuid; cat uuid; p uuid; q uuid; o uuid; u uuid; ids uuid[]; reviews uuid[]:=ARRAY[]::uuid[];
 rid uuid; j int; before_count bigint; caught text; v text;
BEGIN
 SELECT restaurant_id,product_category_id INTO r,cat FROM product LIMIT 1;
 SELECT count(*) INTO before_count FROM product;
 CALL add_product(r,cat,'added',250,4.5,'доступно','test');
 IF EXISTS(SELECT 1 FROM product WHERE product_name='added' AND rating IS NOT NULL) THEN RAISE EXCEPTION 'new rating not null'; END IF;
 IF (SELECT count(*) FROM product)<>before_count+1 THEN RAISE EXCEPTION 'add success'; END IF;
 FOREACH v IN ARRAY ARRAY['restaurant','category','price','null'] LOOP
  caught:=NULL;
  BEGIN
   CALL add_product(CASE WHEN v='restaurant' THEN exts.uuid_generate_v4() ELSE r END,
    CASE WHEN v='category' THEN exts.uuid_generate_v4() ELSE cat END,
    CASE WHEN v='null' THEN NULL ELSE 'invalid' END,CASE WHEN v='price' THEN -1 ELSE 250 END,
    CASE WHEN v='rating' THEN 6 ELSE NULL END,'доступно','test');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS caught=RETURNED_SQLSTATE;
  END;
  IF caught IS DISTINCT FROM (CASE WHEN v IN ('restaurant','category') THEN '23503' WHEN v='null' THEN '23502' ELSE '23514' END)
   OR (SELECT count(*) FROM product)<>before_count+1 THEN RAISE EXCEPTION 'add failure: %, %',v,caught; END IF;
 END LOOP;
 RAISE NOTICE 'ADD_PRODUCT_OK: success and 5 failures, no partial inserts';
 SELECT product_id INTO p FROM product WHERE product_name<>'added' LIMIT 1;
 SELECT product_id INTO q FROM product WHERE product_name='added';
 SELECT array_agg(order_id),min(client_id::text)::uuid INTO ids,u FROM "order";
 FOREACH o IN ARRAY ids LOOP
  INSERT INTO order_structure(order_id,product_id,quantity) VALUES(o,p,1) ON CONFLICT DO NOTHING;
  INSERT INTO order_structure(order_id,product_id,quantity) VALUES(o,q,1);
 END LOOP;
 FOR j IN 1..3 LOOP
  INSERT INTO review(client_id,entity_id,entity_type,order_id,description,rating)
   VALUES(u,p,'блюдо',ids[j],'test',j+2) RETURNING review_id INTO rid;
  reviews:=array_append(reviews,rid);
 END LOOP;
 IF (SELECT rating FROM product WHERE product_id=p)<>4 THEN RAISE EXCEPTION 'rating 345'; END IF;
 DELETE FROM review WHERE review_id=reviews[1];
 IF (SELECT rating FROM product WHERE product_id=p)<>4.5 THEN RAISE EXCEPTION 'delete one'; END IF;
 UPDATE review SET rating=3 WHERE review_id=reviews[2];
 IF (SELECT rating FROM product WHERE product_id=p)<>4 THEN RAISE EXCEPTION 'update rating'; END IF;
 UPDATE review SET entity_id=q WHERE review_id=reviews[2];
 IF (SELECT rating FROM product WHERE product_id=p)<>5 OR (SELECT rating FROM product WHERE product_id=q)<>3 THEN RAISE EXCEPTION 'update entity'; END IF;
 UPDATE review SET entity_type='ресторан',entity_id=r WHERE review_id=reviews[2];
 IF (SELECT rating FROM product WHERE product_id=q) IS NOT NULL OR (SELECT rating FROM restaurant WHERE restaurant_id=r)<>3 THEN RAISE EXCEPTION 'update type'; END IF;
 UPDATE review SET entity_type='заказ',entity_id=ids[2] WHERE review_id=reviews[2];
 IF (SELECT rating FROM restaurant WHERE restaurant_id=r) IS NOT NULL THEN RAISE EXCEPTION 'order review'; END IF;
 DELETE FROM review WHERE review_id=reviews[3];
 IF (SELECT rating FROM product WHERE product_id=p) IS NOT NULL THEN RAISE EXCEPTION 'delete last'; END IF;
 IF EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='bykov_food' AND table_name='order' AND column_name='rating') THEN RAISE EXCEPTION 'order aggregate exists'; END IF;
 RAISE NOTICE 'RATINGS_OK: 7 transitions and no order aggregate';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\echo OPERATIONS_OK

```

### test_boundaries

```sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path=bykov_food,exts;
CALL erase_test_data();
CALL insert_test_data(1);
DELETE FROM review;
DELETE FROM payment;
DELETE FROM order_structure;
DELETE FROM "order";
DELETE FROM courier_pay;
CREATE TEMP TABLE expected(courier_id uuid,n int,next_coefficient numeric,fired boolean);
DO $$
DECLARE n int; c uuid; o uuid; r uuid; p uuid; a uuid; u uuid; j int; fired boolean;
BEGIN
 SELECT restaurant_id,product_id INTO r,p FROM product LIMIT 1;
 SELECT client_id,address_id INTO u,a FROM client_address LIMIT 1;
 FOREACH n IN ARRAY ARRAY[0,150,151,250,251,500,501] LOOP
  FOREACH fired IN ARRAY ARRAY[false,true] LOOP
   INSERT INTO courier(fio,phone_number,status,hire_date,dismissal_date,coefficient)
   VALUES('boundary','1',CASE WHEN fired THEN 'уволен'::courier_status ELSE 'свободен'::courier_status END,
    current_date-30,CASE WHEN fired THEN current_date END,0.3) RETURNING courier_id INTO c;
   INSERT INTO expected VALUES(c,n,CASE WHEN fired THEN 0.3 WHEN n<=150 THEN 0.1 WHEN n<=250 THEN 0.2 WHEN n<=500 THEN 0.3 ELSE 0.5 END,fired);
   FOR j IN 1..n LOOP
    INSERT INTO "order"(courier_id,client_id,address_id,restaurant_id,order_timestamp,delivery_timestamp,order_amount,status,description)
    VALUES(c,u,a,r,date_trunc('month',current_date),date_trunc('month',current_date)+interval '1 hour',1000,'доставлен','boundary') RETURNING order_id INTO o;
    INSERT INTO order_structure VALUES(o,p,1,1000);
   END LOOP;
  END LOOP;
 END LOOP;
 CALL courier_salary();
 IF EXISTS(SELECT 1 FROM expected e JOIN courier c USING(courier_id) JOIN courier_pay cp USING(courier_id)
  WHERE cp.coefficient_used<>0.3 OR cp.amount<>e.n*30 OR c.coefficient<>e.next_coefficient)
 THEN RAISE EXCEPTION 'salary boundary failed'; END IF;
 CALL courier_salary();
 IF EXISTS(SELECT 1 FROM expected e JOIN courier c USING(courier_id) JOIN courier_pay cp USING(courier_id)
  WHERE cp.coefficient_used<>0.3 OR cp.amount<>e.n*30 OR c.coefficient<>e.next_coefficient)
 THEN RAISE EXCEPTION 'salary repeat failed'; END IF;
 IF (SELECT count(*) FROM courier_pay cp JOIN expected e USING(courier_id))<>14 THEN RAISE EXCEPTION 'duplicates'; END IF;
 RAISE NOTICE 'SALARY_OK: 14 cases, current coefficient 0.3, repeat unchanged';
END $$;
ROLLBACK;
\echo BOUNDARIES_OK

```

### test_final

```sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path=bykov_food,exts;
DO $$
DECLARE s text; caught text; obj record;
BEGIN
 IF current_user<>'inspector' OR NOT has_schema_privilege(current_user,'bykov_food','USAGE,CREATE')
  OR NOT has_schema_privilege(current_user,'exts','USAGE') THEN RAISE EXCEPTION 'schema rights'; END IF;
 FOR obj IN SELECT oid FROM pg_class WHERE relnamespace='bykov_food'::regnamespace AND relkind='r' LOOP
  IF NOT has_table_privilege(current_user,obj.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE') THEN RAISE EXCEPTION 'table rights'; END IF;
 END LOOP;
 FOR obj IN SELECT oid FROM pg_proc WHERE pronamespace='bykov_food'::regnamespace LOOP
  IF NOT has_function_privilege(current_user,obj.oid,'EXECUTE') THEN RAISE EXCEPTION 'routine rights'; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM product WHERE rating IS NOT NULL) THEN RAISE EXCEPTION 'E.3 candidate'; END IF;
 FOREACH s IN ARRAY ARRAY[
  'UPDATE product SET rating=CASE WHEN rating=5 THEN 4 ELSE 5 END',
  'UPDATE restaurant SET rating=CASE WHEN rating=5 THEN 4 ELSE 5 END',
  'UPDATE "order" SET pay_status=''ошибка'''] LOOP
  caught:=NULL;
  BEGIN EXECUTE s; EXCEPTION WHEN check_violation THEN caught:=SQLSTATE; END;
  IF caught IS DISTINCT FROM '23514' THEN RAISE EXCEPTION 'guard failed: %',s; END IF;
 END LOOP;
 RAISE NOTICE 'GUARDS_RIGHTS_OK';
END $$;
CALL erase_test_data();
CALL insert_test_data(1);
DELETE FROM courier_pay;
UPDATE "order" SET status='создан',delivery_timestamp=NULL;
WITH chosen AS (SELECT order_id,row_number() OVER(ORDER BY order_id) n FROM "order")
UPDATE "order" o SET status='доставлен',
 order_timestamp=CASE WHEN c.n=1 THEN timestamp '2026-01-01' ELSE timestamp '2026-03-31 23:00' END,
 delivery_timestamp=CASE WHEN c.n=1 THEN timestamp '2026-01-01 01:00' ELSE timestamp '2026-03-31 23:30' END
FROM chosen c WHERE o.order_id=c.order_id AND c.n IN(1,2);
DO $$ BEGIN
 IF (SELECT count(*) FROM how_much_money)<>3 THEN RAISE EXCEPTION 'month series'; END IF;
 IF NOT EXISTS(SELECT 1 FROM how_much_money WHERE year_month='2026-02' AND sum_no_commission=0
  AND sum_with_commission=0 AND commission=0 AND courier_pay=0 AND net_profit=0) THEN RAISE EXCEPTION 'empty month'; END IF;
 IF NOT EXISTS(SELECT 1 FROM how_much_money WHERE year_month='2026-01' AND prev_commission IS NULL
  AND commission_diff IS NULL) THEN RAISE EXCEPTION 'first month'; END IF;
 IF EXISTS(SELECT 1 FROM how_much_money WHERE commission<>sum_with_commission-sum_no_commission
  OR commission_diff IS DISTINCT FROM commission-prev_commission OR net_profit<>commission-courier_pay) THEN RAISE EXCEPTION 'report arithmetic'; END IF;
 RAISE NOTICE 'FINANCE_OK';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
\echo FINAL_CHECKS_OK

```
