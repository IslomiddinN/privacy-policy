-- 0004_services.sql
-- Услуга, которую оказывает мастер. CRUD ведёт сам мастер.

create table public.services (
  id           uuid primary key default gen_random_uuid(),
  master_id    uuid not null references public.profiles(id) on delete cascade,
  category_id  uuid references public.categories(id) on delete set null,
  title        text not null,
  description  text,
  price        numeric(12,2),
  duration_min int,
  is_active    boolean not null default true,
  created_at   timestamptz not null default now()
);

create index services_master_idx   on public.services(master_id);
create index services_category_idx on public.services(category_id);
