// database.types.ts
// Ручные типы под схему БД (источник правды для приложений).
// Позже можно заменить на сгенерированные: `npx supabase gen types typescript --linked`.

export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[];

export type UserRole = "client" | "master" | "admin" | "seller";
export type OrderStatus =
  | "new"
  | "confirmed"
  | "accepted"
  | "in_progress"
  | "done"
  | "paid"
  | "declined"
  | "cancelled";
export type PaymentMethod = "cash";
export type PaymentStatus = "pending" | "paid";

export interface Database {
  public: {
    Tables: {
      profiles: {
        Row: {
          id: string;
          role: UserRole;
          full_name: string | null;
          phone: string | null;
          avatar_url: string | null;
          is_active: boolean;
          created_at: string;
        };
        Insert: {
          id: string;
          role?: UserRole;
          full_name?: string | null;
          phone?: string | null;
          avatar_url?: string | null;
          is_active?: boolean;
          created_at?: string;
        };
        Update: Partial<Database["public"]["Tables"]["profiles"]["Insert"]>;
        Relationships: [];
      };
      categories: {
        Row: { id: string; name: string; slug: string; icon: string | null; created_at: string };
        Insert: { id?: string; name: string; slug: string; icon?: string | null; created_at?: string };
        Update: Partial<Database["public"]["Tables"]["categories"]["Insert"]>;
        Relationships: [];
      };
      services: {
        Row: {
          id: string;
          master_id: string;
          category_id: string | null;
          title: string;
          description: string | null;
          price: number | null;
          duration_min: number | null;
          is_active: boolean;
          created_at: string;
        };
        Insert: {
          id?: string;
          master_id: string;
          category_id?: string | null;
          title: string;
          description?: string | null;
          price?: number | null;
          duration_min?: number | null;
          is_active?: boolean;
          created_at?: string;
        };
        Update: Partial<Database["public"]["Tables"]["services"]["Insert"]>;
        Relationships: [];
      };
      orders: {
        Row: {
          id: string;
          client_id: string;
          master_id: string | null;
          service_id: string | null;
          status: OrderStatus;
          address: string | null;
          scheduled_at: string | null;
          note: string | null;
          price: number | null;
          payment_method: PaymentMethod;
          payment_status: PaymentStatus;
          created_at: string;
          updated_at: string;
        };
        Insert: {
          id?: string;
          client_id: string;
          master_id?: string | null;
          service_id?: string | null;
          status?: OrderStatus;
          address?: string | null;
          scheduled_at?: string | null;
          note?: string | null;
          price?: number | null;
          payment_method?: PaymentMethod;
          payment_status?: PaymentStatus;
          created_at?: string;
          updated_at?: string;
        };
        Update: Partial<Database["public"]["Tables"]["orders"]["Insert"]>;
        Relationships: [];
      };
      order_events: {
        Row: {
          id: string;
          order_id: string;
          from_status: OrderStatus | null;
          to_status: OrderStatus | null;
          actor_id: string | null;
          created_at: string;
        };
        Insert: {
          id?: string;
          order_id: string;
          from_status?: OrderStatus | null;
          to_status?: OrderStatus | null;
          actor_id?: string | null;
          created_at?: string;
        };
        Update: Partial<Database["public"]["Tables"]["order_events"]["Insert"]>;
        Relationships: [];
      };
      devices: {
        Row: {
          id: string;
          user_id: string;
          fcm_token: string;
          platform: "ios" | "android" | null;
          updated_at: string;
          created_at: string;
        };
        Insert: {
          id?: string;
          user_id: string;
          fcm_token: string;
          platform?: "ios" | "android" | null;
          updated_at?: string;
          created_at?: string;
        };
        Update: Partial<Database["public"]["Tables"]["devices"]["Insert"]>;
        Relationships: [];
      };
      reviews: {
        Row: {
          id: string;
          order_id: string;
          client_id: string;
          master_id: string;
          rating: number;
          comment: string | null;
          created_at: string;
        };
        Insert: {
          id?: string;
          order_id: string;
          client_id: string;
          master_id: string;
          rating: number;
          comment?: string | null;
          created_at?: string;
        };
        Update: Partial<Database["public"]["Tables"]["reviews"]["Insert"]>;
        Relationships: [];
      };
    };
    Views: Record<never, never>;
    Functions: {
      is_admin: { Args: Record<never, never>; Returns: boolean };
      assign_master: {
        Args: { p_order_id: string; p_master_id: string };
        Returns: Database["public"]["Tables"]["orders"]["Row"];
      };
      change_order_status: {
        Args: { p_order_id: string; p_to_status: OrderStatus };
        Returns: Database["public"]["Tables"]["orders"]["Row"];
      };
    };
    Enums: {
      user_role: UserRole;
      order_status: OrderStatus;
      payment_method: PaymentMethod;
      payment_status: PaymentStatus;
    };
    CompositeTypes: Record<never, never>;
  };
}

// Удобные алиасы строк таблиц.
export type Profile = Database["public"]["Tables"]["profiles"]["Row"];
export type Category = Database["public"]["Tables"]["categories"]["Row"];
export type Service = Database["public"]["Tables"]["services"]["Row"];
export type Order = Database["public"]["Tables"]["orders"]["Row"];
export type OrderEvent = Database["public"]["Tables"]["order_events"]["Row"];
export type Device = Database["public"]["Tables"]["devices"]["Row"];
export type Review = Database["public"]["Tables"]["reviews"]["Row"];
