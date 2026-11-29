---
title: "Rebuild the docs as product, architecture, how-to, and standards"
summary: "Replace the three flat documents in docs/ with numbered product, architecture, how-to, and standards directories, written one reviewed file at a time from the collected sources."
---

# Rebuild the docs as product, architecture, how-to, and standards

**Agreed with the owner:**

- `docs/` adopts four category directories — `product/`, `architecture/`, `how-to/`, and
  `standards/` — modeled on the documentation strategy used in the sales-agent repository:
  two-digit prefixes for reading order, a short purpose callout opening each document, and one
  authoritative home per subject.
- There is no domain model, interaction model, or walkthrough to write for this package; add one
  only if the material later calls for it.
- `product/` is where the philosophy of pre-rendered manifests is captured — rendering before
  the cluster, never inside it.
- Every new document is drafted from the [sources](sources/README.md), reviewed by the owner until
  agreed, and committed on its own. The owner builds the documentation up systematically, one file
  at a time.
- Sources are collected in this todo: copies of flux's current `docs/` and the monorepo's `docs/`
  only. `CONTRIBUTING.md` was removed; the root `README.md` and how-to guides took over its
  role.

**Facts to carry into the new documents.** `AGENTS.md` was reduced to agent-behavior rules, and
these two statements existed only there; each needs a durable home in the product or
architecture documents:

- The package comes up on a bare cluster with zero pre-existing secrets and no
  `imagePullSecrets` (the user guide states only the first half).
- No version is published without a green end-to-end run.

The rest of the removed `AGENTS.md` summary — project description, pipeline shape, document
ownership, versioning scheme, the controller opinion, and mise usage — is already covered by the
current docs and `mise.toml`, and is in Git history before the commit that trimmed it.

**Defaults proposed, not yet objected to:**

- Flux's current docs are copied, not moved. Each original is deleted in the commit whose new
  document replaces it, with its incoming references repaired in that commit, so live docs never
  have a gap or two competing homes.
- The `docs/README.md` strategy document is written first, short and adapted, and refined at the
  end.
- The `product/` file list is revisited once the vision is agreed.

**Current implemented layout:** architecture and navigation describe captured inputs under
`upstream/`, authored configuration under `src/config/`, and disposable generated output under
`artifacts/`, with `artifacts/rendered/` committed (and `cur8s.yaml` plus the unused
`artifacts/oci/` placeholder being dropped in
[Harden OCI packaging and release publication](../6-harden-release-publication/plan.md)), as
documented in [From source to artifact](../../../docs/architecture/01-source-to-artifact.md).
How-to replacement, standards, and final documentation consistency work remain open.
