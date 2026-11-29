# Areas

## Purpose

This document groups related areas of work and explains their scope, value, and relationships.
The areas appear in the order we would naturally approach them without iteration pressure.
Their scope and order evolve as we investigate, build, and learn.

## Format

**Order and rationale** explains the sequence in a table. Each area follows with a short
introduction, **Work** bullets, and **Why / what this unlocks**. Horizontal rules separate the areas.

[Iteration](iteration.md) owns the active target, selects the weekly contribution, and records
demo constraints, including any departures from the preferred order. Detailed execution belongs
in individual todos. [Working philosophy](../working-philosophy.md) explains our approach to
depth-first and breadth-first work.

---

**Order and rationale**

| Work area | Rationale |
| --- | --- |
| Verification and upstream currency | Extends e2e verification beyond fresh install to test in-place OCI self-upgrades and bootstrap recovery against real Git release tags (starting from `v0.1.0`) on top of the settled package contract, pinned Kubernetes test runtime, current Flux `v2.10.1` release, and hardened release pipeline. |
| Documentation structure | The category directories, strategy, product and architecture documents, local development guide, and mise/bash standards already exist for earlier work to write into. The owner chose to finish the remaining operator how-tos and standards last, after verification and release procedures settle. |

## Verification and upstream currency

Cover self-managed upgrades and recovery against real release tags on top of the pinned Kubernetes
test runtime and current Flux release.

**Work**

- [Add upgrade and recovery verification](../todo/7-test-upgrades-and-recovery/overview.md)

**Why / what this unlocks**

Dependable verification coverage against a known Kubernetes N-1 runtime and proven upgrade/recovery
behavior before cutting 1.0 releases.

---

## Documentation structure

Rebuild `docs/` as product, architecture, how-to, and standards directories, one reviewed document
at a time, capturing the pre-rendered-manifest philosophy in the product section.

**Work**

- [Rebuild the docs as product, architecture, how-to, and standards](../todo/8-rebuild-docs-by-category/overview.md)

**Why / what this unlocks**

Operator guides and standards that describe the settled conventions, package contract, and release
procedures rather than details about to change. The existing structure and strategy already give the
earlier areas a home for their documentation.
