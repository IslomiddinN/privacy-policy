-- rls_and_fsm.test.sql
-- pgTAP-тесты ядра безопасности: RLS (видимость/запись по ролям) и конечный автомат
-- заказа (assign_master / change_order_status). Запуск: `supabase test db`
-- (нужен поднятый локальный стек: `supabase start`). См. supabase/tests/README.md.
--
-- Как имитируем пользователя: переключаем роль на `authenticated` и выставляем
-- request.jwt.claims (sub = uuid) — ровно то, что читает auth.uid() в Supabase.
-- Привилегированную подготовку/чтение состояния делаем под postgres (RLS обходится).

create extension if not exists pgtap;

begin;
select * from no_plan();

-- ── фикстуры (под postgres: RLS не применяется) ──────────────────────────────

-- Пользователи. Профили создаёт триггер handle_new_user; роль master берём из метаданных,
-- admin поднимаем вручную (через метаданные admin получить нельзя — защита от эскалации).
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'clientA@test.tj', '{"full_name":"Client A"}'),
  ('00000000-0000-0000-0000-0000000000b1', 'clientB@test.tj', '{"full_name":"Client B"}'),
  ('00000000-0000-0000-0000-0000000000c1', 'masterM@test.tj', '{"role":"master","full_name":"Master M"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'admin@test.tj',   '{"full_name":"Admin"}');

alter table public.profiles disable trigger guard_profile_update_trg;
update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-0000000000d1';
alter table public.profiles enable trigger guard_profile_update_trg;

-- Категория + услуга мастера M.
insert into public.categories (id, name, slug) values
  ('00000000-0000-0000-0000-0000000000e1', 'Тест', 'test-cat');
insert into public.services (id, master_id, category_id, title, price) values
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000c1',
   '00000000-0000-0000-0000-0000000000e1', 'Тест-услуга', 100);

