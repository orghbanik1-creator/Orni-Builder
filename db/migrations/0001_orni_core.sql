-- Orni core metadata schema — proposed migration 0001.
-- Review and apply on a dedicated Neon development branch first.
-- This migration is NOT automatically applied by CI or by this commit.
-- Authentication is external: user_id stores the trusted identity-provider subject.
-- Never store plaintext provider API keys in these tables.

CREATE SCHEMA IF NOT EXISTS orni;

CREATE TABLE IF NOT EXISTS orni.organizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
  slug text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS orni.organization_memberships (
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  user_id text NOT NULL CHECK (length(trim(user_id)) BETWEEN 1 AND 255),
  role text NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (organization_id, user_id)
);

CREATE TABLE IF NOT EXISTS orni.projects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
  description text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'archived')),
  created_by text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, id)
);

CREATE INDEX IF NOT EXISTS projects_org_updated_idx
  ON orni.projects (organization_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS orni.model_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 120),
  provider text NOT NULL CHECK (provider IN ('openai', 'anthropic', 'google', 'openrouter', 'openhands', 'custom')),
  model_id text NOT NULL CHECK (length(trim(model_id)) BETWEEN 1 AND 200),
  secret_ref text,
  enabled boolean NOT NULL DEFAULT false,
  config jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(config) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, id)
);

CREATE TABLE IF NOT EXISTS orni.tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  project_id uuid NOT NULL,
  created_by text NOT NULL,
  idempotency_key text NOT NULL CHECK (length(trim(idempotency_key)) BETWEEN 1 AND 200),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 300),
  input jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(input) = 'object'),
  status text NOT NULL DEFAULT 'queued'
    CHECK (status IN ('queued', 'planning', 'running', 'review', 'succeeded', 'failed', 'cancelled')),
  result jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, id),
  UNIQUE (organization_id, id, project_id),
  UNIQUE (organization_id, created_by, idempotency_key),
  FOREIGN KEY (organization_id, project_id)
    REFERENCES orni.projects (organization_id, id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS tasks_org_status_created_idx
  ON orni.tasks (organization_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS tasks_project_created_idx
  ON orni.tasks (organization_id, project_id, created_at DESC);

CREATE TABLE IF NOT EXISTS orni.agent_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  task_id uuid NOT NULL,
  model_profile_id uuid,
  agent_name text NOT NULL CHECK (length(trim(agent_name)) BETWEEN 1 AND 120),
  capability text NOT NULL CHECK (length(trim(capability)) BETWEEN 1 AND 120),
  status text NOT NULL DEFAULT 'queued'
    CHECK (status IN ('queued', 'running', 'succeeded', 'failed', 'cancelled', 'timed_out')),
  attempt integer NOT NULL DEFAULT 1 CHECK (attempt > 0),
  started_at timestamptz,
  finished_at timestamptz,
  error_code text,
  usage jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(usage) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id, task_id)
    REFERENCES orni.tasks (organization_id, id) ON DELETE CASCADE,
  FOREIGN KEY (organization_id, model_profile_id)
    REFERENCES orni.model_profiles (organization_id, id),
  UNIQUE (organization_id, id),
  UNIQUE (organization_id, id, task_id)
);

CREATE INDEX IF NOT EXISTS agent_runs_task_created_idx
  ON orni.agent_runs (organization_id, task_id, created_at);

CREATE TABLE IF NOT EXISTS orni.agent_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  task_id uuid NOT NULL,
  run_id uuid,
  sequence_no bigint NOT NULL CHECK (sequence_no > 0),
  event_type text NOT NULL CHECK (length(trim(event_type)) BETWEEN 1 AND 120),
  payload jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(payload) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id, task_id)
    REFERENCES orni.tasks (organization_id, id) ON DELETE CASCADE,
  FOREIGN KEY (organization_id, run_id, task_id)
    REFERENCES orni.agent_runs (organization_id, id, task_id) ON DELETE CASCADE,
  UNIQUE (organization_id, task_id, sequence_no)
);

CREATE INDEX IF NOT EXISTS agent_events_task_created_idx
  ON orni.agent_events (organization_id, task_id, created_at);

CREATE TABLE IF NOT EXISTS orni.artifact_references (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES orni.organizations(id) ON DELETE CASCADE,
  project_id uuid NOT NULL,
  task_id uuid,
  storage_provider text NOT NULL CHECK (storage_provider IN ('neon_object_storage', 's3', 'r2', 'other')),
  object_key text NOT NULL CHECK (length(trim(object_key)) BETWEEN 1 AND 1024),
  media_type text,
  size_bytes bigint CHECK (size_bytes IS NULL OR size_bytes >= 0),
  checksum_sha256 text CHECK (checksum_sha256 IS NULL OR checksum_sha256 ~ '^[a-f0-9]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (organization_id, project_id)
    REFERENCES orni.projects (organization_id, id) ON DELETE CASCADE,
  FOREIGN KEY (organization_id, task_id, project_id)
    REFERENCES orni.tasks (organization_id, id, project_id) ON DELETE SET NULL (task_id)
);

CREATE INDEX IF NOT EXISTS artifact_refs_task_idx
  ON orni.artifact_references (organization_id, task_id);

-- updated_at maintenance is intentionally performed by the API/repository layer
-- until a shared trigger convention is adopted and tested.
-- Authorization must be enforced by the trusted backend on every query.
-- Do not expose this schema through a browser-facing unrestricted database role.
