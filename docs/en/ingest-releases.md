# Ingesting package releases

The external packages in `[x]` are published from their own repositories and
ingested from GitHub release assets. The approved versions live in
`packages.lock.toml`.

## Flow

1. Publish the release in the package repository (for example
   `equislinux/xpm`), producing both `.pkg.tar.zst` and `.xp` assets plus
   `SHA256SUMS`.
2. Update `packages.lock.toml` in a PR to `main` with the release tag and exact
   asset names.
3. Run **Ingest locked releases** manually from Actions on `main`, passing the
   lock branch name. The workflow always runs the trusted script from `main`.
   It downloads the pinned assets, verifies their `SHA256SUMS`, signs them with
   the project key, removes older versions of the same packages and rebuilds
   both repository databases.
4. The workflow commits the generated artifacts to the lock branch. Review the
   lock change and the artifacts together, then merge.
5. The `Deploy Website to GitHub Pages` workflow runs automatically for changes
   under `public/`.

## Signing

The workflow expects these repository secrets:

- `X_REPO_GPG_PRIVATE_KEY_B64` — base64 of the armored private key;
- `X_REPO_GPG_PASSPHRASE` — key passphrase, if any;
- `X_REPO_GPG_KEY_FPR` — fingerprint used as the signing key id.

Without the secrets the workflow fails; it never publishes an unsigned
repository by default.

## Retention

`[x]` keeps only the versions named in the lock for the managed packages.
Historical versions remain available as GitHub release assets. `x-scripts`
and the distro-owned packages continue to follow their existing build/import
flow.
