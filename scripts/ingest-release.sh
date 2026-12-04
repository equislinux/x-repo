#!/usr/bin/env bash
set -Eeuo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SELF_DIR/.." && pwd)"
LOCK="$REPO_ROOT/packages.lock.toml"
PACMAN_DIR="$REPO_ROOT/public/repo/x86_64"
NATIVE_DIR="$REPO_ROOT/public/x/x86_64"
SIGN=1
XPKG_BIN="${XPKG_BIN:-}"
WORK=""

usage() {
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
}

cleanup() {
    [[ -n "$WORK" ]] && rm -rf "$WORK"
}
trap cleanup EXIT

while (( $# )); do
    case "$1" in
        --no-sign) SIGN=0 ;;
        --lock) LOCK="$2"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "ingest-release: unknown option '$1'" >&2; exit 2 ;;
    esac
    shift
done

[[ -f "$LOCK" ]] || { echo "ingest-release: missing lock file $LOCK" >&2; exit 1; }
command -v gh >/dev/null 2>&1 || { echo "ingest-release: gh is required" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ingest-release: python3 is required" >&2; exit 1; }
command -v repo-add >/dev/null 2>&1 || { echo "ingest-release: repo-add is required" >&2; exit 1; }
[[ -n "$XPKG_BIN" ]] || XPKG_BIN="$(command -v xpkg || true)"
[[ -n "$XPKG_BIN" && -x "$XPKG_BIN" ]] || { echo "ingest-release: xpkg is required (set XPKG_BIN)" >&2; exit 1; }
if (( SIGN )); then
    [[ -n "${X_REPO_SIGN_KEY:-}" ]] || { echo "ingest-release: X_REPO_SIGN_KEY is required unless --no-sign is used" >&2; exit 1; }
    command -v gpg >/dev/null 2>&1 || { echo "ingest-release: gpg is required" >&2; exit 1; }
fi

WORK="$(mktemp -d)"
python3 - "$LOCK" >"$WORK/entries.tsv" <<'PY'
import sys
import tomllib

with open(sys.argv[1], "rb") as fh:
    document = tomllib.load(fh)

packages = document.get("packages")
if not isinstance(packages, dict) or not packages:
    raise SystemExit("packages.lock.toml: [packages] is empty")

for name, entry in sorted(packages.items()):
    for field in ("repo", "tag", "pacman", "native"):
        value = entry.get(field)
        if not isinstance(value, str) or not value:
            raise SystemExit(f"packages.lock.toml: {name}.{field} must be a non-empty string")
    print("\t".join([name, entry["repo"], entry["tag"], entry["pacman"], entry["native"]]))
PY

pacman_new=()
native_new=()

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
    local dir="$1"
    local files=()
    (
        cd "$dir"
        rm -f SHA256SUMS SHA256SUMS.sig
        mapfile -t files < <(find . -maxdepth 1 -type f ! -name 'SHA256SUMS*' -printf '%f\n' | LC_ALL=C sort)
        sha256sum "${files[@]}" >SHA256SUMS
        sign_file SHA256SUMS
    )
}

while IFS=$'\t' read -r name repo tag pacman native; do
    echo "== $name: $repo $tag"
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
        [[ -f "$asset_dir/$asset" ]] || { echo "ingest-release: release asset '$asset' is missing" >&2; exit 1; }
    done
    [[ "$(basename "$pacman")" == "$name"-* ]] || { echo "ingest-release: pacman asset does not belong to $name" >&2; exit 1; }
    [[ "$(basename "$native")" == "$name"-* ]] || { echo "ingest-release: native asset does not belong to $name" >&2; exit 1; }
    grep -Fq "  $pacman" "$asset_dir/SHA256SUMS" || { echo "ingest-release: SHA256SUMS lacks $pacman" >&2; exit 1; }
    grep -Fq "  $native" "$asset_dir/SHA256SUMS" || { echo "ingest-release: SHA256SUMS lacks $native" >&2; exit 1; }
    ( cd "$asset_dir" && sha256sum -c SHA256SUMS )

    find "$PACMAN_DIR" -maxdepth 1 -type f \
        \( -name "$name-[0-9]*.pkg.tar.zst" -o -name "$name-[0-9]*.pkg.tar.zst.sig" \) \
        -delete
    find "$NATIVE_DIR" -maxdepth 1 -type f \
        \( -name "$name-[0-9]*.xp" -o -name "$name-[0-9]*.xp.sig" \) \
        -delete

    cp -f "$asset_dir/$pacman" "$PACMAN_DIR/"
    cp -f "$asset_dir/$native" "$NATIVE_DIR/"
    pacman_new+=("$PACMAN_DIR/$pacman")
    native_new+=("$NATIVE_DIR/$native")
done <"$WORK/entries.tsv"

if (( ${#pacman_new[@]} )); then
    echo "== Rebuilding pacman [x]"
    cd "$PACMAN_DIR"
    rm -f x.db x.db.tar.gz x.db.sig x.db.tar.gz.sig \
        x.files x.files.tar.gz x.files.sig x.files.tar.gz.sig \
        x.db.tar.gz.old x.db.tar.gz.old.sig \
        x.files.tar.gz.old x.files.tar.gz.old.sig
    for file in "${pacman_new[@]}"; do
        sign_file "$file"
    done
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
    for file in "${native_new[@]}"; do
        sign_file "$file"
    done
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

echo "ingest-release: done"
