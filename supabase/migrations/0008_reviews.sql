-- 0008_reviews.sql
-- Отзыв клиента по завершённому заказу. Один отзыв на заказ (order_id unique).

create table public.reviews (
  id         uuid primary key default gen_random_uuid(),
  order_id   uuid not null unique references public.orders(id) on delete cascade,
  client_id  uuid not null references public.profiles(id),
  master_id  uuid not null references public.profiles(id),
  rating     int  not null check (rating between 1 and 5),
  comment    text,
  created_at timestamptz not null default now()
);

create index reviews_master_idx on public.reviews(master_id);
