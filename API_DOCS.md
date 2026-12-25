# FinanceApp — Rails API Documentation

> **Repo**: `financeapp_backend` (Ruby on Rails + PostgreSQL)
> **Base path**: `/api/v1/` (JSON only, `defaults: { format: :json }`)
> **Auth**: JWT access token, `Authorization: Bearer <jwt>`
> **Source of truth**: `RAILS_BACKEND_PLAN.md` §5 API Design, §6 Authentication & Security, §4 Sync Strategy

This document is the contract the mobile app (Android) and web dashboard implement against. Keep it in sync with the Rails controllers — if an endpoint changes, update this file in the same PR.

---

## Table of Contents

1. [Conventions](#1-conventions)
2. [Authentication](#2-authentication)
   - [POST /api/v1/auth/login](#post-apiv1authlogin)
   - [POST /api/v1/auth/logout](#post-apiv1authlogout)
   - [POST /api/v1/auth/password-change](#post-apiv1authpassword-change)
3. [Sync](#3-sync)
   - [POST /api/v1/sync (upload)](#post-apiv1sync-upload)
   - [GET /api/v1/sync (download)](#get-apiv1sync-download)
4. [System Configs](#4-system-configs)
5. [Resource CRUD](#5-resource-crud)
   - [Members](#members)
   - [Savings Accounts](#savings-accounts)
   - [Savings Transactions](#savings-transactions)
   - [Loans](#loans)
   - [Loan Repayments](#loan-repayments)
   - [Group Accounts](#group-accounts)
   - [Group Transactions](#group-transactions)
   - [Audit Logs](#audit-logs)
6. [Response Envelope](#6-response-envelope)
7. [Error Format & Error Codes](#7-error-format--error-codes)
8. [Role-Based Access Rules](#8-role-based-access-rules)
9. [Sync Protocol Summary](#9-sync-protocol-summary)

---

## 1. Conventions

- All request/response bodies are JSON.
- Records are referenced by `public_id` (UUID) in URLs and payloads, never internal Postgres serial IDs.
- All timestamps are ISO 8601 UTC, e.g. `2026-11-08T10:15:00Z`.
- Soft deletes only: `deleted_at` is set instead of hard deletion; tombstones propagate via sync.
- Optimistic locking via `lock_version` on mutable records; stale updates return HTTP 409.

---

## 2. Authentication

Mobile API authentication is JWT-based. The access token is issued on login, valid for 24 hours, and sent on every request as:

```
Authorization: Bearer <jwt>
```

All API controllers (`Api::V1::ApplicationController`) run `before_action :authenticate_api!`, which returns JSON `401 { error: { code: "unauthenticated", message: "Login required" } }` when no valid token is present. `POST /api/v1/auth/login` is the only unauthenticated endpoint.

### POST /api/v1/auth/login

Authenticate a user and issue a JWT access token. No auth required (rate-limited in production).

**Request**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `email` | string | Yes | User email / login identifier |
| `password` | string | Yes | User password |

```http
POST /api/v1/auth/login
Content-Type: application/json

{ "email": "kiran@example.com", "password": "secret" }
```

**Success (200)**

```json
{
  "data": {
    "token": "<jwt access token>",
    "user": { "id": 1, "email": "kiran@example.com", "role": "ADMIN" }
  }
}
```

**Errors**

| Status | Error code | Message | Condition |
|--------|------------|---------|-----------|
| 401 | `invalid_credentials` | "Invalid email or password" | Bad email or password |
| 403 | `max_admin_sessions` | (server message) | Max concurrent admin sessions reached |

### POST /api/v1/auth/logout

Revoke the current JWT (server-side blocklist + session revocation). Client should discard the token regardless of response.

**Request** — requires `Authorization: Bearer <jwt>`.

**Success (200)**

```json
{
  "data": { "message": "Logged out" }
}
```

### POST /api/v1/auth/password-change

Change the password for the currently authenticated user.

**Request** — requires `Authorization: Bearer <jwt>`.

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `password` | string | Yes | New password |
| `password_confirmation` | string | Yes | Confirmation of new password |

```http
POST /api/v1/auth/password-change
Authorization: Bearer <jwt>
Content-Type: application/json

{ "password": "newsecret", "password_confirmation": "newsecret" }
```

**Success (200)**

```json
{
  "data": { "message": "Password changed" }
}
```

**Errors**

| Status | Error code | Message | Condition |
|--------|------------|---------|-----------|
| 422 | `invalid_password` | validation messages joined | Password validation failed |

---

## 3. Sync

Delta sync lets the offline-first mobile app push local changes and pull server changes. Bookkeeping lives in `sync_states` (`device_id`, `last_synced_at`) and changes are logged in `sync_outbox`.

### POST /api/v1/sync (upload)

Batch upload of client-side changes since the last successful sync. Each change describes one record mutation. All changes apply inside a single transaction; any conflict or forbidden change rolls back the whole batch.

**Request** — requires `Authorization: Bearer <jwt>`.

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `changes` | array | Yes | Array of change objects (see below) |
| `device_id` | string | No | Device identifier for `sync_state` bookkeeping |

Each change object:

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `record_type` | string | Yes | `member`, `loan`, `savings_account`, `system_config` |
| `op` | string | Yes | `create`, `update`, `delete` |
| `payload` | object | Yes | Record attributes (Strong Parameters) |
| `local_temp_id` | string | No | Client-generated temp id (returned in `mappings` on create) |
| `public_id` | string | No | Server `public_id` (required for update/delete) |
| `payload.lock_version` | integer | No | For optimistic locking on update |

Example:

```http
POST /api/v1/sync
Authorization: Bearer <jwt>
Content-Type: application/json

{
  "device_id": "device-123",
  "changes": [
    {
      "record_type": "member",
      "op": "create",
      "local_temp_id": "temp-abc",
      "payload": { "member_id": "101", "name": "Kiran", "phone_number": "555-0100", "address": "Nagpur" }
    },
    {
      "record_type": "loan",
      "op": "update",
      "public_id": "uuid-here",
      "payload": { "lock_version": 2 }
    }
  ]
}
```

**Success (200)**

```json
{
  "data": {
    "mappings": [
      { "local_temp_id": "temp-abc", "public_id": "server-uuid" }
    ]
  },
  "meta": { "server_time": "2026-11-08T10:15:00Z" }
}
```

`mappings` contains one entry per successfully applied change (create → `{ local_temp_id, public_id }`; update/delete → `{ public_id }`). Errors surface per-item as `{ public_id / local_temp_id / config_key, error: "not_found" | "conflict" | ["validation messages"] }`.

**Errors**

| Status | Error code | Message | Condition |
|--------|------------|---------|-----------|
| 409 | `conflict` | "Record was updated by another session" | Any change hit a stale `lock_version`; includes `current` server payload |
| 403 | `forbidden` | "Admin access required" | MEMBER attempted to write `system_config` |

### GET /api/v1/sync (download)

Delta download of all `sync_outbox` rows changed after `since`. Used for polling-based sync; mobile applies each change to its local Room database.

**Request** — requires `Authorization: Bearer <jwt>`.

| Query param | Type | Required | Description |
|-------------|------|----------|-------------|
| `since` | ISO 8601 timestamp | No | Returns rows where `changed_at > since`. Defaults to 1 year ago. **Initial sync: `since=1970-01-01T00:00:00Z`** to download all group data. |

```http
GET /api/v1/sync?since=2026-11-08T09:00:00Z
Authorization: Bearer <jwt>
```

**Success (200)**

```json
{
  "data": {
    "changes": [
      {
        "record_type": "member",
        "record_id": 42,
        "public_id": "uuid-here",
        "changed_at": "2026-11-08T10:15:00Z",
        "deleted": false
      },
      {
        "record_type": "loan",
        "record_id": 7,
        "public_id": "uuid-2",
        "changed_at": "2026-11-08T10:20:00Z",
        "deleted": true
      }
    ]
  },
  "meta": { "server_time": "2026-11-08T10:30:00Z" }
}
```

- `deleted: true` marks a soft-delete tombstone; the client removes the local row.
- `record_type` values mirror the change types above; `system_config` changes are included here too.

---

## 4. System Configs

Savings and loan configuration values (interest rates, savings caps, treasury limits, guarantor rules). Stored keyed by `config_key` (natural primary key). Synced to mobile via the same delta sync endpoint.

**Auth rule**: Readable by all authenticated users. Write (`POST`/`PATCH`/`DELETE`) restricted to `ADMIN`; `MEMBER` receives HTTP 403.

### GET /api/v1/system_configs — list all

**Success (200)**

```json
{
  "data": [
    { "config_key": "savings_interest_rate", "config_value": "6.0", "config_type": "savings", "description": "Annual savings interest rate", "lock_version": 0 },
    { "config_key": "loan_interest_rate", "config_value": "12.0", "config_type": "loan", "description": "Annual loan interest rate", "lock_version": 0 }
  ]
}
```

### GET /api/v1/system_configs/:key — read one

Look up by `config_key` (not internal ID).

**Success (200)**

```json
{
  "data": { "config_key": "savings_interest_rate", "config_value": "6.0", "config_type": "savings", "description": "...", "lock_version": 0 }
}
```

**Errors**: 404 if the key does not exist.

### POST /api/v1/system_configs — create (ADMIN only)

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `config_key` | string | Yes | Unique config key |
| `config_value` | string | Yes | Config value |
| `config_type` | string | Yes | `"savings"` or `"loan"` |
| `description` | string | No | Human-readable description |

**Success (201)**

```json
{
  "data": { "config_key": "...", "config_value": "...", "config_type": "...", "description": "...", "lock_version": 0 }
}
```

**Errors**: 422 `{ error: { code: "invalid_config", message: "..." } }` on validation failure; 403 for MEMBER.

### PATCH /api/v1/system_configs/:key — update (ADMIN only)

Same permitted fields as create. Optimistic locking via `lock_version` → 409 on stale update.

**Errors**: 403 for MEMBER; 404 if key missing; 422 `{ error: { code: "invalid_config", ... } }`; 409 `{ error: { code: "conflict", ... } }`.

### DELETE /api/v1/system_configs/:key — delete (ADMIN only)

**Success (200)**

```json
{ "data": { "message": "Config deleted" } }
```

**Errors**: 403 for MEMBER; 404 if key missing.

---

## 5. Resource CRUD

Full CRUD endpoints for members, savings accounts, savings transactions, loans, loan repayments, group accounts, group transactions, and audit logs. Records are addressed by `public_id` in the URL (`:id`).

### Members

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/members` | All authenticated | List non-deleted members |
| GET | `/api/v1/members/:id` | All authenticated | Show one member by `public_id` |
| POST | `/api/v1/members` | All authenticated | Create a member |
| PATCH | `/api/v1/members/:id` | All authenticated | Update a member by `public_id` |
| DELETE | `/api/v1/members/:id` | All authenticated | Soft-delete a member |

Create/update permitted params: `member_id`, `name`, `phone_number`, `address`, `user_id`.

**Success**
- Create: 201 `{ data: <member> }`
- Show/Update: 200 `{ data: <member> }`
- Destroy: 200 `{ data: { message: "Member deleted" } }`

**Errors**: 404 if not found; 422 `{ error: { code: "invalid_member", message: "..." } }` on validation failure.

### Savings Accounts

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/savings_accounts` | All authenticated | List non-deleted accounts |
| GET | `/api/v1/savings_accounts/:id` | All authenticated | Show one account by `public_id` |
| POST | `/api/v1/savings_accounts` | All authenticated | Create an account |
| PATCH | `/api/v1/savings_accounts/:id` | All authenticated | Update an account |
| DELETE | `/api/v1/savings_accounts/:id` | All authenticated | Soft-delete an account |

Permitted params: `member_id`, `public_id`, `lock_version` (see `savings_accounts_controller`).

**Errors**: 404 not found; 422 `{ error: { code: "invalid_savings_account", ... } }`.

### Savings Transactions

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/savings_transactions` | All authenticated | List transactions |
| GET | `/api/v1/savings_transactions/:id` | All authenticated | Show one transaction |
| POST | `/api/v1/savings_transactions` | All authenticated | Create a deposit/withdrawal |

**Note**: routes expose only `index`, `show`, `create` (no update/destroy via API).

Permitted params: `savings_account_id`, `amount`, `transaction_type`, `description`, `transaction_date`.

**Errors**: 404 not found; 422 `{ error: { code: "invalid_savings_transaction", ... } }`.

### Loans

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/loans` | All authenticated | List non-deleted loans |
| GET | `/api/v1/loans/:id` | All authenticated | Show one loan by `public_id` |
| POST | `/api/v1/loans` | All authenticated | Create a loan |
| PATCH | `/api/v1/loans/:id` | All authenticated | Update a loan |
| DELETE | `/api/v1/loans/:id` | All authenticated | Soft-delete a loan |

Permitted params: `member_id`, `public_id`, `lock_version`.

**Errors**: 404 not found; 422 `{ error: { code: "invalid_loan", ... } }`.

### Loan Repayments

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/loan_repayments` | All authenticated | List repayments |
| GET | `/api/v1/loan_repayments/:id` | All authenticated | Show one repayment |
| POST | `/api/v1/loan_repayments` | All authenticated | Create a repayment |

**Note**: routes expose only `index`, `show`, `create` (no update/destroy via API).

Permitted params: `loan_id`, `amount`, `payment_date`, `notes`.

**Errors**: 404 not found; 422 `{ error: { code: "invalid_loan_repayment", ... } }`.

### Group Accounts

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/group_accounts` | All authenticated | List group treasury accounts |
| GET | `/api/v1/group_accounts/:id` | All authenticated | Show one group account |

**Note**: routes expose only `index` and `show` (singleton treasury; no create/update/destroy via API).

**Errors**: 404 not found.

### Group Transactions

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/group_transactions` | All authenticated | List group ledger entries |
| GET | `/api/v1/group_transactions/:id` | All authenticated | Show one entry |
| POST | `/api/v1/group_transactions` | All authenticated | Create a group transaction |

**Note**: routes expose only `index`, `show`, `create`.

Permitted params: `group_account_id`, `amount`, `transaction_type`, `description`, `transaction_date`.

**Errors**: 404 not found; 422 `{ error: { code: "invalid_group_transaction", ... } }`.

### Audit Logs

| Method | Path | Access | Description |
|--------|------|--------|-------------|
| GET | `/api/v1/audit_logs` | All authenticated | List immutable admin action logs (newest first) |

**Note**: read-only (`index` only). Immutable — no create/update/destroy via API.

**Success (200)**

```json
{
  "data": [
    { "id": 1, "action": "member_created", "actor_id": 1, "target_type": "Member", "target_id": "uuid", "created_at": "2026-11-08T10:15:00Z" }
  ]
}
```

---

## 6. Response Envelope

Successful responses use a consistent envelope:

```json
{
  "data": { ... } | [ ... ] | { "message": "..." },
  "meta": { "server_time": "2026-11-08T10:15:00Z" }
}
```

- `data`: the resource object, array of objects, or a message object (e.g. `{ "message": "Logged out" }`).
- `meta.server_time`: server timestamp in ISO 8601 UTC. Always present on sync endpoints; present on other endpoints per controller.

---

## 7. Error Format & Error Codes

All errors return JSON with this body and the appropriate HTTP status:

```json
{
  "error": { "code": "<error_code>", "message": "<human readable message>" }
}
```

| HTTP | Error code | Meaning | Endpoints |
|------|------------|---------|-----------|
| 401 | `unauthenticated` | Login required (no/invalid JWT) | All authenticated API endpoints |
| 401 | `invalid_credentials` | Bad email or password | `POST /auth/login` |
| 403 | `forbidden` | Admin access required | Config write by MEMBER; sync `system_config` by MEMBER |
| 403 | `max_admin_sessions` | Max concurrent admin sessions reached | `POST /auth/login` |
| 404 | (via `find_by!`) | Record not found | Show/update/destroy when missing |
| 409 | `conflict` | Stale `lock_version` / record updated by another session | PATCH resource; sync upload |
| 422 | `invalid_<resource>` | Validation failure | Create/update resources |
| 422 | `invalid_config` | Config validation failure | `POST/PATCH /system_configs` |
| 422 | `invalid_password` | Password validation failure | `POST /auth/password-change` |

Sync upload may also return per-item errors inside `data.mappings`: `not_found`, `conflict` (with `current` server payload), `unknown_record_type`, `forbidden`.

---

## 8. Role-Based Access Rules

| Role | Capabilities |
|------|--------------|
| **ADMIN** | Full access: all resource CRUD, create/read/update/delete `system_configs`, sync upload (incl. `system_config`), view audit logs, user management (web). Max 3 concurrent admin sessions enforced at login. |
| **MEMBER** | Read access to all resources; read `system_configs`; change own password; own profile/savings/loans. **Cannot** write `system_configs` (403). Members are read-only for synced data per the sync model. |

Enforcement:
- JWT authentication on every API request (`authenticate_api!`).
- `admin_only!` helper guards `system_configs` write actions (returns 403 for non-ADMIN).
- `allow_unauthenticated_access only: [:login]` on `AuthController` — login is the single public endpoint.

---

## 9. Sync Protocol Summary

| Direction | Endpoint | Purpose |
|-----------|----------|---------|
| Upload (mobile → server) | `POST /api/v1/sync` | Apply local outbox changes; returns `public_id` mappings for temp ids |
| Download (server → mobile) | `GET /api/v1/sync?since=` | Delta of `sync_outbox` rows changed after `since`, incl. tombstones |
| Initial sync | `GET /api/v1/sync?since=1970-01-01T00:00:00Z` | Download all group data before offline use (first setup requires internet) |

- Conflict detection via `lock_version` → HTTP 409 with current server payload.
- Soft deletes propagate as tombstones (`deleted: true`).
- Client generates temp UUIDs locally; server returns real `public_id` mappings so the client can update local rows.

---

## Environment

Required variables (see `.env.example`): `DB_USERNAME`, `DB_PASSWORD`, `DB_HOST`, `DB_PORT`, `SECRET_KEY_BASE`, `API_TOKEN_SECRET`, `RAILS_MAX_THREADS`, `RAILS_ENV`, `RAILS_LOG_TO_STDOUT`, `BASE_URL`, `CORS_ORIGINS`.
