-- 0009_order_functions.sql
-- Конечный автомат заказа как защищённая server-side логика.
-- Клиент/мастер НЕ пишут status напрямую (RLS закрыт) — зовут эти RPC.
-- Функции SECURITY DEFINER: проверяют права роли + допустимость перехода
-- и пишут запись в order_events. Это единственный путь смены статуса.

-- Назначение мастера админом: new|declined -> confirmed (+ заполняет master_id).
-- Ключевой триггер пуша мастеру (см. Edge Function notify-on-order-change).
create or replace function public.assign_master(p_order_id uuid, p_master_id uuid)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prev   public.order_status;
  v_order  public.orders;
  v_master public.profiles;
begin
  if not public.is_admin() then
    raise exception 'only admin can assign a master';
  end if;

  select status into v_prev from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'order % not found', p_order_id;
  end if;
  if v_prev not in ('new', 'declined') then
    raise exception 'cannot assign master from status %', v_prev;
  end if;

  select * into v_master from public.profiles where id = p_master_id;
  if not found or v_master.role <> 'master' then
    raise exception 'target % is not a master', p_master_id;
  end if;
  if not v_master.is_active then
    raise exception 'master % is deactivated', p_master_id;
  end if;

  update public.orders
    set master_id = p_master_id,
        status    = 'confirmed'
    where id = p_order_id
    returning * into v_order;

  insert into public.order_events (order_id, from_status, to_status, actor_id)
    values (p_order_id, v_prev, 'confirmed', auth.uid());

  return v_order;
end;
$$;

-- Общий guard переходов для остальных шагов автомата.
-- Допустимые переходы зависят от роли вызывающего и текущего статуса.
create or replace function public.change_order_status(p_order_id uuid, p_to_status public.order_status)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_role    public.user_role;
  v_order   public.orders;
  v_prev    public.order_status;
  v_allowed boolean := false;
begin
  select role into v_role from public.profiles where id = v_uid;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'order % not found', p_order_id;
  end if;
  v_prev := v_order.status;

  -- Мастер (только назначенный на заказ)
  if v_role = 'master' and v_order.master_id = v_uid then
    if (v_prev = 'confirmed'   and p_to_status = 'accepted')    or
       (v_prev = 'confirmed'   and p_to_status = 'declined')    or
       (v_prev = 'accepted'    and p_to_status = 'in_progress') or
       (v_prev = 'in_progress' and p_to_status = 'done')        or
       (v_prev = 'done'        and p_to_status = 'paid') then
      v_allowed := true;
    end if;
  end if;

  -- Клиент (только свой заказ): отмена до начала работ
  if v_role = 'client' and v_order.client_id = v_uid then
    if v_prev in ('new', 'confirmed') and p_to_status = 'cancelled' then
      v_allowed := true;
    end if;
  end if;

  -- Админ: подтверждение оплаты и отмена
  if v_role = 'admin' then
    if (v_prev = 'done'                  and p_to_status = 'paid')      or
       (v_prev in ('new', 'confirmed')   and p_to_status = 'cancelled') then
      v_allowed := true;
    end if;
  end if;

  if not v_allowed then
    raise exception 'transition % -> % not allowed for role %', v_prev, p_to_status, coalesce(v_role::text, 'anon');
  end if;

  update public.orders
    set status = p_to_status,
        payment_status = case when p_to_status = 'paid'
                              then 'paid'::public.payment_status
                              else payment_status end
    where id = p_order_id
    returning * into v_order;

  insert into public.order_events (order_id, from_status, to_status, actor_id)
    values (p_order_id, v_prev, p_to_status, v_uid);

  return v_order;
end;
$$;

-- Доступ к RPC только аутентифицированным (внутри всё равно проверяется роль/владение).
revoke all on function public.assign_master(uuid, uuid) from public, anon;
revoke all on function public.change_order_status(uuid, public.order_status) from public, anon;
grant execute on function public.assign_master(uuid, uuid) to authenticated;
grant execute on function public.change_order_status(uuid, public.order_status) to authenticated;
