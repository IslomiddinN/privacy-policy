-- 0002_profiles.sql
-- profiles расширяет auth.users (id = FK). Здесь же общий хелпер is_admin()
-- и триггеры: авто-создание профиля при регистрации + защита смены роли.

create table public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  role       public.user_role not null default 'client',
  full_name  text,
  phone      text,
  avatar_url text,
  is_active  boolean not null default true,
  created_at timestamptz not null default now()
);

-- Текущий пользователь — админ?
-- SECURITY DEFINER обходит RLS на profiles => нет рекурсии при использовании в RLS-политиках.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

-- Авто-создание профиля при регистрации в auth.users.
-- Роль берём из user_metadata, но самому пользователю разрешаем только client/master.
-- admin/seller назначает админ вручную — защита от эскалации привилегий через signup.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'client');
  if v_role not in ('client', 'master') then
    v_role := 'client';
  end if;

  insert into public.profiles (id, role, full_name, phone)
  values (
    new.id,
    v_role::public.user_role,
    new.raw_user_meta_data->>'full_name',
    new.raw_user_meta_data->>'phone'
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Сменить role/is_active может только админ (даже редактируя свой профиль).
create or replace function public.guard_profile_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (new.role is distinct from old.role
      or new.is_active is distinct from old.is_active)
     and not public.is_admin() then
    raise exception 'only admin can change role or is_active';
  end if;
  return new;
end;
$$;

create trigger guard_profile_update_trg
  before update on public.profiles
  for each row execute function public.guard_profile_update();
