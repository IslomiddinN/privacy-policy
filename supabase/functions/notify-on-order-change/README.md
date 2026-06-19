# notify-on-order-change

Edge Function: шлёт пуши при смене статуса заказа. Вызывается Database Webhook на `public.orders`.

## Деплой

```bash
npx supabase functions deploy notify-on-order-change
npx supabase secrets set WEBHOOK_SECRET=... FCM_PROJECT_ID=... FCM_SERVICE_ACCOUNT="$(cat service-account.json)"
```

## Database Webhook (Dashboard → Database → Webhooks)

- Table: `public.orders`
- Events: `INSERT`, `UPDATE`
- Type: Supabase Edge Function → `notify-on-order-change`
- HTTP Header: `x-webhook-secret: <значение WEBHOOK_SECRET>`

Payload приходит в формате `{ type, table, schema, record, old_record }`.

## Статус

Логика выбора адресатов и токенов реализована. Отправка FCM — заглушка (`sendPush` логирует);
полная интеграция FCM HTTP v1 — Фаза 5. Локальный прогон:

```bash
npx supabase functions serve notify-on-order-change --no-verify-jwt
# затем POST тестового payload (см. README проекта, раздел Verification)
```
