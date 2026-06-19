# Tajfix

Мобильный маркетплейс услуг для Таджикистана. Клиент оставляет заявку → админ назначает
мастера → мастер выполняет → оплата наличными по факту.

**Скоуп MVP:** только направление услуг (мастер ↔ клиент). Товарное направление (роль `seller`,
каталог, корзина, доставка) не реализуется, но архитектура заложена под него (общий `profiles`,
общий слой оплаты, расширяемые enum'ы).

## Структура

```
tajfix/
├─ supabase/   PostgreSQL-схема, enums, RLS, RPC (FSM заказа), Edge Function пушей
├─ shared/     общие TS-типы БД, карта статусов (FSM для UI), константы
├─ mobile/     Expo (React Native + TS) — приложения client и master
└─ admin/      Next.js (App Router + TS) — веб-панель админа
```

`shared/` — источник правды; типы скопированы в `mobile/src/types` и `admin/src/types`
(копии, чтобы не воевать с Metro). Позже заменяются на `npx supabase gen types`.

## Стек

| Слой | Технология |
|---|---|
| Мобилка | Expo SDK 56, expo-router, React Native, TypeScript, Zustand |
| Админка | Next.js 16 (App Router), React 19, Tailwind v4, `@supabase/ssr` |
| Бэкенд | Supabase: Postgres, Auth (email+пароль), Realtime, Edge Functions, Storage |
| Пуши | FCM HTTP v1 (через Edge Function; интеграция — Фаза 5) |

> Заметки об отклонениях от первоначального плана:
> - Стилизация мобилки — **React Native StyleSheet** (а не NativeWind): на свежем Expo SDK 56
>   это надёжнее и без лишних зависимостей. Заменить на NativeWind можно изолированно.
> - В Next.js 16 файл `middleware.ts` переименован в **`proxy.ts`** (используется `src/proxy.ts`).

---

## 1. Supabase

Миграции готовы локально; cloud-проект создаёшь и применяешь сам (секреты остаются у тебя).

```bash
# 0) CLI (если нет): https://supabase.com/docs/guides/cli  — или просто npx
npx supabase --version

# 1) Создай проект на https://supabase.com (запиши Project Ref, URL, anon key)

# 2) Привяжи и примени миграции + сиды
cd supabase
npx supabase link --project-ref <PROJECT_REF>
npx supabase db push          # применяет migrations/0001..0010
# категории-сиды:
#   либо `npx supabase db reset` (локально), либо вставь supabase/seed.sql через SQL Editor

# 3) Создай первого админа: зарегистрируйся в приложении/через Auth, затем в SQL Editor:
#   update public.profiles set role = 'admin' where id = '<user-uuid>';
#   (роль admin нельзя получить через signup — это защита от эскалации привилегий)
```

Порядок миграций: enums → profiles(+is_admin, триггеры) → categories → services → orders →
order_events → devices → reviews → order_functions (FSM RPC) → RLS.

### Пуши FCM (Фаза 5)
Реализовано: Edge Function `notify-on-order-change` шлёт пуши через **FCM HTTP v1**
(OAuth2 по сервис-аккаунту → `messages:send`, чистка протухших токенов); мобилка регистрирует
FCM-токен устройства в `devices` при входе (`src/lib/push.ts`, вызывается из auth-store).
Точки: `new`→админам, `confirmed`→**мастеру** (главный кейс), `accepted`→клиенту, `done`→клиенту+админам.

Настройка (нужен Firebase-проект и **dev build** — в Expo Go/на web пуши не работают):
1. Firebase Console → создать проект → добавить Android-приложение с твоим `package` →
   скачать `google-services.json` в `mobile/` и указать в `app.json`:
   `"android": { "googleServicesFile": "./google-services.json", "package": "tj.tajfix.app" }`.
2. Firebase → Project Settings → Service accounts → Generate new private key (JSON).
3. Деплой и секреты (только на сервере):
   ```bash
   supabase functions deploy notify-on-order-change
   supabase secrets set WEBHOOK_SECRET=<любая-строка> \
     FCM_SERVICE_ACCOUNT="$(cat service-account.json)"   # FCM_PROJECT_ID опционален
   ```
4. Database Webhook (Dashboard → Database → Webhooks): таблица `public.orders`, события
   **INSERT + UPDATE** → Edge Function `notify-on-order-change`, заголовок `x-webhook-secret: <WEBHOOK_SECRET>`.
5. Собрать dev build (`eas build --profile development -p android`), поставить, войти —
   токен запишется в `devices`; меняй статус заказа → проверяй пуш.

## 2. Мобилка (`mobile/`)

```bash
cd mobile
cp .env.example .env        # впиши EXPO_PUBLIC_SUPABASE_URL / _ANON_KEY (только anon!)
npm install                 # зависимости уже подтянуты при скаффолде
npx expo start              # dev-сервер; для пушей/нативных модулей позже — EAS dev build
```

Навигация: корневой `src/app/_layout.tsx` — auth-gate. После входа роль из `profiles.role`
ведёт в `(client)` или `(master)`. Админ в мобилку не заходит (работает в вебе).

## 3. Админка (`admin/`)

```bash
cd admin
cp .env.local.example .env.local   # NEXT_PUBLIC_SUPABASE_URL / _ANON_KEY (только anon!)
npm install
npm run dev                        # http://localhost:3000
```

`src/proxy.ts` освежает сессию и гонит неавторизованных на `/login`; серверный
`(admin)/layout.tsx` пускает дальше только роль `admin`.

---

## Безопасность

- **RLS включён на всех таблицах.** client видит своё, master — назначенное ему + свои услуги,
  admin — всё (`is_admin()`). Отзыв пишет только клиент по своему завершённому заказу.
- **Статусы заказа двигаются только через RPC** `assign_master` / `change_order_status`
  (SECURITY DEFINER): проверяют роль + допустимость перехода и пишут `order_events`.
  Прямой UPDATE статуса клиентом/мастером закрыт RLS.
- **Секреты — только на сервере** (Edge Function secrets / env). В мобилку и в браузерный
  бандл Next кладём **только anon key**. Сервис-роль и FCM-ключи на клиент не попадают.
- Роль `admin`/`seller` нельзя получить самостоятельной регистрацией — назначает админ.

## Фазы

1. ✅ **Фундамент:** схема БД + enums + RLS + FSM, Auth, каркасы мобилки и админки.
2. ✅ **Клиент:** поиск услуг по категориям, карточка мастера (рейтинг/услуги/отзывы),
   создание заявки (выбор даты/времени, адрес), список заказов + экран заказа с realtime, отмена.
3. ✅ **Мастер:** заявки по датам (расписание) + realtime, CRUD услуг, экран заказа с действиями
   FSM (принять/отклонить/в работу/завершить/оплачено), контакт клиента.
4. ✅ **Админка:** список заявок (фильтры по группам статусов) + назначение мастера по категории
   услуги (RPC `assign_master`), отмена/подтверждение оплаты, управление пользователями (бан),
   модерация мастеров и услуг. Мутации — Server Actions + `revalidatePath` (server-fetch в RSC).
5. ✅ **Realtime** (подписки на экранах, миграция `0011`) + **пуши FCM** (Edge Function FCM HTTP v1 +
   регистрация токенов в мобилке) — код готов; для боевой проверки нужны Firebase-проект и dev build.
6. ✅ **Отзывы** (форма после `done`/`paid` на экране заказа + показ в карточке мастера);
   осталось: полировка, тесты, деплой (мобилка — EAS, админка — Vercel).

> Навигация мобилки (Фазы 2–3): группы `(client)`/`(master)` — это Stack поверх вложенной
> группы `(tabs)`; детальные экраны (карточка мастера, создание/просмотр заказа, редактор услуги)
> открываются поверх вкладок с кнопкой «назад». Слой данных — `mobile/src/lib/api.ts`
> (батч-запросы вместо PostgREST-embed, чтобы чисто типизироваться под ручные типы).
> Редирект auth-gate ведёт на `/(client)/(tabs)` и `/(master)/(tabs)` (индекс вкладок).

> Запуск мобилки: **Expo Go не подойдёт** (SDK 56 новее, чем Go из стора) — для телефона нужен
> dev build (EAS). Для быстрой проверки на вебе: `web.output: "single"` (SPA, без SSR) → `npx expo
> start -c`, нажать `w`.

## Проверка (Фаза 1)

- `cd mobile && npx tsc --noEmit` и `cd admin && npx tsc --noEmit` — чисто.
- После `db push`: в SQL Editor проверь негативные кейсы RLS (client не видит чужие orders;
  нельзя выставить status напрямую; review нельзя создать на незавершённый заказ; не-admin
  не может сменить role) и переходы FSM (`assign_master` под admin → `order_events`).
- `npx expo start` (открывается экран входа), `npm run dev` в admin (редирект на `/login`).
