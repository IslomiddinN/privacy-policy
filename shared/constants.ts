// constants.ts — общие константы домена.

import type { UserRole } from "./database.types";

export const ROLES: UserRole[] = ["client", "master", "admin", "seller"];

export const ROLE_LABELS: Record<UserRole, string> = {
  client: "Клиент",
  master: "Мастер",
  admin: "Администратор",
  seller: "Продавец", // задел на будущее, в MVP не используется
};

// Роли, которым открыт вход в мобильное приложение.
export const MOBILE_ROLES: UserRole[] = ["client", "master"];

// deep-link scheme мобилки (см. app.config.ts).
export const APP_SCHEME = "tajfix";
