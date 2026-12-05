#!/usr/bin/env bash
set -Eeuo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SELF_DIR/.." && pwd)"
CONFIG="$REPO_ROOT/packages.toml"
PACMAN_DIR="$REPO_ROOT/public/repo/x86_64"
NATIVE_DIR="$REPO_ROOT/public/x/x86_64"
SIGN=1
XPKG_BIN="${XPKG_BIN:-}"
WORK=""

cleanup() {
    [[ -n "$WORK" ]] && rm -rf "$WORK"
}
trap cleanup EXIT

while (( $# )); do
    case "$1" in
        --no-sign) SIGN=0 ;;
        -h|--help)
            echo "usage: ingest-latest.sh [--no-sign]"
            exit 0
            ;;
        *) echo "ingest-latest: unknown option '$1'" >&2; exit 2 ;;
    esac
    shift
done

[[ -f "$CONFIG" ]] || { echo "ingest-latest: missing $CONFIG" >&2; exit 1; }
for cmd in gh python3 repo-add vercmp tar; do
    command -v "$cmd" >/dev/null 2>&1 || { echo "ingest-latest: $cmd is required" >&2; exit 1; }
done
[[ -n "$XPKG_BIN" ]] || XPKG_BIN="$(command -v xpkg || true)"
[[ -n "$XPKG_BIN" && -x "$XPKG_BIN" ]] || { echo "ingest-latest: xpkg is required (set XPKG_BIN)" >&2; exit 1; }
if (( SIGN )); then
    [[ -n "${X_REPO_SIGN_KEY:-}" ]] || { echo "ingest-latest: X_REPO_SIGN_KEY is required unless --no-sign is used" >&2; exit 1; }
    command -v gpg >/dev/null 2>&1 || { echo "ingest-latest: gpg is required" >&2; exit 1; }
fi

WORK="$(mktemp -d)"
python3 - "$CONFIG" >"$WORK/entries.tsv" <<'PY'
import sys
import tomllib

with open(sys.argv[1], "rb") as fh:
    document = tomllib.load(fh)
packages = document.get("packages")
if not isinstance(packages, dict) or not packages:
    raise SystemExit("packages.toml: [packages] is empty")
for name, entry in sorted(packages.items()):
    repo = entry.get("repo")
    if not isinstance(repo, str) or not repo:
        raise SystemExit(f"packages.toml: {name}.repo must be a non-empty string")
    print(f"{name}\t{repo}")
PY

sign_file() {
    local file="$1"
    (( SIGN )) || return 0
    [[ -f "$file" ]] || return 0
    rm -f "$file.sig"
    printf '%s' "${GPG_PASSPHRASE:-}" | gpg --batch --yes --pinentry-mode loopback \
        --passphrase-fd 0 --local-user "$X_REPO_SIGN_KEY" --detach-sign "$file"
}

sign_db() {
    local file="$1" flat_sig="$2"
    sign_file "$file"
    cp -f "$file.sig" "$flat_sig"
}

export_keyring() {
    gpg --batch --yes --export "$X_REPO_SIGN_KEY" >"$1/trustedkeys.gpg"
    gpg --batch --yes --armor --export "$X_REPO_SIGN_KEY" >"$1/signing.pub"
}

write_checksums() {
    local dir="$1" files=()
    (
        cd "$dir"
        rm -f SHA256SUMS SHA256SUMS.sig
        mapfile -t files < <(find . -maxdepth 1 -type f ! -name 'SHA256SUMS*' -printf '%f\n' | LC_ALL=C sort)
        sha256sum "${files[@]}" >SHA256SUMS
        sign_file SHA256SUMS
    )
}

package_version() {
    tar -xOf "$1" .PKGINFO 2>/dev/null | awk -F' = ' '/^pkgver = / {print $2; exit}'
}

current_version() {
    local dir="$1" pattern="$2" latest=""
    local file version
    while IFS= read -r file; do
        version="$(package_version "$file")"
        [[ -n "$version" ]] || continue
        if [[ -z "$latest" ]] || [[ "$(vercmp "$version" "$latest")" == 1 ]]; then
            latest="$version"
        fi
    done < <(find "$dir" -maxdepth 1 -type f -name "$pattern" | LC_ALL=C sort)
    printf '%s\n' "$latest"
}

pacman_new=()
native_new=()
updated=0

