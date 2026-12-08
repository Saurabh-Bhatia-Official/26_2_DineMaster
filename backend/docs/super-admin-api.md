# Super Admin API additions

Management routes require a bearer token from `POST /api/v1/auth/super-admin/login`.

## Unlock Super Admin login mode

`POST /api/v1/auth/super-admin/verify-pin` is a public, rate-limited gate used
before showing the Super Admin login form. It does not create an authenticated
session; the normal username/password login is still required.

```json
{"username":"admin","pin":"123456"}
```

Success returns `204`. Invalid PINs return `401`, repeated failures lock PIN
verification for 15 minutes (`423`), and an account without a configured PIN
returns `409` so the UI can allow password login for initial PIN setup.

## Tenant detail

`GET /api/v1/super-admin/tenants/{tenantId}` requires `tenant:view` and returns
the tenant record with `userCount`, `activeUserCount`, and `branchCount`.
Unknown IDs return `404`.

## Update tenant name

`PUT /api/v1/super-admin/tenants/{tenantId}` requires `tenant:update`.

```json
{"name":"Restaurant name"}
```

The name is required and limited to 150 characters. The response is the updated
tenant record. Its tenant code remains stable when the display name changes.
Unknown IDs return `404`; invalid names return `400`.

## Platform audit log

`GET /api/v1/super-admin/audit-logs?page=0&size=25` requires `audit:view`.
Page numbers are zero based; sizes are limited to 1 through 100. The response
contains `items`, `page`, `size`, `totalItems`, and `totalPages`. Each item
includes the event, actor/target identifiers where known, success state, time,
tenant/branch scope, and reason. A negative page returns `400`.

The routes are wired into the Super Admin Tenants and Audit sections in the
Flutter frontend. Tenant deletion, licence rules, and temporary support access
are not included: the current project has no retention policy, licence model,
or support-access authorization flow to safely define those behaviors.