-- Заказы под разные сценарии (каждому мутирующему тесту — свой заказ).
insert into public.orders (id, client_id, master_id, service_id, status, price) values
  -- A, без мастера, new
  ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000000a1', null,
   '00000000-0000-0000-0000-0000000000f1', 'new', 100),
  -- B, без мастера, new (для теста чужой видимости)
  ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000000b1', null,
   '00000000-0000-0000-0000-0000000000f1', 'new', 100),
  -- A→M, confirmed (master принимает)
  ('00000000-0000-0000-0000-00000000c001', '00000000-0000-0000-0000-0000000000a1',
   '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'confirmed', 100),
  -- A→M, accepted (недопустимый переход)
  ('00000000-0000-0000-0000-00000000c002', '00000000-0000-0000-0000-0000000000a1',
   '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'accepted', 100),
  -- A→M, done (отзыв клиента + done→paid)
  ('00000000-0000-0000-0000-00000000d001', '00000000-0000-0000-0000-0000000000a1',
   '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'done', 100),
  -- A→M, done (для негативного теста: отзыв пишет не владелец)
  ('00000000-0000-0000-0000-00000000d002', '00000000-0000-0000-0000-0000000000a1',
   '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'done', 100),
  -- A→M, done (для done→paid happy)
  ('00000000-0000-0000-0000-00000000d003', '00000000-0000-0000-0000-0000000000a1',
   '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'done', 100),
  -- A, без мастера, new (для assign_master happy)
  ('00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-0000000000a1', null,
   '00000000-0000-0000-0000-0000000000f1', 'new', 100);

-- Хелпер: войти как пользователь (роль authenticated + jwt sub). Вызывать ПОСЛЕ set role.
-- Чистый SQL через set_config, доступен любой роли.

-- ── RLS: видимость заказов ───────────────────────────────────────────────────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

select is(
  (select count(*) from public.orders where id = '00000000-0000-0000-0000-00000000a001'),
  1::bigint, 'client A видит свой заказ');

select is(
  (select count(*) from public.orders where id = '00000000-0000-0000-0000-00000000b001'),
  0::bigint, 'client A НЕ видит чужой заказ client B');

-- master M
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);

select is(
  (select count(*) from public.orders where id = '00000000-0000-0000-0000-00000000c001'),
  1::bigint, 'master M видит назначенный ему заказ');

select is(
  (select count(*) from public.orders where id = '00000000-0000-0000-0000-00000000a001'),
  0::bigint, 'master M НЕ видит неназначенный заказ');

-- admin
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);

select is(
  (select count(*) from public.orders),
  8::bigint, 'admin видит все заказы');

-- ── RLS: прямой UPDATE статуса закрыт (двигать можно только через RPC) ────────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select is(
  (with u as (update public.orders set status = 'accepted'
              where id = '00000000-0000-0000-0000-00000000a001' returning 1)
   select count(*) from u),
  0::bigint, 'client не может напрямую сменить статус (0 строк)');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
select is(
  (with u as (update public.orders set status = 'in_progress'
              where id = '00000000-0000-0000-0000-00000000c001' returning 1)
   select count(*) from u),
  0::bigint, 'master не может напрямую сменить статус (0 строк)');

-- ── FSM: change_order_status (мастер принимает confirmed → accepted) ─────────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
select lives_ok(
  $$ select public.change_order_status('00000000-0000-0000-0000-00000000c001', 'accepted') $$,
  'master принимает заказ (confirmed → accepted)');

reset role;
select is(
  (select status from public.orders where id = '00000000-0000-0000-0000-00000000c001'),
  'accepted'::public.order_status, 'статус стал accepted');
select is(
  (select count(*) from public.order_events
   where order_id = '00000000-0000-0000-0000-00000000c001'
     and from_status = 'confirmed' and to_status = 'accepted'),
  1::bigint, 'переход записан в order_events');

-- клиент не вправе двигать рабочий статус
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select throws_ok(
  $$ select public.change_order_status('00000000-0000-0000-0000-00000000c001', 'in_progress') $$,
  'клиент не может перевести accepted → in_progress');

-- недопустимый переход (accepted → paid) у мастера
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
select throws_ok(
  $$ select public.change_order_status('00000000-0000-0000-0000-00000000c002', 'paid') $$,
  'недопустимый переход accepted → paid отклонён');

-- done → paid у мастера (happy)
select lives_ok(
  $$ select public.change_order_status('00000000-0000-0000-0000-00000000d003', 'paid') $$,
  'master подтверждает оплату (done → paid)');
reset role;
select is(
  (select payment_status from public.orders where id = '00000000-0000-0000-0000-00000000d003'),
  'paid'::public.payment_status, 'payment_status стал paid при переходе в paid');

-- ── FSM: assign_master (только админ) ────────────────────────────────────────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
select lives_ok(
  $$ select public.assign_master('00000000-0000-0000-0000-00000000a002',
                                 '00000000-0000-0000-0000-0000000000c1') $$,
  'admin назначает мастера (new → confirmed)');
reset role;
select is(
  (select status from public.orders where id = '00000000-0000-0000-0000-00000000a002'),
  'confirmed'::public.order_status, 'после назначения статус confirmed');
select is(
  (select master_id from public.orders where id = '00000000-0000-0000-0000-00000000a002'),
  '00000000-0000-0000-0000-0000000000c1'::uuid, 'master_id проставлен');

-- клиент не может назначать мастера
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select throws_ok(
  $$ select public.assign_master('00000000-0000-0000-0000-00000000a001',
                                 '00000000-0000-0000-0000-0000000000c1') $$,
  'клиент не может назначить мастера');

-- ── RLS: reviews (пишет только клиент по своему done/paid заказу) ─────────────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select lives_ok(
  $$ insert into public.reviews (order_id, client_id, master_id, rating, comment)
     values ('00000000-0000-0000-0000-00000000d001',
             '00000000-0000-0000-0000-0000000000a1',
             '00000000-0000-0000-0000-0000000000c1', 5, 'Отлично') $$,
  'клиент оставляет отзыв по своему выполненному заказу');

select throws_ok(
  $$ insert into public.reviews (order_id, client_id, master_id, rating, comment)
     values ('00000000-0000-0000-0000-00000000a001',
             '00000000-0000-0000-0000-0000000000a1',
             '00000000-0000-0000-0000-0000000000c1', 5, 'Рано') $$,
  'нельзя оставить отзыв по незавершённому заказу');

-- чужой клиент B не может оставить отзыв по заказу A
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
select throws_ok(
  $$ insert into public.reviews (order_id, client_id, master_id, rating, comment)
     values ('00000000-0000-0000-0000-00000000d002',
             '00000000-0000-0000-0000-0000000000b1',
             '00000000-0000-0000-0000-0000000000c1', 1, 'Чужой') $$,
  'не-владелец не может оставить отзыв по чужому заказу');

-- ── profiles: смену роли может только админ (триггер guard_profile_update) ────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select throws_ok(
  $$ update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-0000000000a1' $$,
  'клиент не может повысить себе роль до admin');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
select lives_ok(
  $$ update public.profiles set is_active = false where id = '00000000-0000-0000-0000-0000000000a1' $$,
  'admin может деактивировать пользователя (бан)');

-- ── devices: каждый управляет только своими токенами ─────────────────────────

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select lives_ok(
  $$ insert into public.devices (user_id, fcm_token, platform)
     values ('00000000-0000-0000-0000-0000000000a1', 'tokenA', 'android') $$,
  'пользователь регистрирует свой FCM-токен');

select throws_ok(
  $$ insert into public.devices (user_id, fcm_token, platform)
     values ('00000000-0000-0000-0000-0000000000c1', 'tokenForeign', 'android') $$,
  'нельзя зарегистрировать токен на чужой user_id');

reset role;
select * from finish();
rollback;
