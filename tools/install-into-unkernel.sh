#!/usr/bin/env bash
# Links this repository's distro into an unkernel checkout, where
# guest/build.sh finds it as guest/distro/rpos.
#
#   tools/install-into-unkernel.sh [UNKERNEL_DIR]
#
# UNKERNEL_DIR defaults to $UNKERNEL, then ~/Projects/various/unkernel.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
unkernel=${1:-${UNKERNEL:-"$HOME/Projects/various/unkernel"}}
distro="$unkernel/guest/distro/rpos"

[ -d "$unkernel/guest/lib" ] || {
    echo "not an unkernel checkout: $unkernel" >&2; exit 1; }

# A symlink would make build.sh's relative ../../lib resolve through the
# link target, so copy the distro into the checkout instead. Run this again
# after changing the distro.
if [ -e "$distro" ]; then
    if [ -L "$distro" ] || [ -f "$distro/build.sh" ]; then
        rm -rf "$distro"
    else
        echo "$distro exists and is not this distro; move it away first" >&2
        exit 1
    fi
fi
mkdir -p "$distro"
cp -a "$repo/distro/rpos/." "$distro/"
echo "installed $distro from $repo/distro/rpos"
echo
echo "Build the image with:"
echo "  RPOS_TARBALL='$repo/.build/out/raspios-trixie-arm64-lite-rootfs.tar.gz' \\"
echo "    KW_DISTRO_FORMATS=ext4 \\"
echo "    $unkernel/guest/build.sh distro rpos"
