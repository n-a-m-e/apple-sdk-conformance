#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
app="$root/Fixture.app"
mkdir -p "$app/nested" "$root/old" "$root/new" "$root/archive-only"
printf 'fixture plist\n' > "$app/Info.plist"
printf 'original executable bytes\n' > "$app/fixture"
chmod 755 "$app/fixture"
printf 'resource bytes\n' > "$app/nested/resource"
ln -s nested/resource "$app/link"
printf '%s\n' "$tarProfile" > "$root/profile.json"
# Old device/simulator flags and new shared archive must produce exact bytes.
tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf "$root/old/payload.tar" -C "$root" Fixture.app
(cd "$root/old" && sha256sum payload.tar > SHA256SUMS)
bash scripts/package-canonical-app.sh "$root/profile.json" "$app" "$root/new"
cmp "$root/old/payload.tar" "$root/new/payload.tar"
cmp "$root/old/SHA256SUMS" "$root/new/SHA256SUMS"
bash scripts/package-canonical-app.sh "$root/profile.json" "$app" "$root/archive-only" archive-only
cmp "$root/old/payload.tar" "$root/archive-only/payload.tar"
test ! -e "$root/archive-only/SHA256SUMS"
if bash scripts/package-canonical-app.sh "$root/profile.json" "$app" "$root/new" invalid; then exit 1; fi
rm "$app/Info.plist"
if bash scripts/package-canonical-app.sh "$root/profile.json" "$app" "$root/new"; then exit 1; fi
echo 'Canonical packaging exact byte parity passed'
