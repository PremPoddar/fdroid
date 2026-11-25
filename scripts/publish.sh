#!/bin/sh
# Rebuilds and signs both indexes, then stages the result. Review, commit, push.
set -eu

cd "$(dirname "$0")/.."

repo_url="https://prempoddar.is-a.dev/fdroid/repo"

[ -f config.yml ] || {
    echo "config.yml is missing. Restore ~/.config/fdroidserver/config.yml." >&2
    exit 1
}
[ -f keystore.p12 ] || {
    echo "keystore.p12 is missing. Restore ~/Documents/Keystores/fdroid-index/keystore.p12." >&2
    exit 1
}
grep -qx "repo_url: $repo_url" config.yml || {
    echo "config.yml does not point at $repo_url" >&2
    exit 1
}
if ! command -v fdroid >/dev/null; then
    [ -x "$HOME/.local/bin/fdroid" ] && PATH="$HOME/.local/bin:$PATH"
fi
command -v fdroid >/dev/null || {
    echo "fdroid is not installed. Run: uv tool install fdroidserver --with setuptools" >&2
    exit 1
}

export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Library/Java/JavaVirtualMachines/jdk-17.jdk/Contents/Home}"
build_tools=$(ls -d "$ANDROID_HOME"/build-tools/*/ 2>/dev/null | tail -1 || true)
export PATH="$JAVA_HOME/bin:${build_tools%/}:$PATH"

# git does not preserve hardlinks. fdroidserver expects icon.png and its hashed
# copy to share an inode, and otherwise deletes the hashed file the index points at.
for d in repo/*/*/; do
    for base in icon featureGraphic; do
        [ -f "$d/$base.png" ] || continue
        for hashed in "$d/${base}_"*.png; do
            [ -e "$hashed" ] && ln -f "$d/$base.png" "$hashed"
        done
    done
done

fdroid update --pretty

if grep -rIq 'prempoddar\.github\.io/fdroid' repo archive README.md metadata; then
    echo "the old github.io URL is still present, not staging" >&2
    exit 1
fi

git add -A
git status --short
