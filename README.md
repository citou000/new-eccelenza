# Eccelenza Admin

Eccelenza is a multi-tenant optical business application built with React, TypeScript, Supabase Auth, and PostgreSQL. Supabase migrations are the source of truth for business data and authorization; frontend route guards are additional UX boundaries, not substitutes for row-level security.

## Architecture

The frontend uses membership-scoped stores, role-aware routes, typed data services, database RPCs for protected mutations, and local-only development URL validation.

Current code is organized pragmatically:

```text
src/
  components/       shared UI and route guards
  context/          authentication and active workspace state
  features/
    stores/         store settings
    orders/         client order entry
  hooks/            shared state and realtime coordination
  layouts/          authenticated workspace shell
  pages/            route-level workflows
  services/         Supabase data access and workflow calls
  types/            application and database types
  utils/            shared transformations and Supabase client
supabase/
  functions/        authenticated Edge Function workflows
  migrations/       ordered PostgreSQL schema, authorization, and RPC changes
  seed.sql          intentionally empty of user and tenant fixtures
```

### Store and membership model

`stores` is the single business entity; each store operates independently. A `profiles` row represents a person. `store_memberships` associates Auth users with stores and holds their roles. Users can belong to multiple stores.

```text
store
  ├── store_memberships (store_owner, store_admin, stock_manager, order_manager)
  ├── store_stock and stock_movements
  ├── clients ── client_store_assignments (append-only current store history)
  └── orders ── client_id + store_id fixed at creation
```

`clients` are separate from Auth users through `owner_user_id`. Client transfers only close and open `client_store_assignments`; existing orders keep their original `store_id`. Product catalog tables (`lens_products`, `lens_product_treatments`, `treatments`) remain shared across stores.

### Authorization summary

| Role            | Scope and principal capabilities                                                                               |
| --------------- | -------------------------------------------------------------------------------------------------------------- |
| `store_owner`   | Full access to the store: settings, team, clients, stock and orders.                                           |
| `store_admin`   | Full access to the store: settings, team, clients, stock and orders.                                           |
| `stock_manager` | Manage stock and stock movements for the assigned store only.                                                  |
| `order_manager` | Manage orders for the assigned store only.                                                                     |
| client owner    | Access their own client account and orders. The responsible store is resolved by the database, not the client. |

RLS is enabled on exposed business tables. PostgREST exposes only `public` and `graphql_public`; the private schema is not an API schema. Private `SECURITY DEFINER` helpers check authentication, active memberships, and store scope. Edge Function delegates are explicitly service-role-only, so their private implementations and tables remain unexposed. Order placement records the current responsible store and stock movements transactionally; existing orders retain their store if the client is transferred.

## Registration and account workflows

- Public store signup passes `store_name` to Supabase Auth. The Auth database trigger creates the profile, store, and `store_owner` membership atomically using the newly created Auth user ID. There is no global administrator or first-store bootstrap.
- A store administrator provisions a client and its owner account via a server-side Edge Function. The generated initial password is never persisted; the authorized administrator receives the credentials once. Clients can sign in immediately and change their password voluntarily in account settings.
- Store teammate invitations use Supabase Auth invitations and a stored, store-scoped invitation with a role selected by the inviter (`store_admin`, `stock_manager`, or `order_manager`). Membership is created only on acceptance; pending, accepted, expired, and revoked states are represented.
- Store owners and administrators land on their store workspace after authentication. Store teammates go to their permitted module, and clients to their order workspace; no account type has a mandatory password-change gate.

## Migrations

Apply migrations in timestamp order; do not import the previous database schema or production data.

1. `20261214090000_core_organizations_and_memberships.sql` — organizations, profiles, memberships, signup initialization.
2. `20261214100000_organization_subtypes_and_access_workflows.sql` — branches, clients, assignment history, invitations, provisioning state.
3. `20261214110000_branch_inventory_and_order_foundation.sql` — lens references, branch stock, movements, orders, prescriptions.
4. `20261214120000_authorization_and_rls.sql` — authorization helpers, RLS policies, and access grants.
5. `20261214130000_authorized_mutations_and_order_transactions.sql` — integrity guards and authorized transactional RPCs.
6. `20261214140000_order_treatment_lookup_fix.sql` — corrects order treatment lookup and provisioning RPC result typing.
7. `20261214150000_enable_order_realtime.sql` — enables the order-change publication used by order views.
8. `20261214170000_service_rpc_boundary.sql` — adds service-role-only public delegates, keeping `private` out of PostgREST's exposed schemas.
9. `20261214180000_remove_forced_password_change.sql` — removes mandatory password-change state, RPCs, and provisioning writes without changing the private-schema exposure boundary.
10. `20261218090000_stores_architecture.sql` — replaces organizations/branches with `stores`, `store_memberships`, `clients`, `client_store_assignments`, `store_invitations`, and `store_stock`, migrates existing data and preserves order history.
11. `20261229120000_lens_batch_import.sql` — adds `add_store_lens_products_batch` for the CSV lens import: one transaction, server-side revalidation, and quantity added to the existing store stock.
12. `20261230130000_lens_csv_import_format.sql` — new CSV format (`type_of_lens,side_of_eye,treatments,SPH,CYL,ADD,QTE`): nullable refraction index for CSV lenses, movement source and source file, batch RPC rewritten.
13. `20261230140000_lens_treatment_aliases.sql` — treatment `aliases` column, missing CSV component codes (`HMC`, `ASP`, `SHMC`), batch RPC matches codes, labels and aliases.

`supabase/seed.sql` intentionally creates no accounts, tenants, or business data. Create local stores through public signup. Add only explicitly approved non-production reference fixtures if needed.

## Local development

The `.env` file is user-managed and must remain local and ignored by Git. Configure only the public frontend values there; `.env.example` contains placeholder values:

```dotenv
VITE_SUPABASE_URL=http://127.0.0.1:54321
VITE_SUPABASE_PUBLISHABLE_KEY=your-local-publishable-or-anon-key
```

The frontend refuses to start without these values and, in development mode, rejects any non-local Supabase hostname. Never put a service-role key in frontend variables.

Prerequisites: Node.js and the project package manager, Docker, and the Supabase CLI. Start the new local Supabase stack and apply migrations using only local commands:

```sh
vp install
supabase start
supabase migration up --local
supabase functions serve
vp run dev
```

Use the local Supabase API URL and publishable/anon key shown by the local CLI for the frontend configuration. Supabase Auth email is configured without confirmation for local development; invitations can be inspected through the local Inbucket/Mailpit UI at `http://127.0.0.1:54324`. Do not run `supabase link`, `supabase db push`, remote migration commands, or `supabase functions deploy` for this project. The migration command is non-destructive; do not reset a database containing data you need.

Run the authentication-policy integration check against local Supabase with:

```sh
supabase test db supabase/tests/auth_password_policy.sql
```

Local application checks:

```sh
vp check
vp test
vp build
```

## Scope and verification notes

The current implementation establishes the stores schema, signup path, store workspace administration, account settings, store/client/team workflows, store-specific inventory, and order/prescription foundations. It intentionally does not implement store stock transfers or configurable permissions.

Migration SQL and Edge Functions must be exercised against the user's fresh local Supabase stack before relying on them. Automated database integration tests for tenant isolation, concurrent stock allocation, invitations, and provisioning recovery are not included yet; frontend unit tests do not establish those database guarantees. No production Supabase project or remote database should be used for validation.
