-- 0003_categories.sql
-- Категории услуг (сантехника, электрика и т.п.). Управляются админом.

create table public.categories (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  slug       text unique not null,
  icon       text,
  created_at timestamptz not null default now()
);
