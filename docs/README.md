# Documentation strategy

> [!NOTE]
> Use this document to choose where an explanation belongs, how to write it, and when to update it.

This directory holds durable knowledge about the Cur8s `gitops` package. The
[repository README](../README.md) introduces the package and gives readers a reading order.
[Repository entry files](standards/repository-entry-files-standard.md) defines the rules for that
README, agent instructions, and directory READMEs.

## Categories and reading order

Organize documents into four categories. Introduce the package's purpose and philosophy before
explaining its mechanisms; let readers consult procedures and standards as their work requires.

| Category | Responsibility | Writing form |
| --- | --- | --- |
| [`product/`](product/README.md) | Audience, problem, intended value, pre-rendered-manifest philosophy, and the package's supported surface and boundaries. | Explain purpose and choices, with their rationale. |
| [`architecture/`](architecture/README.md) | End-to-end delivery pipeline (fetch, transform, verify, release artifacts, release pipeline) and cluster bootstrap and self-management. | Explain responsibilities, mechanisms, and invariants. |
| [`how-to/`](how-to/README.md) | Operator bootstrap, upgrades, and recovery; local development, verification, and release publication. | Give prerequisites, actions, and observable results. |
| [`standards/`](standards/README.md) | Agreed technical conventions and the reasons for them. | State rules, their scope, rationale, and examples. |

Use two-digit filename prefixes to suggest reading order within each category, starting at `00`.
Entry files retain their conventional names. Keep existing published paths stable unless a move
improves the reading path, and repair references whenever a document moves. Add a directory README
when the collection needs its own orientation or reading path.

## Writing and maintenance

- Open a document with a short purpose callout when its title and headings do not make its scope
  immediately obvious.
- Give each subject one authoritative home. Other documents link to it and include only the
  context their readers need.
- Publish explanations that stand alone for their stated scope. Distinguish accepted intent and
  design from verified current behavior, proposals, and open questions; check implementation
  claims against the repository.
- Update the document that owns a subject when that subject changes. Rewrite the current account;
  Git preserves earlier wording.
- Keep investigations, experiments, execution plans, and review history in the repository's work
  material. Durable documents and code may refer to other durable documents and implementation
  evidence, but must not link or point into that work material.

## Reading path

| Document | Responsibility |
| --- | --- |
| [Vision](product/00-vision.md) | What this package is, why it exists, and what distinguishes its approach. |
| [Pre-rendered manifests](product/01-pre-rendered-manifests.md) | Why manifests are rendered before deployment, OCI artifact distribution, and permitted environment values. |
| [Constrained Flux installation](product/02-constrained-flux-installation.md) | Which Flux controllers are installed, which are excluded, and why. |
| [Kubernetes API only](product/03-kubernetes-api-only.md) | Why there is no built-in UI, optional client-side tools like Headlamp and k9s, and why Flux over Argo CD and Carvel. |
| [Independent versioning](product/04-independent-versioning.md) | Why this package is named `gitops` with its own Semantic Version, rejected versioning schemes, provenance visibility, and roll-forward immutability. |
| [Install and operate](how-to/01-install-and-operate.md) | Kubernetes compatibility, bare-cluster bootstrap, steady-state inspection, upgrades, rollback policy, and recovery. |
| [Local development](how-to/00-local-development.md) | Toolchain setup, rendering, local `dev` and `verify` clusters, upstream and Kubernetes bumps, and release publication. |
| [Pipeline overview](architecture/00-pipeline-overview.md) | The four-stage pipeline (fetch, transform, verify, release), how repository directories map to each stage, and `mise`'s role. |
| [Fetch and render](architecture/01-fetch-and-render.md) | Pinned `flux` CLI and `kustomize`, explicit upstream capture, offline rendering, and disposable committed output. |
| [Verification](architecture/02-verification.md) | Live k3d bootstrap, self-management, upgrade, and recovery tests, plus Kubernetes compatibility boundaries. |
| [Release artifacts](architecture/03-release-artifacts.md) | Dual-channel payload layout, Flux YAML label, OCI annotations, cluster inspection, and digest pinning. |
| [Release pipeline](architecture/04-release-pipeline.md) | Deterministic OCI packaging, four-stage monotonic publication, and partial-failure recovery. |
| [Bootstrap and self-management](architecture/05-bootstrap-and-self-management.md) | Two-step bootstrap, self-management handoff, upgrades, and recovery inside a consuming cluster. |
| [Repository entry files standard](standards/repository-entry-files-standard.md) | What belongs in the root README, agent instructions, and directory READMEs. |
| [Mise standard](standards/mise-standard.md) | Lockfile enforcement, tool pinning, `[env]` validation, file tasks, and `#MISE` headers. |
| [Bash script standard](standards/bash-script-standard.md) | Linear task scripts, executed helpers, flat statements, self-contained comments, and `shellcheck` verification. |
