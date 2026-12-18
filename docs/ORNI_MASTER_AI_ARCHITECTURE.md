# Orni Master AI — architecture and integration boundary

Status: design baseline (not a production deployment).

## 1. Product boundary

Orni is the product. Agent Canvas is the current UI/control-center foundation, not the Master AI backend. The existing repository documents these ownership boundaries:

- Agent Canvas: React/TypeScript UI, UI state, backend selection, and API calls.
- OpenHands Agent Server / software-agent-sdk: agent execution, conversations, tools, workspaces, events, and server API.
- OpenHands automation: schedules, webhooks, run history, and dispatch.
- OpenHands extensions: reusable skills, plugins, and integrations.

Do not fork backend behavior into the Canvas frontend. Backend contracts belong in Orni's service layer or the upstream owning repository; the TypeScript client should expose typed API methods where appropriate.

## 2. Target logical architecture

```mermaid
flowchart TD
  U[Web / mobile user] --> UI[Orni UI / Agent Canvas]
  UI --> API[Orni API gateway]
  API --> AUTH[Identity and organization authorization]
  API --> DB[(Neon Postgres)]
  API --> M[Master orchestrator]
  M --> R[Task planner and router]
  R --> A1[Research agent]
  R --> A2[Engineering agent]
  R --> A3[Testing / review agent]
  R --> A4[Operations agent]
  A1 --> P[Provider adapters]
  A2 --> P
  A3 --> P
  A4 --> P
  P --> L[Approved model providers]
  A2 --> W[Isolated workspace / Agent Server]
  A3 --> W
  M --> DB
  A1 --> DB
  A2 --> DB
  A3 --> DB
  A4 --> DB
```

The diagram is a target design, not a claim that these services already exist.

## 3. Request lifecycle

1. Authenticate the caller and resolve the organization membership on the server.
2. Validate the requested project and permissions.
3. Persist a task with a client-supplied idempotency key.
4. Master orchestrator classifies the task, creates a bounded plan, and selects only enabled agents.
5. Router assigns each step to an agent with a declared capability, timeout, and budget.
6. Agent adapter calls the selected model provider or isolated Agent Server.
7. Persist run state and append ordered events; do not store provider credentials in task/event records.
8. Testing/review agent evaluates outputs against explicit acceptance criteria.
9. Master orchestrator returns a result only after required checks complete; failed steps are marked and retried under bounded policy.

## 4. Core services and contracts

| Service | Responsibility | Must not do |
|---|---|---|
| API gateway | Authentication, authorization, validation, quotas | Expose database credentials to browser |
| Orchestrator | Plan, dispatch, aggregate, retry | Execute arbitrary shell commands in API process |
| Agent registry | Capability, version, health, permissions | Grant agents unrestricted access by default |
| Provider adapter | Normalize provider APIs and errors | Persist raw API keys in Postgres |
| Workspace adapter | Create isolated execution environments | Share writable workspace across tenants |
| Event store | Append run/task lifecycle events | Treat untrusted agent output as instructions |
| Evaluator | Verify acceptance criteria and tests | Mark a task successful solely because an agent says so |

## 5. Reliability and safety invariants

- Every tenant-owned row is scoped by `organization_id`; every API request checks membership and role server-side.
- Browser clients never receive database URLs, provider keys, or backend service credentials.
- Store only secret references (for example, a secret-manager identifier) in Postgres. Store the actual credential in a backend secret manager/environment secret.
- All agent execution is isolated by workspace/container/VM policy and resource limits.
- Use idempotency keys for task creation and deduplicated event ingestion.
- Bound retries, execution time, token spend, tool permissions, and concurrent jobs.
- Treat repository content, tool output, and model output as untrusted data.
- Keep audit records for privileged actions; redact credentials and personal data from logs.
- Require explicit human approval for destructive actions, publishing, external messages, and production deployments.
- Apply schema migrations through reviewed, versioned migration files; never mutate production schema ad hoc.

## 6. Neon role

Neon Postgres is the durable metadata/control-plane store for organizations, projects, tasks, agent runs, ordered events, model configuration metadata, and artifact references.

It is not the execution sandbox, object store for large artifacts, queue, or secret vault. Large files should use controlled object storage; long-running work should use a durable worker/queue design. Agent Canvas conversation persistence remains owned by the Agent Server unless a deliberate migration is designed and tested.

The initial SQL migration in `db/migrations/0001_orni_core.sql` is a proposed core metadata schema only. It has not been applied to the live Neon branch.

## 7. Delivery sequence and gates

1. Stabilize CI and review all open PRs. Do not merge automatically.
2. Build a separate upstream archive repository for full refs/history; do not use `git push --mirror` against the active application repository.
3. Inventory upstream capabilities and license/ownership before choosing code to reuse.
4. Implement the Orni API/auth boundary and apply the reviewed database migration on a dedicated Neon development branch first.
5. Implement orchestrator and provider adapters behind feature flags and per-provider budgets.
6. Integrate isolated Agent Server/workspaces and typed frontend API calls.
7. Pass unit, integration, authorization, tenant-isolation, failure-recovery, and end-to-end tests.
8. Deploy privately first; public release only after security review.

## 8. Current verified gaps

- The Neon `orni_ai` database currently has no application tables.
- The current Agent Canvas repository has no demonstrated Orni API service that consumes this database.
- The existing upstream mirror workflow mirrors upstream `main` history to `upstream-mirror/main`; it does not mirror all branches and tags.
- A separate archive repository and its destination permissions still need to be provisioned.
- This document and the SQL migration are design artifacts, not deployed functionality.
