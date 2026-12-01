# Pipeline overview

Every Cur8s package repository turns an upstream project into a reviewed, immutable OCI artifact
through the same four-stage pipeline: **fetch upstream, transform, verify, and release**.
Separating these stages keeps everyday builds offline and lets reviewers inspect the exact YAML
that goes into verification and publication.

```mermaid
flowchart LR
    F["1. Fetch upstream<br/>upstream/"] --> T["2. Transform<br/>src/ → rendered/"]
    T --> V["3. Verify<br/>test/ + k3d"]
    V --> R["4. Release<br/>Git, GHCR, GitHub"]
```

1. **Fetch upstream ([`upstream/`](../../upstream/README.md)):** Pull or generate the raw upstream
   inputs (release YAML, Helm chart, or CLI export) and commit them in Git as a known, versioned
   baseline to customize.
2. **Transform ([`src/`](../../src/README.md) → `rendered/`):** Apply the customizations in `src/`
   to produce the final Kubernetes manifests under `rendered/`, committed so anyone can review
   exactly what will ship.
3. **Verify ([`test/`](../../test/README.md)):** Test fresh installation and self-management on a
   local Kubernetes cluster. Run the upgrade and recovery test separately before cutting a release
   with an upgrade baseline. See [Verification](02-verification.md).
4. **Release (`rendered/` → Git, GHCR, GitHub):** Tag the release and publish `rendered/` as an
   immutable OCI artifact (alongside any release assets).

Every stage runs identically on a developer's laptop and in CI (such as GitHub Actions), which
requires matching tool versions and environment settings everywhere. [mise](https://mise.jdx.dev/)
handles both: [`mise.toml`](../../mise.toml) pins tool versions and shared configuration,
[`mise.lock`](../../mise.lock) checksum-locks downloads across supported platforms, and
[`.mise/tasks/`](../../.mise/README.md) exposes each stage as a runnable task
([Mise standard](../standards/mise-standard.md)).

The automation itself is plain Bash calling those pinned CLIs alongside standard host tools such as
`git`, `curl`, and `jq`. Putting the logic in linear task scripts under `.mise/tasks/` and shared
helpers under [`scripts/`](../../scripts/README.md) avoids custom build frameworks and keeps
pipeline behavior out of CI-specific workflow YAML
([Bash script standard](../standards/bash-script-standard.md)).

For verification, [k3d](https://k3d.io/) on Docker spins up a version-pinned local Kubernetes
cluster and a throwaway OCI registry for each run. Pushing an artifact, installing the package, and
verifying reconciliation stay completely local—no shared test cluster or cloud account required.

Put together, a laptop or CI runner needs only `mise` and Docker: `mise` provides the locked
toolchain and task entry points, Bash coordinates the CLIs across every stage, and Docker runs the
ephemeral clusters and registries that verify the result. The remaining documents in this directory
show how this package implements each stage, starting with
[Fetch and render](01-fetch-and-render.md).
