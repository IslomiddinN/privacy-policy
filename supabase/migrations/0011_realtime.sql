-- 0011_realtime.sql
-- Включаем Supabase Realtime на orders: клиент видит смену статуса вживую, пока
-- приложение открыто (например, админ назначил мастера: new -> confirmed).
-- RLS применяется и к realtime — каждый получает только свои строки (см. orders_select в 0010).
-- REPLICA IDENTITY FULL: чтобы фильтры подписки (по client_id/master_id/id) работали надёжно,
-- в том числе при UPDATE/DELETE (в payload попадает полная строка).

alter table public.orders replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'orders'
  ) then
    alter publication supabase_realtime add table public.orders;
  end if;
end $$;
