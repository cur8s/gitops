# Independent versioning

This package is named `gitops`, not `flux`, because Cur8s treats upstream Flux plus its curated
configuration as one opinionated platform capability. That curated unit carries its own
`MAJOR.MINOR.PATCH` Semantic Version (`vX.Y.Z`) across Git tags, GitHub Releases, and OCI tags—
independent of upstream Flux's version number.

## Compatibility contract over upstream numbers

SemVer increments reflect the impact on this package's documented compatibility contract, whether a
change originates in upstream Flux or in Cur8s's own manifests and defaults:

- **MAJOR:** An incompatible change to documented behavior or interfaces.
- **MINOR:** Backward-compatible new functionality or capabilities.
- **PATCH:** Backward-compatible fixes, packaging corrections, or dependency updates.

An upstream major, minor, or patch label is a useful signal, not a mechanical rule: a Cur8s-only
change can trigger any appropriate increment, and an upstream update is bumped according to how it
affects consumers of this package.

## Why not reuse Flux's version?

Upstream Flux and Cur8s packaging evolve on different schedules. A Cur8s-only manifest fix still
needs a new immutable release even when the bundled Flux version has not changed. Trying to encode
both into an upstream-derived tag breaks either SemVer or OCI immutability:

| Rejected scheme | Example | Why it fails |
| --- | --- | --- |
| Reuse upstream version | `2.10.1` | A Cur8s-only fix cannot be released without overwriting an immutable tag. |
| Fourth numeric component | `2.10.1.1` | Violates SemVer's `MAJOR.MINOR.PATCH` structure. |
| SemVer build metadata | `2.10.1+r.1` | Ignored by SemVer precedence, and `+` is invalid in OCI tags. |
| Prerelease suffix | `2.10.1-r.1` | SemVer sorts prereleases *before* the base version and ties history to upstream. |

## Identifying what is running

The trade-off of independent versioning is that a package tag like `v0.1.0` does not by itself name
the bundled Flux version. Cur8s compensates by attaching upstream provenance directly to every
published OCI artifact and surfacing it inside the cluster, so operators can inspect both the
Cur8s package version and the exact Flux release running on a cluster at any time (see
[Package contract](../architecture/01-package-contract.md)).

Across the broader Cur8s platform, each capability (`gitops`, databases, ingress, observability,
and so on) versions independently under `ghcr.io/cur8s/<name>`, while a separate platform bill of
materials (BOM) pins tested combinations of exact capability versions together.

## Immutable releases and roll-forward recovery

Once a release tag (`vX.Y.Z`) is published, its content never changes. Because Kubernetes cannot
safely downgrade Flux CRD schemas or stored API versions, upgrades are strictly forward-only: if a
release introduces a defect, recovery rolls forward to a new immutable patch version rather than
overwriting or downgrading an existing tag.

To see how this package is structured, bootstrapped, and self-managed in a cluster, continue to the
[Architecture overview](../architecture/00-overview.md), or jump straight to
[Install and operate](../how-to/01-install-and-operate.md).
