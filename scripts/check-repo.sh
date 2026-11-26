#!/bin/sh
# Checks the published repo, not the local checkout. Run after GitHub Pages deploys.
set -eu

cd "$(dirname "$0")/.."

canonical_repo="https://prempoddar.is-a.dev/fdroid/repo"
canonical_archive="https://prempoddar.is-a.dev/fdroid/archive"
repo_url="${REPO_URL:-$canonical_repo}"
archive_url="${ARCHIVE_URL:-$canonical_archive}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# F-Droid refuses redirects on the index, so entry.jar must be served directly.
for url in "$repo_url/entry.jar" "$archive_url/entry.jar"; do
    code=$(curl -sSL --max-redirs 0 -o /dev/null -w '%{http_code}' "$url" 2>/dev/null) \
        || fail "$url redirects; serve the repo on the canonical host only"
    [ "$code" = 200 ] || fail "$url returned $code"
done

# The signed index must advertise the same address users add.
check_address() {
    url=$1
    expected=$2
    index=$3
    json=$4
    curl -fsSL --max-redirs 0 "$url/$index" -o "$json"
    python3 - "$expected" "$json" "$index" <<'PY'
import json
import sys

expected, path, index = sys.argv[1], sys.argv[2], sys.argv[3]
address = json.load(open(path)).get("repo", {}).get("address", "").rstrip("/")
if address != expected.rstrip("/"):
    sys.exit(f"{index} advertises {address!r}, expected {expected!r}")
PY
}
check_address "$repo_url" "$canonical_repo" index-v1.json "$tmp/repo-v1.json"
check_address "$repo_url" "$canonical_repo" index-v2.json "$tmp/repo-v2.json"
check_address "$archive_url" "$canonical_archive" index-v1.json "$tmp/archive-v1.json"
check_address "$archive_url" "$canonical_archive" index-v2.json "$tmp/archive-v2.json"

# The live signing certificate must match the fingerprint in the README.
curl -fsSL --max-redirs 0 "$repo_url/index-v1.jar" -o "$tmp/index.jar"
actual=$(keytool -printcert -jarfile "$tmp/index.jar" | awk '/SHA256:/{print $2; exit}' | tr -d ':' | tr 'A-F' 'a-f')
expected=$(grep -A5 'Repo fingerprint' README.md | grep -oE '[0-9A-Fa-f]{64}' | head -n 1 | tr 'A-F' 'a-f')
[ -n "$actual" ] || fail "could not read the live signing certificate"
[ -n "$expected" ] || fail "README has no fingerprint"
[ "$actual" = "$expected" ] || fail "live fingerprint $actual does not match README $expected"

# A github.io link in the docs sends users into the redirect that started this.
if grep -rq 'prempoddar\.github\.io/fdroid' README.md metadata; then
    fail "README or metadata still points at prempoddar.github.io/fdroid"
fi

echo "OK: $repo_url"
