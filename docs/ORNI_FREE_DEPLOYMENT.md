# Orni AI — free-tier deployment plan

This document records a no-paid-subscription deployment path for the Orni-Builder fork. It is a plan, not a claim that the service is already deployed.

## Goals and non-negotiable constraints

- Do not enable a paid hosting plan or a paid add-on.
- Do not place provider API keys, database URLs, session keys, or other secrets in Git.
- Keep the existing Agent Canvas backend and its persistent state model intact.
- Treat a public agent endpoint as privileged: the agent can read/write its workspace, run shell commands, and access the network.
- Prefer the simplest architecture that can be tested before making it public.

## What can be hosted for free

| Component | Candidate | Role | Important limitation |
| --- | --- | --- | --- |
| Source and CI | GitHub Free | Source control and Actions | Actions minutes/concurrency are quota-limited. |
| Static frontend | Cloudflare Pages Free | Serve the browser UI | Static hosting does not run the Agent Server. |
| Small API/glue | Cloudflare Workers Free | Optional lightweight endpoints | Not a replacement for the full Agent Canvas server. |
| Relational data | Existing Neon Free project | Optional Orni-specific metadata | Do not assume it stores Agent Canvas conversations; those use the app's own persistent state. |
| Agent Canvas backend | Existing computer or an already-available always-on host | Run Docker image and persist state | No generally available, always-on, persistent free VM is guaranteed. |

Free-tier quotas and eligibility can change. Check the provider dashboard before deployment and do not activate billing or a paid plan.

## Recommended first milestone: safe private demo

1. Run the official Agent Canvas Docker image on a computer controlled by the project owner.
2. Mount a persistent Docker volume for `/home/openhands/.openhands` and a separate project workspace.
3. Keep the backend bound to loopback while testing locally.
4. Use a strong, private `LOCAL_BACKEND_API_KEY`; never commit it or expose it in a frontend build.
5. Test chat, refresh/restart persistence, file access, terminal access, and WebSocket connectivity.
6. Do not invite public users until authentication, origin restrictions, rate limits, workspace isolation, and abuse controls are reviewed.

Official Docker instructions: https://docs.openhands.dev/openhands/usage/agent-canvas/backend-setup/docker

## Possible public frontend + private/remote backend split

The app is a client-rendered React Router application (`ssr: false`) and can be evaluated for static hosting. A Cloudflare Pages build should be treated as a separate frontend deployment:

- Build command: `npm ci && npm run build`
- Build output to verify: `build/client`
- The `VITE_BACKEND_HOST` / `VITE_USE_TLS` values in `vite.config.ts` configure the **development-server proxy**; they do not, by themselves, configure a deployed static site's runtime backend. Do not rely on them as a production backend URL setting.
- The frontend has a backend registry and first-run onboarding flow. For a static-hosted frontend, verify that a user can add the remote Agent Server URL and authenticate through the UI; do not bake a private API key into the frontend bundle.
- The static-server runtime injection (used by the bundled launcher) is not automatically provided by Cloudflare Pages. Keep runtime session keys out of build variables and static assets.
- Add and test SPA route fallback behavior before relying on deep links.
- Confirm browser CORS, authentication headers, WebSocket upgrade, and embedded editor paths against the actual backend.

Do not assume this split works merely because the static bundle builds. A real browser smoke test against a secured backend is a release gate. If the backend is not reachable securely, keep the demo local.

## Persistence and Neon

Agent Canvas persists its own conversations, settings, and workspace state under its state directory/volume. The Neon project is optional for future Orni-specific metadata (for example, user profiles or app configuration) only after a clear schema and integration are designed. Do not put the Agent Canvas state directory or secrets in Neon by assumption, and do not expose a Neon connection string to the browser.

## Security release gates

- Backend not exposed without strong authentication.
- HTTPS and WSS only for remote access.
- Firewall blocks direct access to internal agent, automation, editor, and database ports.
- Dedicated non-sensitive workspace; no personal files or production credentials mounted.
- Public-mode authentication tested; API key stored privately.
- CORS/origin policy and request limits tested.
- No privileged/nested Docker mode for an untrusted public agent.
- Dependency and CI checks pass on the exact commit being deployed.
- Persistent volume backup and restore tested.

## Why a fully free public backend is not promised

Cloudflare Pages and Workers Free are useful for the static UI and small request handlers, but they do not provide the persistent general-purpose Linux/Docker host required by the complete Agent Canvas stack. A free demo can run locally; a continuously available public agent service needs a suitable host with persistent storage and must be checked against current free-tier terms. Never silently switch to paid hosting.
