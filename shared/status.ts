// status.ts
// Зеркало серверного конечного автомата (миграция 0009) для UI:
// какие действия показывать кнопками. ИСТОЧНИК ПРАВДЫ — сервер; здесь только подсказка для UI.

import type { OrderStatus, UserRole } from "./database.types";

export const ORDER_STATUS_LABELS: Record<OrderStatus, string> = {
  new: "Новая",
  confirmed: "Назначен мастер",
  accepted: "Принят",
  in_progress: "В работе",
  done: "Выполнен",
  paid: "Оплачен",
  declined: "Отклонён",
  cancelled: "Отменён",
};

// Цвет-метка статуса (Tailwind-friendly семантика; конкретику решает UI).
export const ORDER_STATUS_TONE: Record<OrderStatus, "info" | "warning" | "progress" | "success" | "danger"> = {
  new: "info",
  confirmed: "warning",
  accepted: "progress",
  in_progress: "progress",
  done: "success",
  paid: "success",
  declined: "danger",
  cancelled: "danger",
};

export type OrderAction = {
  to: OrderStatus;
  label: string;
  by: UserRole[]; // кто может инициировать
  via: "assign_master" | "change_order_status";
};

// Полная карта допустимых переходов. Совпадает с проверками в RPC (0009).
export const ORDER_TRANSITIONS: Record<OrderStatus, OrderAction[]> = {
  new: [
    { to: "confirmed", label: "Назначить мастера", by: ["admin"], via: "assign_master" },
    { to: "cancelled", label: "Отменить", by: ["client", "admin"], via: "change_order_status" },
  ],
  confirmed: [
    { to: "accepted", label: "Принять", by: ["master"], via: "change_order_status" },
    { to: "declined", label: "Отклонить", by: ["master"], via: "change_order_status" },
    { to: "cancelled", label: "Отменить", by: ["client", "admin"], via: "change_order_status" },
  ],
  accepted: [
    { to: "in_progress", label: "Начать работу", by: ["master"], via: "change_order_status" },
  ],
  in_progress: [
    { to: "done", label: "Завершить", by: ["master"], via: "change_order_status" },
  ],
  done: [
    { to: "paid", label: "Оплата получена", by: ["master", "admin"], via: "change_order_status" },
  ],
  paid: [],
  declined: [
    { to: "confirmed", label: "Переназначить мастера", by: ["admin"], via: "assign_master" },
  ],
  cancelled: [],
};

// Какие действия доступны данной роли из текущего статуса.
export function actionsFor(status: OrderStatus, role: UserRole): OrderAction[] {
  return (ORDER_TRANSITIONS[status] ?? []).filter((a) => a.by.includes(role));
}

export const ACTIVE_ORDER_STATUSES: OrderStatus[] = [
  "new",
  "confirmed",
  "accepted",
  "in_progress",
  "done",
];
export const CLOSED_ORDER_STATUSES: OrderStatus[] = ["paid", "declined", "cancelled"];

// Можно ли оставить отзыв (после выполнения).
export function canReview(status: OrderStatus): boolean {
  return status === "done" || status === "paid";
}
