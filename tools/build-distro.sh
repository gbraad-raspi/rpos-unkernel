#!/usr/bin/env bash
# Copies this distro into an unkernel checkout and builds its image.
#
#   tools/build-distro.sh [UNKERNEL_DIR]
#
# Uses .build/out/rpos-desktop-arm64.tar.gz (run tools/build-rootfs.sh first)
# and .toolchain/zig-* for glimmer when present.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
# shellcheck source=../rootfs.env
. "$repo/rootfs.env"
unkernel=${1:-${UNKERNEL:-"$HOME/Projects/various/unkernel"}}
rootfs=${RPOS_TARBALL:-"$repo/.build/out/$RPOS_TARBALL_NAME"}
zig=${ZIG:-$(ls -d "$repo"/.toolchain/zig-*/zig 2>/dev/null | head -1 || true)}

[ -f "$rootfs" ] || {
    echo "no $rootfs; run tools/build-rootfs.sh first" >&2; exit 1; }

bash "$repo/tools/install-into-unkernel.sh" "$unkernel"

echo "== building rpos with ${KW_DISTRO_FORMATS:-ext4}"
# Call the distro's build.sh directly: guest/build.sh distro also runs the
# index, which needs a base bundle this local build may not have. The web
# build writes distros.json with the bundle it uses.
(
    export PATH="/usr/sbin:/sbin:$PATH"
    export ZIG="$zig"
    export RPOS_TARBALL="$rootfs"
    export KW_DISTRO=rpos
    export KW_DISTRO_DIR="$unkernel/guest/distro/rpos"
    export KW_DISTRO_FORMATS="${KW_DISTRO_FORMATS:-ext4}"
    export KW_DISTRO_HINT="${KW_DISTRO_HINT:-0}"
    bash "$KW_DISTRO_DIR/build.sh"
)
