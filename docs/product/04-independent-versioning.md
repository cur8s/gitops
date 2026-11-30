# Independent versioning

This package is named `gitops`, not `flux`, because Cur8s treats Flux and its curated configuration
as a single product. It carries its own [Semantic Version](https://semver.org/) rather than
mirroring Flux's version number: a Flux release tells you what upstream shipped; a `gitops` release
tells you what will actually run on your cluster.

Upstream Flux and Cur8s configuration change on different schedules. Even when the bundled Flux
release stays the same, a change to labels, overlays, or defaults still requires a new immutable
release. Tying the package tag to Flux's version leaves no clean way to ship that change: reusing
Flux's tag (`v2.10.1`) would overwrite an immutable release, adding a fourth number (`v2.10.1.1`)
breaks Semantic Versioning, build metadata (`v2.10.1+r.1`) is ignored in version comparisons and
illegal in OCI tags, and prerelease suffixes (`v2.10.1-r.1`) sort *before* the release they patch.
Giving the package its own version avoids those compromises—version bumps follow what actually
changes for operators, whether the change comes from a new Flux release or from Cur8s's own
manifests.

Every release uses a leading `v`—for example `v0.1.0`—and keeps that exact string everywhere the
release appears. Stripping the `v` in one place while keeping it in another forces operators and
scripts to translate version strings between tools and invites subtle mismatches. Keeping the `v`
prefix everywhere also matches the convention upstream Flux and the Kubernetes ecosystem already
use:

| Where you see it | Release `v0.1.0` |
| --- | --- |
| Git tag | `v0.1.0` |
| GitHub Release | `v0.1.0` (with `install.yaml`) |
| OCI registry | `oci://ghcr.io/cur8s/gitops:v0.1.0` |
| OCI annotations | `cur8s.io/version: v0.1.0` |

Once a tag is published, it never changes. If a release introduces a problem, recovery always moves
forward to a new patch version rather than overwriting a published tag or downgrading Flux's CRDs,
which Kubernetes cannot safely roll back.

A tag like `v0.1.0` has one trade-off: it does not tell you which Flux release is inside. Every
OCI artifact therefore records the bundled Flux version (such as `v2.10.1`) in its OCI manifest
annotations, which Flux exposes inside the cluster on the `OCIRepository` status—so you can always
see both versions together ([Package contract](../architecture/01-package-contract.md)).

Continue to [Cluster lifecycle and extensibility](../architecture/00-cluster-lifecycle.md) for how
this package is structured, bootstrapped, and self-managed in a cluster, or jump straight to
[Install and operate](../how-to/01-install-and-operate.md).
