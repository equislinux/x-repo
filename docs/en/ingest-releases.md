# Ingesting package releases

The external packages in `[x]` are published from their own repositories.
Release tags are created automatically when `main` carries a new version.

## Flow

1. Merge a version change to `main` in `equislinux/xpm`, `equislinux/xpm-aur`
   or `equislinux/xgen`. The `Tag release` workflow creates `vX.Y.Z` and
   dispatches the package release workflow.
2. Run **Ingest latest releases** manually from the Actions tab on `main`.
3. For every entry in `packages.toml`, the workflow reads the latest GitHub
   release, compares it with the version already published in `[x]`, and only
   updates packages with a greater version. Packages that are already current
   or newer are left untouched.
4. Updated packages are signed, older files for those packages are removed, and
   both repository databases are rebuilt.
5. The workflow pushes an `ingest/latest-*` branch and writes its compare URL to
   the run summary. Open the PR and merge it; the Pages deploy is automatic.

The manual trigger means you can publish one, two or all three packages when
they are ready. Running it again later only processes whatever is still newer.

## Signing

The workflow expects these repository secrets:

- `X_REPO_GPG_PRIVATE_KEY_B64` — base64 of the armored private key;
- `X_REPO_GPG_PASSPHRASE` — key passphrase, if any;
- `X_REPO_GPG_KEY_FPR` — fingerprint used as the signing key id.

Without the secrets the workflow fails; it never publishes an unsigned
repository by default.

## Retention

`[x]` keeps only the latest version of each package managed by `packages.toml`.
Historical versions remain available as GitHub release assets. `x-scripts` and
the distro-owned packages keep their existing build/import flow.
