# Mise tasks

[mise](https://mise.jdx.dev/getting-started.html) runs the executable file tasks under `tasks/`
with the pinned toolchain in [`mise.toml`](../mise.toml). Use `mise tasks` for command discovery.

Keep `.mise/` to `tasks/` only; supporting helper scripts and cluster configuration live under
[`scripts/`](../scripts/README.md). See the
[Mise standard](../docs/standards/mise-standard.md) and
[Bash script standard](../docs/standards/bash-script-standard.md) for task conventions.
