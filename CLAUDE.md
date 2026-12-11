# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Serve frontend (Angular, port 4216)
npx nx serve numveil

# Serve backend (NestJS WebSocket API)
npx nx serve api

# Run tests
npx nx test numveil        # Frontend unit tests
npx nx test api                # Backend unit tests
npx nx test <project> -- --testFile=<path>  # Single test file

# E2E tests
npx nx e2e numveil-e2e     # Playwright frontend E2E
npx nx e2e numveil-app-image  # Smoke test of the Dockerfile.app image (needs a Docker daemon)

# Lint
npx nx lint numveil
npx nx lint api

# Build
npm run build                  # Build all projects
npx nx build numveil       # Frontend only
npx nx build api               # Backend only
```

API tests run through `npx nx test api` (or `npm run test`): the `test` target in `apps/api/project.json` sets `NODE_OPTIONS=--experimental-vm-modules`, which Jest needs to load the ESM-only NestJS 12. A plain Jest run of `apps/api` needs that variable set by hand. `apps/numveil` must run without it (its tests fail with `ReferenceError: module is not defined` otherwise).

### Pre-commit validation

```bash
npm run affected:lint && npm run affected:test && npm run affected:build && npm run affected:e2e
```

### Lockfile

Regenerate a lockfile only together with `node_modules` (`rm -rf node_modules package-lock.json && npm install`), never by removing the lockfile alone: that can drop `resolved` and `integrity` from entries. `npm run lint:lockfile` (part of `lint` and `affected:lint`) fails when a registry entry of `package-lock.json` lacks either field. `npx nx test tools` runs the regression test of that check.

## Architecture

This is an Nx monorepo with five projects:

- **`apps/api`** — NestJS WebSocket server (single file: `app.gateway.ts`)
- **`apps/numveil`** — Angular 22 frontend
- **`apps/numveil-e2e`** — Playwright E2E tests for the frontend
- **`apps/numveil-app-image`** — smoke test of the `Dockerfile.app` image (`smoke-test.sh`, run by its `e2e` target; needs a Docker daemon)
- **`tools`** — regression test of `tools/check-lockfile-integrity.mjs` (`check-lockfile-integrity.test.mjs`, Node's `node:test`, run by `npx nx test tools`)

Shared code lives in **`libs/core`**, a plain TypeScript folder (not an Nx project) mapped to `@numveil/core` in `tsconfig.base.json`.

### Game mechanics

One player per session becomes the "number decider" — they submit a secret number first (`guess` is `undefined` in the server state for that player). Other players submit guesses. When all non-decider players have guessed, winners are calculated.

**Two game modes** (auto-selected server-side):

- `GameMode.exact` — players must guess the exact number (2-player sessions)
- `GameMode.distance` — closest guess wins (3+ player sessions, switches automatically on third join)

### WebSocket protocol

All messages use `{ event: string, data: any }` from client and `{ eventType: string, serverState: any }` from server.

| Client event   | Purpose                                                      |
| -------------- | ------------------------------------------------------------ |
| `joinSession`  | Create or join a session (omit `sessionID` to create new)    |
| `guess`        | Submit a number (first submission becomes the secret number) |
| `newRound`     | Reset the current session for another round                  |
| `leaveSession` | Remove self from session                                     |

| Server event | Purpose                                              |
| ------------ | ---------------------------------------------------- |
| `join`       | Confirms join, sends back `uuid`, `sessionID`, `pic` |
| `running`    | Broadcasts updated session state to all players      |
| `restart`    | Signals a new round has started                      |

### Frontend state management

`StateService` holds all Angular signals. `SessionService` owns the WebSocket connection and routes incoming server events to `StateService`. Components inject both services.

Route guards (`RouteGuard`) prevent direct navigation to `/home` or `/result` without an active session.

### Shared library (`libs/core`)

- `environment.ts` — `api_url`, `api_port` (4444), `baseRoutePath`
- `types/` — `Player`, `GameMode`, `SessionUser`, `UserInfo`

The backend `@WebSocketGateway` decorator takes its port from `API_PORT`, falling back to `environment.api_port`. The frontend does not import the environment: `ConfigService` loads `api_url`/`api_port` at runtime from `/config.json` (`apps/numveil/public/config.json` in development, written by `docker-entrypoint.sh` in the container, which also writes `connect-src` into `security-headers.conf` from `security-headers.conf.template`), and a server URL the user sets is kept in `localStorage`.

### Docker

`Dockerfile.api` and `Dockerfile.app` at the workspace root. CI builds and publishes both Docker images on pushes to `main`.

The `e2e` target of `numveil-app-image` builds the production frontend and `Dockerfile.app`, starts the container with the default, a custom and an empty `API_PORT`, checks the `connect-src` directive of the `Content-Security-Policy` header and `/config.json`, and checks that invalid `API_URL` and `API_PORT` values make `docker-entrypoint.sh` exit with 1. Its inputs include `Dockerfile.app`, `docker-entrypoint.sh`, `security-headers.conf.template` and `nginx.conf`, so `affected:e2e` runs it when one of them changes.
