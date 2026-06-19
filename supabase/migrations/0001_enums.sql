-- 0001_enums.sql
-- Базовые перечисления домена. payment_method/order_status оставлены расширяемыми
-- под будущее товарное направление (seller) и онлайн-оплату — без переписывания ядра.

create type public.user_role as enum ('client', 'master', 'admin', 'seller');

create type public.order_status as enum (
  'new', 'confirmed', 'accepted', 'in_progress', 'done', 'paid', 'declined', 'cancelled'
);

create type public.payment_method as enum ('cash');        -- задел: позже добавить 'online'

create type public.payment_status as enum ('pending', 'paid');
