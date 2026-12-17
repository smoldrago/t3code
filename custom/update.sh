#!/bin/bash
# Rebase the custom patches onto an official T3 Code release and build the Mac app.
# Usage: custom/update.sh [tag]   (default: latest stable release)
# Does not touch the installed app. Run custom/install.sh afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD; TOOLS=$ROOT/.custom-tools; OUT=$ROOT/.custom-out
UPSTREAM=https://github.com/pingdotgg/t3code.git
BRANCH=custom
say() { printf '\n==> %s\n' "$*"; }
grep -qxF '/.custom-*' .git/info/exclude 2>/dev/null || echo '/.custom-*' >> .git/info/exclude

[ -z "$(git status --porcelain)" ] || { echo "Uncommitted changes in $ROOT. Commit or stash them first."; exit 1; }
git switch -q $BRANCH
TAG=${1:-$(curl -fsSL https://api.github.com/repos/pingdotgg/t3code/releases/latest | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)}
BASE=$(cat custom/BASE_TAG)
[ -n "$TAG" ] || { echo "Could not read the latest release."; exit 1; }
say "Current base $BASE, building $TAG"
for t in "$BASE" "$TAG"; do
  git rev-parse -q --verify "refs/tags/$t" >/dev/null || git fetch -q --depth 1 "$UPSTREAM" "refs/tags/$t:refs/tags/$t"
done
if [ "$TAG" != "$BASE" ]; then
  git branch -f custom-before-update
  if ! git rebase --onto "$TAG" "$BASE" $BRANCH; then
    git rebase --abort
    echo; echo "The patch conflicts with $TAG. Nothing changed; your installed app is untouched."; exit 2
  fi
  echo "$TAG" > custom/BASE_TAG
  git commit -q --no-verify -am "chore(custom): move to $TAG"
fi

say "Toolchain"
mkdir -p "$TOOLS"
NODE_V=$(sed -n 's/^ *"node": "\([0-9.]*\)".*/\1/p' package.json | head -1)
PNPM_V=$(sed -n 's/.*"packageManager": "pnpm@\([0-9.]*\).*/\1/p' package.json)
[ -n "$NODE_V" ] && [ -n "$PNPM_V" ] || { echo "Could not read the Node or pnpm version from package.json."; exit 1; }
ND=node-v$NODE_V-darwin-arm64
if [ ! -x "$TOOLS/$ND/bin/node" ]; then
  (cd "$TOOLS" && curl -fsSLO "https://nodejs.org/dist/v$NODE_V/$ND.tar.gz" \
    && curl -fsSL "https://nodejs.org/dist/v$NODE_V/SHASUMS256.txt" | grep " $ND.tar.gz\$" | shasum -a 256 -c - \
    && tar xzf "$ND.tar.gz" && rm "$ND.tar.gz")
fi
export PATH="$TOOLS/$ND/bin:$PATH"
[ -x "$TOOLS/pnpm-$PNPM_V/node_modules/.bin/pnpm" ] || npm install --silent --prefix "$TOOLS/pnpm-$PNPM_V" "pnpm@$PNPM_V"
export RUSTUP_HOME=$TOOLS/rustup CARGO_HOME=$TOOLS/cargo
[ -x "$CARGO_HOME/bin/cargo" ] || curl -fsSL https://sh.rustup.rs | sh -s -- -y -q --no-modify-path --profile minimal
export PATH="$TOOLS/pnpm-$PNPM_V/node_modules/.bin:$ROOT/node_modules/.bin:$CARGO_HOME/bin:$PATH"
(cd native/resource-monitor && rustup show active-toolchain >/dev/null 2>&1 || rustup toolchain install)
(cd native/resource-monitor && rustup target add aarch64-apple-darwin)

say "Dependencies"
cp .env.example .env   # public T3 Connect settings, same as the official builds
pnpm install --frozen-lockfile
say "Sidebar tests"
(cd apps/web && vp test run --project unit src/components/Sidebar.logic.test.ts src/components/Sidebar.drag.test.ts)

say "Build"
rm -rf "$OUT"; mkdir -p "$OUT/dist" "$OUT/app"
# No update repository is set, so the app cannot replace itself with the official build.
env -u GITHUB_REPOSITORY -u T3CODE_DESKTOP_UPDATE_REPOSITORY T3CODE_DESKTOP_VERSION="${TAG#v}" \
  node scripts/build-desktop-artifact.ts --platform mac --target zip --arch arm64 --output-dir "$OUT/dist"
ditto -x -k "$(ls "$OUT"/dist/*.zip | head -1)" "$OUT/app"
APP=$(ls -d "$OUT"/app/*.app | head -1)

say "Sign"
ID=$(security find-identity -v -p codesigning | sed -n 's/.*) \([0-9A-F]\{40\}\) "Apple Development.*/\1/p' | head -1)
# The same identity on every build lets macOS keep its permissions between updates.
if [ -n "$ID" ] && codesign --force --deep --timestamp=none --sign "$ID" "$APP"; then :; else
  echo "No usable Apple Development identity; using an ad hoc signature."
  codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
[ ! -e "$APP/Contents/Resources/app-update.yml" ] || { echo "Unexpected update feed in the build."; exit 1; }
V=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
[ "$V" = "${TAG#v}" ] || { echo "The build reports $V, expected ${TAG#v}."; exit 1; }
say "Built $APP ($TAG). Install it from Terminal with: $ROOT/custom/install.sh"
