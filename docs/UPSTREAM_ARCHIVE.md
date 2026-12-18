# Full upstream archive

The `full-upstream-archive.yml` workflow mirrors the advertised refs from
`OpenHands/agent-canvas` into the separate private repository
`orghbanik1-creator/Orni-Builder-Upstream-Archive`.

## Separation and permissions

- The workflow runs in this application repository but writes only to the
  dedicated archive repository.
- Its built-in `GITHUB_TOKEN` has `contents: read` only.
- The destination credential is the `UPSTREAM_ARCHIVE_TOKEN` Actions secret
  configured in this `Orni-Builder` repository.
- The fine-grained token should be limited to the archive repository, with
  `Contents: Read and write`, `Workflows: Read and write`, and `Metadata: Read-only`.
- The token is never printed intentionally. Do not put it in source files,
  issue comments, logs, or chat messages.

## Mirror behavior

The workflow uses a bare mirror clone, then explicitly pushes only
`refs/heads/*` and `refs/tags/*`. GitHub's special `refs/pull/*` refs are
excluded because they cannot be pushed to another repository. The branch and
tag refs preserve their reachable commit history. The push prunes stale
branches/tags and force-updates rewritten refs *within the archive only*.

Do not use this workflow to target `Orni-Builder` itself. The existing
`mirror-upstream.yml` remains a separate default-branch-only mirror into
`upstream-mirror/main` in the application repository.

## Verification and recovery

After pushing, the workflow compares the advertised upstream and archive
branch/tag ref names and object IDs. A mismatch fails the run.

The archive is a recovery/reference copy, not the active application branch.
To recover, clone the archive repository and inspect the required branch or
tag before copying selected content into a separate review branch in
`Orni-Builder`. Never force-push archive refs into the application repo.

## First-run checklist

1. Confirm the archive repository exists, is private, and is empty before the
   first mirror.
2. Confirm `UPSTREAM_ARCHIVE_TOKEN` is configured as a repository Actions
   secret in `Orni-Builder`.
3. Review and merge the workflow PR.
4. Manually dispatch the workflow once and inspect its verification result.
5. Confirm the archive has the expected branches and tags.
