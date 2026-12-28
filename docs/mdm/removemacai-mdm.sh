#!/bin/bash
# Deletes Apple Intelligence's models on a Mac managed by an MDM.
# Install the RemoveMacAI profile first, then run this as root from your MDM.
# It downloads the signed command, checks who signed it, runs it and removes it.
# https://omlahore.github.io/RemoveMacAI/remove-apple-intelligence-mdm.html
#
# Exit codes:
#   0   done, or nothing to do on this Mac
#   1   the download or its signature check failed
#   10  the profile isn't on this Mac yet
#   11  nobody is logged in
#   12  some models are still there
#   13  Apple's asset service didn't answer
#   14  the profile is missing features that this macOS has
set -u

# "latest", or a release such as "v1.6.0" to stay on one version.
VERSION="latest"
# How long to wait for the profile and for someone to log in, in minutes (0 to 60).
WAIT_MINUTES=10

TEAM="5JN4F76YY4"
REPO="https://github.com/omlahore/RemoveMacAI/releases"
FILE="removemacai-darwin-arm64.tar.gz"
if [ "$VERSION" = "latest" ]; then URL="$REPO/latest/download/$FILE"; else URL="$REPO/download/$VERSION/$FILE"; fi
URL="${REMOVEMACAI_URL:-$URL}"

say() { echo "RemoveMacAI: $*"; }

[ "$(id -u)" = 0 ] || { say "run this as root"; exit 1; }
if [ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null)" != 1 ]; then
  say "This is an Intel Mac, so it has no Apple Intelligence."
  exit 0
fi
IFS=. read -r major minor _ <<< "$(/usr/bin/sw_vers -productVersion).0"
if [ "$major" -lt 15 ] || { [ "$major" -eq 15 ] && [ "$minor" -lt 1 ]; }; then
  say "Apple Intelligence starts at macOS 15.1, so there is nothing to delete."
  exit 0
fi

dir="$(/usr/bin/mktemp -d /private/var/tmp/removemacai.XXXXXX)" || exit 1
trap '/bin/rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM
/bin/chmod 755 "$dir"

for try in 1 2 3; do
  /usr/bin/curl -fsSL --connect-timeout 20 --max-time 300 -o "$dir/download.tar.gz" "$URL" && break
  [ "$try" = 3 ] && { say "could not download $URL"; exit 1; }
  /bin/sleep 5
done
/usr/bin/tar -xzf "$dir/download.tar.gz" -C "$dir" removemacai || { say "could not unpack the download"; exit 1; }
/usr/bin/codesign --verify --strict \
  -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$dir/removemacai" 2>/dev/null \
  || { say "the download isn't signed by RemoveMacAI's developer, so it was not run"; exit 1; }
/usr/sbin/chown -R root:wheel "$dir"
/bin/chmod 755 "$dir/removemacai"

"$dir/removemacai" fleet --wait "$WAIT_MINUTES"
