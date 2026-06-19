// Edge Function: notify-on-order-change
//
// Триггерится Database Webhook на таблице public.orders (INSERT + UPDATE).
// Определяет смену статуса и шлёт пуш нужному адресату через FCM HTTP v1.
//
// Точки уведомлений:
//   INSERT new      -> всем админам        («новая заявка»)
//   -> confirmed     -> назначенному мастеру («вам назначен заказ») — ГЛАВНЫЙ кейс
//   -> accepted      -> клиенту             («мастер принял»)
//   -> done          -> клиенту + админам   («работа завершена»)
//
// Секреты (только на сервере, через `supabase secrets set`):
//   WEBHOOK_SECRET      — общий секрет, валидируем источник вызова (заголовок x-webhook-secret)
//   FCM_SERVICE_ACCOUNT — JSON сервис-аккаунта Firebase (одной строкой)
//   FCM_PROJECT_ID      — id проекта Firebase (опционально; по умолчанию берётся из service account)
// SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY доступны в рантайме функции автоматически.

import { createClient } from "npm:@supabase/supabase-js@2";

type OrderRow = {
  id: string;
  client_id: string;
  master_id: string | null;
  status: string;
};

type WebhookPayload = {
  type: "INSERT" | "UPDATE" | "DELETE";
  table: string;
  schema: string;
  record: OrderRow | null;
  old_record: OrderRow | null;
};

type Notification = { title: string; body: string };
type Target = { userIds: string[]; notification: Notification; data: Record<string, string> };

type ServiceAccount = {
  client_email: string;
  private_key: string;
  project_id: string;
  token_uri?: string;
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const WEBHOOK_SECRET = Deno.env.get("WEBHOOK_SECRET");

const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
  auth: { persistSession: false },
});

// ---- определяем адресатов и текст по переходу ----------------------------

async function resolveTargets(payload: WebhookPayload): Promise<Target | null> {
  const order = payload.record;
  if (!order) return null;

  const prev = payload.old_record?.status ?? null;
  const next = order.status;
  const statusChanged = payload.type === "INSERT" || prev !== next;
  if (!statusChanged) return null;

  const data = { orderId: order.id, status: next };

  // INSERT новой заявки -> админам
  if (payload.type === "INSERT" && next === "new") {
    return {
      userIds: await adminIds(),
      notification: { title: "Новая заявка", body: "Поступила новая заявка — назначьте мастера." },
      data,
    };
  }

  switch (next) {
    case "confirmed": // назначен мастер -> пуш мастеру (главный кейс)
      return order.master_id
        ? {
          userIds: [order.master_id],
          notification: { title: "Новый заказ", body: "Вам назначен заказ. Откройте приложение." },
          data,
        }
        : null;

    case "accepted": // мастер принял -> пуш клиенту
      return {
        userIds: [order.client_id],
        notification: { title: "Мастер принял заказ", body: "Мастер принял вашу заявку." },
        data,
      };

    case "done": // работа завершена -> клиенту + админам
      return {
        userIds: [order.client_id, ...(await adminIds())],
        notification: { title: "Работа завершена", body: "Заказ выполнен. Подтвердите оплату." },
        data,
      };

    default:
      return null;
  }
}

async function adminIds(): Promise<string[]> {
  const { data, error } = await admin
    .from("profiles")
    .select("id")
    .eq("role", "admin")
    .eq("is_active", true);
  if (error) {
    console.error("adminIds error", error);
    return [];
  }
  return (data ?? []).map((r) => r.id as string);
}

async function tokensFor(userIds: string[]): Promise<string[]> {
  if (userIds.length === 0) return [];
  const { data, error } = await admin
    .from("devices")
    .select("fcm_token")
    .in("user_id", userIds);
  if (error) {
    console.error("tokensFor error", error);
    return [];
  }
  return (data ?? []).map((r) => r.fcm_token as string).filter(Boolean);
}

// ---- FCM HTTP v1 ---------------------------------------------------------