while IFS=$'\t' read -r name repo; do
    echo "== $name: checking $repo"
    tag="$(gh api "repos/$repo/releases/latest" --jq '.tag_name')"
    [[ -n "$tag" ]] || { echo "ingest-latest: no latest release for $repo" >&2; exit 1; }
    assets="$(gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name')"
    pacman="$(grep -E "^${name}-[0-9][^/]*\\.pkg\\.tar\\.zst$" <<<"$assets" | head -1 || true)"
    native="$(grep -E "^${name}-[0-9][^/]*\\.xp$" <<<"$assets" | head -1 || true)"
    [[ -n "$pacman" && -n "$native" ]] || { echo "ingest-latest: $repo $tag lacks package assets for $name" >&2; exit 1; }

    asset_dir="$WORK/$name"
    mkdir -p "$asset_dir"
    gh release download "$tag" \
        --repo "$repo" \
        --dir "$asset_dir" \
        --clobber \
        --pattern "$pacman" \
        --pattern "$native" \
        --pattern SHA256SUMS
    for asset in "$pacman" "$native" SHA256SUMS; do
        [[ -f "$asset_dir/$asset" ]] || { echo "ingest-latest: missing release asset $asset" >&2; exit 1; }
    done
    grep -Fq "  $pacman" "$asset_dir/SHA256SUMS" || { echo "ingest-latest: SHA256SUMS lacks $pacman" >&2; exit 1; }
    grep -Fq "  $native" "$asset_dir/SHA256SUMS" || { echo "ingest-latest: SHA256SUMS lacks $native" >&2; exit 1; }
    ( cd "$asset_dir" && sha256sum -c SHA256SUMS )

    latest="$(package_version "$asset_dir/$pacman")"
    native_latest="$(package_version "$asset_dir/$native")"
    [[ -n "$latest" && "$latest" == "$native_latest" ]] || { echo "ingest-latest: version mismatch between pacman and native assets for $name" >&2; exit 1; }

    current="$(current_version "$PACMAN_DIR" "$name-[0-9]*.pkg.tar.zst")"
    current_native="$(current_version "$NATIVE_DIR" "$name-[0-9]*.xp")"

    compare="new"
    if [[ -n "$current" ]]; then
        compare="$(vercmp "$latest" "$current")"
    fi
    native_compare="new"
    if [[ -n "$current_native" ]]; then
        native_compare="$(vercmp "$latest" "$current_native")"
    fi

    if [[ "$compare" == "-1" || "$native_compare" == "-1" ]]; then
        echo "  published version $current/$current_native is newer than $latest; skipping"
        continue
    fi
    if [[ "$compare" != "1" && "$native_compare" != "1" ]]; then
        echo "  already current at $current"
        continue
    fi

    echo "  updating $name: $current/$current_native -> $latest"
    find "$PACMAN_DIR" -maxdepth 1 -type f \
        \( -name "$name-[0-9]*.pkg.tar.zst" -o -name "$name-[0-9]*.pkg.tar.zst.sig" \) -delete
    find "$NATIVE_DIR" -maxdepth 1 -type f \
        \( -name "$name-[0-9]*.xp" -o -name "$name-[0-9]*.xp.sig" \) -delete
    cp -f "$asset_dir/$pacman" "$PACMAN_DIR/"
    cp -f "$asset_dir/$native" "$NATIVE_DIR/"
    pacman_new+=("$PACMAN_DIR/$pacman")
    native_new+=("$NATIVE_DIR/$native")
    updated=1
done <"$WORK/entries.tsv"

if (( !updated )); then
    echo "ingest-latest: nothing newer to publish"
    exit 0
fi

if (( ${#pacman_new[@]} )); then
    echo "== Rebuilding pacman [x]"
    cd "$PACMAN_DIR"
    rm -f x.db x.db.tar.gz x.db.sig x.db.tar.gz.sig \
        x.files x.files.tar.gz x.files.sig x.files.tar.gz.sig \
        x.db.tar.gz.old x.db.tar.gz.old.sig \
        x.files.tar.gz.old x.files.tar.gz.old.sig
    for file in "${pacman_new[@]}"; do sign_file "$file"; done
    repo-add -R x.db.tar.gz ./*.pkg.tar.zst >/dev/null
    rm -f x.db.tar.gz.old x.db.tar.gz.old.sig x.files.tar.gz.old x.files.tar.gz.old.sig
    rm -f x.db x.files
    cp x.db.tar.gz x.db
    cp x.files.tar.gz x.files
    if (( SIGN )); then
        sign_db x.db.tar.gz x.db.sig
        sign_db x.files.tar.gz x.files.sig
        export_keyring "$PACMAN_DIR"
    fi
    write_checksums "$PACMAN_DIR"
fi

if (( ${#native_new[@]} )); then
    echo "== Rebuilding native [x]"
    cd "$NATIVE_DIR"
    rm -f x.db x.db.tar.gz x.db.sig x.db.tar.gz.sig \
        x.files x.files.tar.gz x.files.sig x.files.tar.gz.sig \
        history.json history.json.sig
    for file in "${native_new[@]}"; do sign_file "$file"; done
    for file in ./*.xp; do
        "$XPKG_BIN" repo-add x.db.tar.gz "$file" >/dev/null
    done
    rm -f x.db x.files
    cp x.db.tar.gz x.db
    cp x.files.tar.gz x.files
    if (( SIGN )); then
        sign_db x.db.tar.gz x.db.sig
        sign_db x.files.tar.gz x.files.sig
        sign_file history.json
        export_keyring "$NATIVE_DIR"
    fi
    write_checksums "$NATIVE_DIR"
fi

echo "ingest-latest: done"
