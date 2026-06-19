-- 0006_order_events.sql
-- Аудит-лог переходов статусов заказа. Пишется только из RPC переходов (0010).

create table public.order_events (
  id          uuid primary key default gen_random_uuid(),
  order_id    uuid not null references public.orders(id) on delete cascade,
  from_status public.order_status,
  to_status   public.order_status,
  actor_id    uuid references public.profiles(id),
  created_at  timestamptz not null default now()
);

create index order_events_order_idx on public.order_events(order_id);