// base64url из строки или байтов.
function b64url(input: string | ArrayBuffer): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : new Uint8Array(input);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// PEM (PKCS#8) -> DER байты для importKey.
function pemToDer(pem: string): Uint8Array {
  const body = pem
    .replace(/-----BEGIN [^-]+-----/, "")
    .replace(/-----END [^-]+-----/, "")
    .replace(/\s+/g, "");
  const bin = atob(body);
  const der = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) der[i] = bin.charCodeAt(i);
  return der;
}

// OAuth2 access token из сервис-аккаунта (JWT-bearer grant). Кэшируем на время жизни isolate.
let cachedToken: { token: string; exp: number } | null = null;

async function getAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.exp - 60 > now) return cachedToken.token;

  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const header = { alg: "RS256", typ: "JWT" };
  const claims = {
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: tokenUri,
    iat: now,
    exp: now + 3600,
  };
  const unsigned = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(claims))}`;

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(sa.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  const jwt = `${unsigned}.${b64url(sig)}`;

  const res = await fetch(tokenUri, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) throw new Error(`oauth token ${res.status}: ${await res.text()}`);
  const json = await res.json();
  cachedToken = { token: json.access_token as string, exp: now + (json.expires_in ?? 3600) };
  return cachedToken.token;
}

async function sendPush(tokens: string[], n: Notification, data: Record<string, string>): Promise<number> {
  if (tokens.length === 0) return 0;

  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) {
    console.warn(`[notify] FCM_SERVICE_ACCOUNT не задан — пропуск отправки "${n.title}" (${tokens.length} устр.)`);
    return 0;
  }
  let sa: ServiceAccount;
  try {
    sa = JSON.parse(raw);
  } catch (e) {
    console.error("FCM_SERVICE_ACCOUNT parse error", e);
    return 0;
  }
  const projectId = Deno.env.get("FCM_PROJECT_ID") ?? sa.project_id;
  if (!projectId) {
    console.error("[notify] no FCM project id");
    return 0;
  }

  const accessToken = await getAccessToken(sa);
  const endpoint = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;
  let sent = 0;

  for (const token of tokens) {
    const res = await fetch(endpoint, {
      method: "POST",
      headers: { authorization: `Bearer ${accessToken}`, "content-type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: n.title, body: n.body },
          data,
          android: { priority: "high" },
        },
      }),
    });

    if (res.ok) {
      sent++;
      continue;
    }
    const errText = await res.text();
    console.error(`[notify] FCM ${res.status} for ${token.slice(0, 12)}…: ${errText}`);
    // Токен больше не действителен -> удаляем из devices, чтобы не слать впустую.
    if (res.status === 404 || /UNREGISTERED/.test(errText)) {
      await admin.from("devices").delete().eq("fcm_token", token);
    }
  }
  return sent;
}

// ---- HTTP handler --------------------------------------------------------

Deno.serve(async (req) => {
  // Валидация источника: DB webhook должен слать заголовок x-webhook-secret.
  if (WEBHOOK_SECRET && req.headers.get("x-webhook-secret") !== WEBHOOK_SECRET) {
    return new Response("forbidden", { status: 401 });
  }

  let payload: WebhookPayload;
  try {
    payload = await req.json();
  } catch {
    return new Response("bad request", { status: 400 });
  }

  if (payload.table !== "orders") {
    return new Response(JSON.stringify({ skipped: "not orders table" }), {
      headers: { "content-type": "application/json" },
    });
  }

  const target = await resolveTargets(payload);
  if (!target) {
    return new Response(JSON.stringify({ skipped: "no notification for this change" }), {
      headers: { "content-type": "application/json" },
    });
  }

  const tokens = await tokensFor(target.userIds);
  const sent = await sendPush(tokens, target.notification, target.data);

  return new Response(
    JSON.stringify({ ok: true, recipients: target.userIds.length, devices: tokens.length, sent }),
    { headers: { "content-type": "application/json" } },
  );
});
