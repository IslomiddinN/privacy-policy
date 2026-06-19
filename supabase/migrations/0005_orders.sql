-- 0005_orders.sql
-- Ядро системы. master_id заполняется, когда админ назначит мастера.
-- Прямой UPDATE статуса закрыт RLS; переходы идут через SECURITY DEFINER RPC (0010).

create table public.orders (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.profiles(id),
  master_id      uuid references public.profiles(id),
  service_id     uuid references public.services(id),
  status         public.order_status not null default 'new',
  address        text,
  scheduled_at   timestamptz,
  note           text,
  price          numeric(12,2),
  payment_method public.payment_method not null default 'cash',
  payment_status public.payment_status not null default 'pending',
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index orders_client_idx on public.orders(client_id);
create index orders_master_idx on public.orders(master_id);
create index orders_status_idx on public.orders(status);

-- updated_at обновляем триггером при любом UPDATE.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger orders_set_updated_at
  before update on public.orders
  for each row execute function public.set_updated_at();
