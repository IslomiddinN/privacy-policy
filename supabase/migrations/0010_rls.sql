-- 0010_rls.sql
-- Row Level Security на всех таблицах.
-- Принцип: client видит своё, master — назначенное ему + свои услуги, admin — всё (is_admin()).
-- Переходы статусов идут через SECURITY DEFINER RPC (0009), которые обходят RLS как владелец,
-- поэтому прямой UPDATE статуса клиентом/мастером не нужен и закрыт.

alter table public.profiles    enable row level security;
alter table public.categories  enable row level security;
alter table public.services    enable row level security;
alter table public.orders      enable row level security;
alter table public.order_events enable row level security;
alter table public.devices     enable row level security;
alter table public.reviews     enable row level security;

-- ---------- profiles ----------
-- Видно: свой профиль; любой мастер (публичные карточки); админу всё;
-- мастеру — клиент его заказа.
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    id = auth.uid()
    or role = 'master'
    or public.is_admin()
    or exists (
      select 1 from public.orders o
      where o.master_id = auth.uid() and o.client_id = profiles.id
    )
  );

-- Обновлять: свой профиль или админ. Смену role/is_active дополнительно режет триггер.
create policy profiles_update on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());
-- INSERT в profiles только через триггер handle_new_user (SECURITY DEFINER), прямого нет.

-- ---------- categories ----------
create policy categories_select on public.categories
  for select to authenticated using (true);
create policy categories_admin_write on public.categories
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- services ----------
-- Читать активные услуги может любой; мастер видит и свои неактивные; админ — всё.
create policy services_select on public.services
  for select to authenticated
  using (is_active or master_id = auth.uid() or public.is_admin());
create policy services_insert on public.services
  for insert to authenticated
  with check (master_id = auth.uid() or public.is_admin());
create policy services_update on public.services
  for update to authenticated
  using (master_id = auth.uid() or public.is_admin())
  with check (master_id = auth.uid() or public.is_admin());
create policy services_delete on public.services
  for delete to authenticated
  using (master_id = auth.uid() or public.is_admin());

-- ---------- orders ----------
create policy orders_select on public.orders
  for select to authenticated
  using (client_id = auth.uid() or master_id = auth.uid() or public.is_admin());
-- Клиент создаёт заявку только за себя, всегда в статусе 'new' и без мастера.
create policy orders_insert on public.orders
  for insert to authenticated
  with check (client_id = auth.uid() and status = 'new' and master_id is null);
-- Прямой UPDATE/DELETE — только админ (статусы клиент/мастер двигают через RPC).
create policy orders_admin_update on public.orders
  for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy orders_admin_delete on public.orders
  for delete to authenticated
  using (public.is_admin());

-- ---------- order_events ----------
-- Видно тем, кто видит сам заказ. INSERT только из RPC (SECURITY DEFINER) — прямого нет.
create policy order_events_select on public.order_events
  for select to authenticated
  using (
    exists (
      select 1 from public.orders o
      where o.id = order_events.order_id
        and (o.client_id = auth.uid() or o.master_id = auth.uid() or public.is_admin())
    )
  );

-- ---------- devices ----------
-- Каждый управляет только своими токенами.
create policy devices_all on public.devices
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- reviews ----------
-- Отзывы публичны (карточка мастера). Писать может только клиент по своему
-- завершённому (done/paid) заказу, ровно на назначенного мастера.
create policy reviews_select on public.reviews
  for select to authenticated using (true);
create policy reviews_insert on public.reviews
  for insert to authenticated
  with check (
    client_id = auth.uid()
    and exists (
      select 1 from public.orders o
      where o.id = reviews.order_id
        and o.client_id = auth.uid()
        and o.master_id = reviews.master_id
        and o.status in ('done', 'paid')
    )
  );
create policy reviews_update on public.reviews
  for update to authenticated
  using (client_id = auth.uid() or public.is_admin())
  with check (client_id = auth.uid() or public.is_admin());
create policy reviews_delete on public.reviews
  for delete to authenticated
  using (client_id = auth.uid() or public.is_admin());
