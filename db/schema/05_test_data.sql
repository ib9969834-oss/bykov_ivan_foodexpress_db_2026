BEGIN;
SET LOCAL search_path = bykov_food, exts;
CREATE PROCEDURE erase_test_data()
LANGUAGE plpgsql SET search_path = bykov_food, pg_catalog AS $$
BEGIN
 TRUNCATE review, payment, order_structure, "order", courier_pay,
          client_address, product, product_category, restaurant, courier, client, address;
END $$;
CREATE OR REPLACE PROCEDURE insert_test_data(value int)
LANGUAGE plpgsql SET search_path = bykov_food, exts, pg_catalog AS $$
DECLARE
 i int; j int; k int; client_uuid uuid; courier_uuid uuid; category_uuid uuid;
 restaurant_uuid uuid; address_uuid uuid; order_uuid uuid; product_uuid uuid;
 addresses uuid[]; products uuid[]; token text; moment timestamp;
 state order_status; courier_state courier_status; review_type review_entity_type;
 month_start timestamp; used numeric; deliveries bigint; commissions numeric;
BEGIN
 IF value IS NULL OR value <= 0 THEN
  RAISE EXCEPTION 'value должен быть положительным целым числом' USING ERRCODE='22023';
 END IF;
 FOR i IN 1..value LOOP
  client_uuid := exts.uuid_generate_v4(); token := replace(client_uuid::text,'-','');
  INSERT INTO client(client_id,login,password,phone_number)
   VALUES (client_uuid,'client_'||token,md5(random()::text),token);
  courier_state := (enum_range(NULL::courier_status))[1+floor(random()*4)::int];
  IF i=1 THEN courier_state := (enum_range(NULL::courier_status))[1]; END IF;
  INSERT INTO courier(fio,phone_number,status,hire_date,dismissal_date)
   VALUES ('Курьер '||token,token,courier_state,
     (date_trunc('month',current_date)-interval '5 months')::date,
     CASE WHEN courier_state='уволен' THEN current_date END)
   RETURNING courier_id INTO courier_uuid;
  INSERT INTO product_category(product_category_name) VALUES ('Категория '||token)
   RETURNING product_category_id INTO category_uuid;
  INSERT INTO address(street,house_number) VALUES ('Улица '||token,'1')
   RETURNING address_id INTO address_uuid;
  INSERT INTO restaurant(restaurant_name,address_id,description,work_start,work_end,company_details,status)
   VALUES ('Ресторан '||token,address_uuid,'Описание','09:00','23:00','Реквизиты '||token,
     (enum_range(NULL::restaurant_status))[1+floor(random()*2)::int])
   RETURNING restaurant_id INTO restaurant_uuid;
  addresses := ARRAY[]::uuid[]; products := ARRAY[]::uuid[];
  FOR j IN 1..4 LOOP
   INSERT INTO address(street,house_number,apartment_office)
    VALUES ('Улица '||token,(j+1)::text,CASE WHEN j=1 THEN NULL ELSE j::text END)
    RETURNING address_id INTO address_uuid;
   addresses := array_append(addresses,address_uuid);
   INSERT INTO client_address VALUES (client_uuid,address_uuid);
  END LOOP;
  FOR j IN 1..5 LOOP
   INSERT INTO product(product_name,product_category_id,price,restaurant_id,status,description)
    VALUES ('Блюдо '||j||' '||token,category_uuid,1000+j*10,restaurant_uuid,
      (enum_range(NULL::product_status))[1+floor(random()*3)::int],'Описание')
    RETURNING product_id INTO product_uuid;
   products := array_append(products,product_uuid);
  END LOOP;
  FOR j IN 1..5 LOOP
   moment := date_trunc('month',current_date)-interval '5 months'
       + random()*(localtimestamp-date_trunc('month',current_date)+interval '5 months'-interval '1 hour');
   state := (enum_range(NULL::order_status))[1+floor(random()*5)::int];
   INSERT INTO "order"(courier_id,client_id,address_id,restaurant_id,order_timestamp,
     delivery_timestamp,order_amount,status,description)
    VALUES (courier_uuid,client_uuid,addresses[1+(j-1)%4],restaurant_uuid,moment,
      CASE WHEN state='доставлен' THEN moment+interval '30 minutes' END,
      1000+j*10,state,'Описание') RETURNING order_id INTO order_uuid;
   INSERT INTO order_structure(order_id,product_id,quantity,unit_price)
    VALUES (order_uuid,products[j],1,1000+j*10);
   INSERT INTO payment(order_id,type,amount,transaction_reference,transaction_timestamp,status)
    SELECT order_id,(enum_range(NULL::payment_type))[1+floor(random()*3)::int],
      total_amount,'test_'||order_id::text,moment,(enum_range(NULL::payment_status))[1]
    FROM "order" WHERE order_id=order_uuid;
   review_type := (enum_range(NULL::review_entity_type))[1+floor(random()*3)::int];
   IF i=1 AND j=1 THEN review_type := (enum_range(NULL::review_entity_type))[1]; END IF;
   INSERT INTO review(client_id,review_timestamp,entity_id,entity_type,order_id,description,rating)
    VALUES (client_uuid,moment+interval '30 minutes',
      CASE review_type WHEN 'блюдо' THEN products[j] WHEN 'ресторан' THEN restaurant_uuid ELSE order_uuid END,
      review_type,order_uuid,'Отзыв',1+floor(random()*5)::int);
  END LOOP;
  used := 0.1;
  FOR k IN 0..5 LOOP
   month_start := date_trunc('month',current_date)-interval '5 months'+k*interval '1 month';
   SELECT count(*), coalesce(sum(commission),0) INTO deliveries,commissions
    FROM "order" WHERE courier_id=courier_uuid AND status='доставлен'
      AND order_timestamp>=month_start AND order_timestamp<month_start+interval '1 month';
   INSERT INTO courier_pay VALUES (extract(year FROM month_start)::int,
      extract(month FROM month_start)::int,courier_uuid,round(used*commissions,2),used);
   IF courier_state<>'уволен' OR month_start<date_trunc('month',current_date) THEN
    used := CASE WHEN deliveries<=150 THEN 0.1 WHEN deliveries<=250 THEN 0.2
      WHEN deliveries<=500 THEN 0.3 ELSE 0.5 END;
   END IF;
  END LOOP;
  UPDATE courier SET coefficient=used WHERE courier_id=courier_uuid;
  UPDATE product p SET rating=r.rating FROM (
    SELECT entity_id,round(avg(rating),2) rating FROM review
    WHERE entity_type='блюдо' AND order_id IN (SELECT order_id FROM "order" WHERE client_id=client_uuid)
    GROUP BY entity_id) r WHERE p.product_id=r.entity_id;
  UPDATE restaurant SET rating=(SELECT round(avg(rating),2) FROM review
    WHERE entity_type='ресторан' AND entity_id=restaurant_uuid) WHERE restaurant_id=restaurant_uuid;
 END LOOP;
END $$;
COMMIT;
