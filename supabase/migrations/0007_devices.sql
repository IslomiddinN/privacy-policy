-- 0007_devices.sql
-- FCM-токены устройств. У пользователя может быть несколько устройств.
-- Upsert по (user_id, fcm_token). Используется Edge Function для адресной отправки пушей.

create table public.devices (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  fcm_token  text not null,
  platform   text check (platform in ('ios', 'android')),
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (user_id, fcm_token)
);

create index devices_user_idx on public.devices(user_id);
