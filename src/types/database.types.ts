export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[];

export type Database = {
  graphql_public: {
    Tables: {
      [_ in never]: never;
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      graphql: {
        Args: { extensions?: Json; operationName?: string; query?: string; variables?: Json };
        Returns: Json;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  public: {
    Tables: {
      client_store_assignments: {
        Row: {
          assigned_at: string;
          assigned_by: string | null;
          client_id: string;
          ended_at: string | null;
          id: string;
          store_id: string;
        };
        ComputedFields: never;
        Insert: {
          assigned_at?: string;
          assigned_by?: string | null;
          client_id: string;
          ended_at?: string | null;
          id?: string;
          store_id: string;
        };
        Update: {
          assigned_at?: string;
          assigned_by?: string | null;
          client_id?: string;
          ended_at?: string | null;
          id?: string;
          store_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "client_store_assignments_client_id_fkey";
            columns: ["client_id"];
            isOneToOne: false;
            referencedRelation: "clients";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "client_store_assignments_store_id_fkey";
            columns: ["store_id"];
            isOneToOne: false;
            referencedRelation: "stores";
            referencedColumns: ["id"];
          },
        ];
      };
      clients: {
        Row: {
          address: string | null;
          business_contact_email: string;
          business_information: NonNullable<Json>;
          contact_phone: string | null;
          country_code: string | null;
          created_at: string;
          id: string;
          locality: string | null;
          name: string;
          owner_user_id: string | null;
          postal_code: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          address?: string | null;
          business_contact_email: string;
          business_information?: NonNullable<Json>;
          contact_phone?: string | null;
          country_code?: string | null;
          created_at?: string;
          id?: string;
          locality?: string | null;
          name: string;
          owner_user_id?: string | null;
          postal_code?: string | null;
          updated_at?: string;
        };
        Update: {
          address?: string | null;
          business_contact_email?: string;
          business_information?: NonNullable<Json>;
          contact_phone?: string | null;
          country_code?: string | null;
          created_at?: string;
          id?: string;
          locality?: string | null;
          name?: string;
          owner_user_id?: string | null;
          postal_code?: string | null;
          updated_at?: string;
        };
        Relationships: [];
      };
      lens_product_treatments: {
        Row: {
          lens_product_id: string;
          treatment_id: number;
        };
        ComputedFields: never;
        Insert: {
          lens_product_id: string;
          treatment_id: number;
        };
        Update: {
          lens_product_id?: string;
          treatment_id?: number;
        };
        Relationships: [
          {
            foreignKeyName: "lens_product_treatments_lens_product_id_fkey";
            columns: ["lens_product_id"];
            isOneToOne: false;
            referencedRelation: "lens_products";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "lens_product_treatments_treatment_id_fkey";
            columns: ["treatment_id"];
            isOneToOne: false;
            referencedRelation: "treatments";
            referencedColumns: ["id"];
          },
        ];
      };
      lens_products: {
        Row: {
          addition: number | null;
          axis: number | null;
          created_at: string;
          cylinder: number;
          id: string;
          lens_type: string;
          refraction_index: number;
          side_of_eye: string;
          sphere: number;
        };
        ComputedFields: never;
        Insert: {
          addition?: number | null;
          axis?: number | null;
          created_at?: string;
          cylinder?: number;
          id?: string;
          lens_type: string;
          refraction_index: number;
          side_of_eye: string;
          sphere: number;
        };
        Update: {
          addition?: number | null;
          axis?: number | null;
          created_at?: string;
          cylinder?: number;
          id?: string;
          lens_type?: string;
          refraction_index?: number;
          side_of_eye?: string;
          sphere?: number;
        };
        Relationships: [];
      };
      order_item_treatments: {
        Row: {
          order_item_id: string;
          treatment_id: number;
        };
        ComputedFields: never;
        Insert: {
          order_item_id: string;
          treatment_id: number;
        };
        Update: {
          order_item_id?: string;
          treatment_id?: number;
        };
        Relationships: [
          {
            foreignKeyName: "order_item_treatments_order_item_id_fkey";
            columns: ["order_item_id"];
            isOneToOne: false;
            referencedRelation: "order_items";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "order_item_treatments_treatment_id_fkey";
            columns: ["treatment_id"];
            isOneToOne: false;
            referencedRelation: "treatments";
            referencedColumns: ["id"];
          },
        ];
      };
      order_items: {
        Row: {
          created_at: string;
          id: string;
          is_backorder: boolean;
          lens_design: string | null;
          lens_type: string;
          mount_height: number | null;
          order_id: string;
          quantity: number;
          refraction_index: number;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          is_backorder?: boolean;
          lens_design?: string | null;
          lens_type: string;
          mount_height?: number | null;
          order_id: string;
          quantity: number;
          refraction_index: number;
        };
        Update: {
          created_at?: string;
          id?: string;
          is_backorder?: boolean;
          lens_design?: string | null;
          lens_type?: string;
          mount_height?: number | null;
          order_id?: string;
          quantity?: number;
          refraction_index?: number;
        };
        Relationships: [
          {
            foreignKeyName: "order_items_order_id_fkey";
            columns: ["order_id"];
            isOneToOne: false;
            referencedRelation: "orders";
            referencedColumns: ["id"];
          },
        ];
      };
      order_prescriptions: {
        Row: {
          addition: number | null;
          axis: number | null;
          cylinder: number;
          id: string;
          order_item_id: string;
          side_of_eye: string;
          sphere: number;
          stock_lens_product_id: string | null;
        };
        ComputedFields: never;
        Insert: {
          addition?: number | null;
          axis?: number | null;
          cylinder?: number;
          id?: string;
          order_item_id: string;
          side_of_eye: string;
          sphere: number;
          stock_lens_product_id?: string | null;
        };
        Update: {
          addition?: number | null;
          axis?: number | null;
          cylinder?: number;
          id?: string;
          order_item_id?: string;
          side_of_eye?: string;
          sphere?: number;
          stock_lens_product_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "order_prescriptions_order_item_id_fkey";
            columns: ["order_item_id"];
            isOneToOne: false;
            referencedRelation: "order_items";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "order_prescriptions_stock_lens_product_id_fkey";
            columns: ["stock_lens_product_id"];
            isOneToOne: false;
            referencedRelation: "lens_products";
            referencedColumns: ["id"];
          },
        ];
      };
      orders: {
        Row: {
          client_id: string;
          created_at: string;
          created_by: string;
          customer_name: string | null;
          customer_phone: string | null;
          delivered_at: string | null;
          id: string;
          processing_started_at: string | null;
          processing_started_by: string | null;
          reference: string | null;
          status: string;
          store_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          client_id: string;
          created_at?: string;
          created_by: string;
          customer_name?: string | null;
          customer_phone?: string | null;
          delivered_at?: string | null;
          id?: string;
          processing_started_at?: string | null;
          processing_started_by?: string | null;
          reference?: string | null;
          status?: string;
          store_id: string;
          updated_at?: string;
        };
        Update: {
          client_id?: string;
          created_at?: string;
          created_by?: string;
          customer_name?: string | null;
          customer_phone?: string | null;
          delivered_at?: string | null;
          id?: string;
          processing_started_at?: string | null;
          processing_started_by?: string | null;
          reference?: string | null;
          status?: string;
          store_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "orders_client_id_fkey";
            columns: ["client_id"];
            isOneToOne: false;
            referencedRelation: "clients";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "orders_store_id_fkey";
            columns: ["store_id"];
            isOneToOne: false;
            referencedRelation: "stores";
            referencedColumns: ["id"];
          },
        ];
      };
      profiles: {
        Row: {
          created_at: string;
          full_name: string;
          id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          full_name?: string;
          id: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          full_name?: string;
          id?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      stock_movements: {
        Row: {
          created_at: string;
          created_by: string | null;
          id: string;
          lens_product_id: string;
          movement_type: string;
          order_id: string | null;
          quantity_after: number;
          quantity_change: number;
          reason: string;
          requested_quantity: number;
          store_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          created_by?: string | null;
          id?: string;
          lens_product_id: string;
          movement_type: string;
          order_id?: string | null;
          quantity_after: number;
          quantity_change: number;
          reason: string;
          requested_quantity?: number;
          store_id: string;
        };
        Update: {
          created_at?: string;
          created_by?: string | null;
          id?: string;
          lens_product_id?: string;
          movement_type?: string;
          order_id?: string | null;
          quantity_after?: number;
          quantity_change?: number;
          reason?: string;
          requested_quantity?: number;
          store_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "stock_movements_lens_product_id_fkey";
            columns: ["lens_product_id"];
            isOneToOne: false;
            referencedRelation: "lens_products";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "stock_movements_order_id_fkey";
            columns: ["order_id"];
            isOneToOne: false;
            referencedRelation: "orders";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "stock_movements_store_id_fkey";
            columns: ["store_id"];
            isOneToOne: false;
            referencedRelation: "stores";
            referencedColumns: ["id"];
          },
        ];
      };
      store_invitations: {
        Row: {
          accepted_at: string | null;
          auth_user_id: string | null;
          created_at: string;
          delivery_state: string;
          expires_at: string;
          id: string;
          invited_by: string;
          invited_email: string;
          request_key: string;
          revoked_at: string | null;
          role: string;
          status: string;
          store_id: string;
        };
        ComputedFields: never;
        Insert: {
          accepted_at?: string | null;
          auth_user_id?: string | null;
          created_at?: string;
          delivery_state?: string;
          expires_at: string;
          id?: string;
          invited_by: string;
          invited_email: string;
          request_key: string;
          revoked_at?: string | null;
          role: string;
          status?: string;
          store_id: string;
        };
        Update: {
          accepted_at?: string | null;
          auth_user_id?: string | null;
          created_at?: string;
          delivery_state?: string;
          expires_at?: string;
          id?: string;
          invited_by?: string;
          invited_email?: string;
          request_key?: string;
          revoked_at?: string | null;
          role?: string;
          status?: string;
          store_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "store_invitations_store_id_fkey";
            columns: ["store_id"];
            isOneToOne: false;
            referencedRelation: "stores";
            referencedColumns: ["id"];
          },
        ];
      };
      store_memberships: {
        Row: {
          created_at: string;
          id: string;
          role: string;
          status: string;
          store_id: string;
          updated_at: string;
          user_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          role: string;
          status?: string;
          store_id: string;
          updated_at?: string;
          user_id: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          role?: string;
          status?: string;
          store_id?: string;
          updated_at?: string;
          user_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "store_memberships_store_id_fkey";
            columns: ["store_id"];
            isOneToOne: false;
            referencedRelation: "stores";
            referencedColumns: ["id"];
          },
        ];
      };
      store_stock: {
        Row: {
          id: string;
          lens_product_id: string;
          quantity_on_hand: number;
          store_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          id?: string;
          lens_product_id: string;
          quantity_on_hand?: number;
          store_id: string;
          updated_at?: string;
        };
        Update: {
          id?: string;
          lens_product_id?: string;
          quantity_on_hand?: number;
          store_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "store_stock_lens_product_id_fkey";
            columns: ["lens_product_id"];
            isOneToOne: false;
            referencedRelation: "lens_products";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "store_stock_store_id_fkey";
            columns: ["store_id"];
            isOneToOne: false;
            referencedRelation: "stores";
            referencedColumns: ["id"];
          },
        ];
      };
      stores: {
        Row: {
          address: string | null;
          contact_email: string | null;
          contact_phone: string | null;
          country_code: string | null;
          created_at: string;
          currency_code: string | null;
          id: string;
          is_active: boolean;
          locality: string | null;
          name: string;
          postal_code: string | null;
          timezone: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          address?: string | null;
          contact_email?: string | null;
          contact_phone?: string | null;
          country_code?: string | null;
          created_at?: string;
          currency_code?: string | null;
          id?: string;
          is_active?: boolean;
          locality?: string | null;
          name: string;
          postal_code?: string | null;
          timezone?: string | null;
          updated_at?: string;
        };
        Update: {
          address?: string | null;
          contact_email?: string | null;
          contact_phone?: string | null;
          country_code?: string | null;
          created_at?: string;
          currency_code?: string | null;
          id?: string;
          is_active?: boolean;
          locality?: string | null;
          name?: string;
          postal_code?: string | null;
          timezone?: string | null;
          updated_at?: string;
        };
        Relationships: [];
      };
      treatments: {
        Row: {
          aliases: string[];
          code: string;
          id: number;
          is_selectable: boolean;
          label: string;
        };
        ComputedFields: never;
        Insert: {
          aliases?: string[];
          code: string;
          id?: number;
          is_selectable?: boolean;
          label: string;
        };
        Update: {
          aliases?: string[];
          code?: string;
          id?: number;
          is_selectable?: boolean;
          label?: string;
        };
        Relationships: [];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      accept_store_invitation: { Args: { p_invitation_id: string }; Returns: string };
      add_store_lens_product: {
        Args: {
          p_addition: number;
          p_axis: number;
          p_cylinder: number;
          p_lens_type: string;
          p_opening_quantity: number;
          p_refraction_index: number;
          p_side_of_eye: string;
          p_sphere: number;
          p_store_id: string;
          p_treatment_ids: number[];
        };
        Returns: string;
      };
      add_store_lens_products_batch: {
        Args: { p_rows: Json; p_source_file?: string; p_store_id: string };
        Returns: Json;
      };
      adjust_store_stock: {
        Args: {
          p_lens_product_id: string;
          p_movement_type: string;
          p_quantity: number;
          p_reason: string;
          p_store_id: string;
        };
        Returns: number;
      };
      assign_client_to_store: {
        Args: { p_client_id: string; p_store_id: string };
        Returns: string;
      };
      complete_order_delivery: { Args: { p_order_id: string }; Returns: string };
      create_client_from_store: {
        Args: {
          p_business_contact_email: string;
          p_name: string;
          p_provisioning_key: string;
          p_store_id: string;
        };
        Returns: string;
      };
      create_store: { Args: { p_name: string }; Returns: string };
      create_store_invitation: {
        Args: {
          p_expires_at: string;
          p_invited_email: string;
          p_request_key: string;
          p_role: string;
          p_store_id: string;
        };
        Returns: string;
      };
      debug_auth_context: { Args: Record<PropertyKey, never>; Returns: Json };
      expire_store_invitations: { Args: { p_store_id: string }; Returns: number };
      get_store_lenses: {
        Args: { p_store_id: string };
        Returns: {
          addition: number | null;
          axis: number | null;
          cylinder: number | null;
          id: string;
          lens_type: string;
          quantity_on_hand: number;
          refraction_index: number | null;
          side_of_eye: string;
          sphere: number;
          treatment_labels: string[];
        }[];
      };
      place_client_order: {
        Args: {
          p_client_id: string;
          p_customer_name: string;
          p_customer_phone: string;
          p_items: Json;
          p_reference: string;
        };
        Returns: string;
      };
      revoke_store_invitation: { Args: { p_invitation_id: string }; Returns: undefined };
      service_claim_client_provisioning: {
        Args: { p_claim_token: string; p_provisioning_key: string };
        Returns: {
          auth_user_id: string;
          client_id: string;
          login_email: string;
          owner_full_name: string;
          status: string;
        }[];
      };
      service_complete_client_provisioning: {
        Args: { p_auth_user_id: string; p_claim_token: string; p_provisioning_key: string };
        Returns: string;
      };
      service_find_client_provisioning_auth_user: {
        Args: { p_provisioning_key: string };
        Returns: {
          auth_user_id: string;
          email: string;
        }[];
      };
      service_get_client_provisioning_key: { Args: { p_client_id: string }; Returns: string };
      service_mark_client_credential_issued: {
        Args: {
          p_claim_token: string;
          p_credential_generation: number;
          p_provisioning_key: string;
        };
        Returns: undefined;
      };
      service_record_invitation_delivery: {
        Args: { p_delivery_state: string; p_invitation_id: string };
        Returns: undefined;
      };
      service_release_client_credential_claim: {
        Args: { p_claim_token: string; p_provisioning_key: string };
        Returns: undefined;
      };
      service_release_client_provisioning_claim: {
        Args: { p_claim_token: string; p_provisioning_key: string };
        Returns: undefined;
      };
      service_start_client_credential_reissue: {
        Args: { p_claim_token: string; p_provisioning_key: string };
        Returns: {
          auth_user_id: string;
          credential_generation: number;
          login_email: string;
          owner_full_name: string;
        }[];
      };
      start_order_processing: { Args: { p_order_id: string }; Returns: string };
      update_client_details: {
        Args: {
          p_address: string;
          p_business_contact_email: string;
          p_business_information: Json;
          p_client_id: string;
          p_contact_phone: string;
          p_country_code: string;
          p_locality: string;
          p_name: string;
          p_postal_code: string;
        };
        Returns: undefined;
      };
      update_pending_client_provisioning: {
        Args: {
          p_business_contact_email: string;
          p_name: string;
          p_provisioning_key: string;
          p_store_id: string;
        };
        Returns: string;
      };
      update_store_details: {
        Args: {
          p_address: string;
          p_contact_email: string;
          p_contact_phone: string;
          p_country_code: string;
          p_currency_code: string;
          p_locality: string;
          p_name: string;
          p_postal_code: string;
          p_store_id: string;
          p_timezone: string;
        };
        Returns: undefined;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
};

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">;

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">];

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R;
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R;
      }
      ? R
      : never
    : never;

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I;
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I;
      }
      ? I
      : never
    : never;

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U;
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U;
      }
      ? U
      : never
    : never;

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never;

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never;

export const Constants = {
  graphql_public: {
    Enums: {},
  },
  public: {
    Enums: {},
  },
} as const;
