# M28 Edge Host Isolated Prototype Setup

**Status:** Development-only, single-computer SQLite-to-PostgreSQL sync path. Cloud staff login, branch selection, host enrollment, durable order outbox, and menu pull are wired, but the full Flutter-to-PostgreSQL flow has not been verified end to end.
**Restrictions:** Use synthetic data and an isolated local PostgreSQL database. Never use production/Neon URLs, keys, certificates, or database files. This is not approved for operational rollout.

## Current prototype limits

- The Edge LAN service is **disabled by default**.
- When explicitly enabled, it requires a TLS certificate and private key and binds to `127.0.0.1:8082` only. It is not reachable by LAN clients.
- Generic network SQL is retired. `/api/db/*` returns `426 LEGACY_SQL_DISABLED`; Flutter `NetworkDatabase` throws `CLIENT_UPGRADE_REQUIRED` without making a network request.
- `POST /api/order` returns `426 GUEST_CAPABILITY_REQUIRED` until scoped guest authorization and a domain handler exist.
- The Shelf LAN API still exposes only `GET /api/edge/v1/capabilities`; authenticated LAN domain operations are unavailable. This is separate from the cloud sync API.
- Port 8083 is not bound. Authenticated WSS is not implemented.
- The development sync path pushes `orders`, `order_items`, and KOT records/statuses, updates table occupancy for supported order states, and pulls the menu. Table release after settlement is deferred with payments. It does not sync payments, inventory, reservations, customers, staff, deletions, or conflict resolutions. Backend compilation passed; end-to-end behavior is not verified.
- Signed offline user grants, cold-start offline authorization, host rebind/revocation, and epoch recovery are not implemented. Keep the app session active during an internet outage; a supported secure offline sign-in after logout or app restart is not available yet.
- Native branch selection bootstraps the selected cloud branch into local SQLite and enrolls this computer as its Edge sync host. This requires `EDGE_CONTROL_PLANE_ENABLED=true`, `M28_SYNC_ENABLED=true`, valid Edge JWT signing keys, and Flyway V34-V37 applied on the isolated development database. Enrollment and sync remain disabled by default in `application.yml`.
- Do not expose this prototype to another device, even on a private LAN.

## 0. First-run cloud-to-local setup

1. Start the backend against an isolated local PostgreSQL database with migrations V34-V37 applied. Configure development-only `EDGE_JWT_PRIVATE_KEY_PEM` and `EDGE_JWT_PUBLIC_KEY_PEM` values, then enable the two development flags listed above.
2. Start the native Flutter app while the cloud API is reachable and sign in with an existing Owner account.
3. Select the branch on the computer that will hold its SQLite database. The app creates the local branch identity, registers this computer, and starts the supported menu/order sync path. Branch operations then use local SQLite; internet availability controls sync, not where those orders are first written.
4. When connectivity returns, pending orders and order items retry automatically; menu changes are pulled from PostgreSQL.

Use `flutter run -d windows` (or the installed Windows desktop app) for this flow. Flutter Web always uses the backend API and does not register an Edge host or use the SQLite outbox. For local development only, a debug Windows app may enroll and sync through `http://localhost` or `http://127.0.0.1`; remote and release builds still require HTTPS.

This first-run flow does not make secure cold-start offline login available. Branch operations can continue in SQLite while the already-authenticated app remains open, but offline authorization after logout or app restart still needs signed user grants.

## 1. Create a local development certificate

Use a local OpenSSL installation to create a short-lived certificate with a localhost name. Run from a private local development directory outside source control:

```powershell
openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 30 `
  -keyout edge-dev.key -out edge-dev.crt `
  -subj "/CN=localhost" `
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"
```

Keep `edge-dev.key` private and out of the repository. Do not disable client certificate validation. For command-line checks, use `curl.exe --cacert edge-dev.crt`; never use a TLS verification bypass.

## 2. Enable the local Edge process

From the `frontend` directory, set environment variables only in the current PowerShell session, then run the Windows app:

```powershell
$env:DINEMASTER_EDGE_SECURITY_ENABLED = 'true'
$env:DINEMASTER_EDGE_TLS_CERT = 'C:\path\to\edge-dev.crt'
$env:DINEMASTER_EDGE_TLS_KEY = 'C:\path\to\edge-dev.key'
flutter run -d windows
```

If the feature flag is absent or not `true`, no Edge listener starts. If either certificate path is missing or invalid, startup fails closed; the server does not fall back to HTTP. The listener binds only to loopback.

## 3. Verify only the implemented prototype endpoints

In another terminal, from the certificate directory:

```powershell
curl.exe --cacert edge-dev.crt https://localhost:8082/api/edge/v1/capabilities
```

The response should report `authenticationRequired: true`, `domainOperationsAvailable: false`, and `automaticSynchronizationEnabled: false`.

To verify legacy SQL is denied, submit a synthetic request:

```powershell
curl.exe --cacert edge-dev.crt -H "Content-Type: application/json" `
  -d '{"sql":"SELECT 1"}' https://localhost:8082/api/db/rawQuery
```

Expected result: HTTP `426` with `LEGACY_SQL_DISABLED`. Do not submit a real SQL operation. A guest order POST similarly returns `426 GUEST_CAPABILITY_REQUIRED`.

## 4. Test Spring Edge-authoritative mode locally

The backend guard is disabled by default. To test the opt-in behavior against the local test profile only:

```powershell
$env:EDGE_AUTHORITATIVE_MODE = 'true'
cd ..\backend
.\mvnw.cmd -q test
```

With the mode enabled, mutations under orders, kitchen tickets, tables, reservations, inventory, and customers are rejected with `503 EDGE_REQUIRED`; reads and routes outside those prefixes pass through. This guard is not yet a complete Spring route inventory or an Edge relay.

To turn the development guard back off in the current PowerShell session:

```powershell
Remove-Item Env:EDGE_AUTHORITATIVE_MODE -ErrorAction SilentlyContinue
```

## 5. Stop the prototype

Stop the Flutter process with `Ctrl+C`, then clear the session-only environment variables:

```powershell
Remove-Item Env:DINEMASTER_EDGE_SECURITY_ENABLED -ErrorAction SilentlyContinue
Remove-Item Env:DINEMASTER_EDGE_TLS_CERT -ErrorAction SilentlyContinue
Remove-Item Env:DINEMASTER_EDGE_TLS_KEY -ErrorAction SilentlyContinue
```

## Release blockers

Formal Security, Product, Operations, Finance, API-owner, client-owner, data-owner, and other applicable approvals remain release gates. The prototype is not a registered host and must not be used for branch operations. Complete Phase 3A host identity, JWT/offline authorization, trust enrollment, authenticated WSS, epoch recovery, route classification, integration tests, and Phase 3B domain services before any LAN/production rollout.
