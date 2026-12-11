# Numveil

A real-time multiplayer number guessing game built with Angular and NestJS.

One player per session becomes the **number decider** — they submit a secret number first. All other players submit guesses. When all guesses are in, winners are calculated.

**Two game modes** (auto-selected based on player count):

- **Exact** — guess the exact number (2-player sessions)
- **Distance** — closest guess wins (3+ player sessions)

## Stack

| Layer     | Technology                    |
| --------- | ----------------------------- |
| Frontend  | Angular 22 + Angular Material |
| Backend   | NestJS 12 + WebSocket (`ws`)  |
| Monorepo  | Nx 24                         |
| Container | Docker (nginx + node:alpine)  |

## Getting Started

### Prerequisites

- Node.js 24.9+ (NestJS 12 ships as ESM only, and Jest loads it for `nx test api` only on 24.9 or later)
- npm

```bash
npm install
```

### Development

```bash
# Serve frontend (http://localhost:4216)
npx nx serve numveil

# Serve backend (ws://localhost:4444)
npx nx serve api
```

### Regenerating the lockfile

Prefer targeted updates (`npm install <pkg>@<version>`). When the whole lockfile has to be regenerated, remove `node_modules` together with the lockfile, never the lockfile alone:

```bash
rm -rf node_modules package-lock.json && npm install
```

A lockfile written over an existing `node_modules` can come back without `resolved` and `integrity` for packages npm did not fetch (for example when `node_modules` has no current `node_modules/.package-lock.json`). A full regeneration re-resolves all transitive ranges and moves versions. `npm run lint:lockfile` checks that every registry entry (any key with a `node_modules/` segment, including one under a workspace folder, except links and bundled dependencies) of the lockfile carries both fields; it also runs as part of `npm run lint` and `npm run affected:lint`.

### Testing

```bash
npx nx test numveil     # Frontend unit tests
npx nx test api         # Backend unit tests
npx nx e2e numveil-e2e  # Playwright E2E tests
npx nx e2e numveil-app-image  # Smoke test of the Dockerfile.app image (needs a Docker daemon)
```

Run the backend tests through Nx (`npx nx test api`, `npm run test` or `npm run affected:test`). NestJS 12 ships as ESM only, and the `test` target in `apps/api/project.json` sets `NODE_OPTIONS=--experimental-vm-modules` for Jest to load it. A Jest run outside that target (`npx jest apps/api`, `npx jest` inside `apps/api`, or an editor runner that starts Jest directly, such as the recommended `firsttris.vscode-jest-runner`) fails with `Must use import to load ES Module` unless you set `NODE_OPTIONS=--experimental-vm-modules` yourself. Do not set it for `apps/numveil`: its tests fail with `ReferenceError: module is not defined` when the flag is set.

### Building

```bash
npm run build           # Build all projects
npx nx build numveil    # Frontend only
npx nx build api        # Backend only
```

## Docker

Docker images are built for both the frontend (nginx) and backend (node).

```bash
docker build -f Dockerfile.api -t numveil-api .
docker build -f Dockerfile.app -t numveil-app .
```

### Environment Variables

**Backend (`numveil-api`)**

| Variable      | Default            | Description           |
| ------------- | ------------------ | --------------------- |
| `API_PORT`    | `4444`             | WebSocket server port |
| `CORS_ORIGIN` | `http://localhost` | Allowed CORS origin   |
| `PORT`        | `3000`             | HTTP server port      |

**Frontend (`numveil-app`)**

| Variable   | Default          | Description           |
| ---------- | ---------------- | --------------------- |
| `API_URL`  | `ws://localhost` | WebSocket URL         |
| `API_PORT` | `4444`           | WebSocket server port |

`API_URL` is the scheme (`ws` or `wss`) and a host name or IPv4 address, optionally followed by a path without trailing slash (for a proxy that routes by path prefix, such as `wss://numveil.example.com/ws`); it takes no port and no IPv6 literal (the policy cannot express one). `API_PORT` is a number from 1 to 65535, or empty to connect to `API_URL` without a port; it only falls back to `4444` when it is not set at all. The container refuses to start with other values. It adds the origin of the server (scheme and host of `API_URL`, plus `API_PORT` when set, never the path) to the `connect-src` directive of the Content Security Policy next to `'self'`, so on the web the "Server URL" field can only reach the page's own origin and the configured server.

### Example Docker Compose (with Traefik)

```yaml
services:
  numveil-api:
    image: ghcr.io/tehw0lf/numveil-api:latest
    environment:
      CORS_ORIGIN: 'https://numveil.example.com'
    labels:
      - 'traefik.enable=true'
      - 'traefik.http.routers.numveil-api.rule=Host(`numveil.example.com`) && PathPrefix(`/ws`)'

  numveil-app:
    image: ghcr.io/tehw0lf/numveil-app:latest
    environment:
      API_URL: 'wss://numveil.example.com/ws'
      API_PORT: ''
    labels:
      - 'traefik.enable=true'
      - 'traefik.http.routers.numveil-app.rule=Host(`numveil.example.com`)'
```

## Architecture

```
apps/
├── api/            # NestJS WebSocket server
└── numveil/        # Angular frontend
libs/
└── core/           # Shared types
```

### WebSocket Protocol

**Client → Server**

| Event          | Payload                      | Description              |
| -------------- | ---------------------------- | ------------------------ |
| `joinSession`  | `{ uuid, sessionID, name }`  | Create or join a session |
| `guess`        | `{ uuid, sessionID, guess }` | Submit a number          |
| `newRound`     | `{ uuid, sessionID }`        | Start a new round        |
| `leaveSession` | `{ uuid, sessionID }`        | Leave session            |

**Server → Client**

| Event     | Description                                       |
| --------- | ------------------------------------------------- |
| `join`    | Confirms join, returns `uuid`, `sessionID`, `pic` |
| `running` | Broadcasts updated session state to all players   |
| `restart` | Signals a new round has started                   |

## License

MIT
