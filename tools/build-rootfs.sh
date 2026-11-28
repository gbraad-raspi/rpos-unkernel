#!/usr/bin/env bash
# Builds the Raspberry Pi OS Lite arm64 rootfs tarball that the unkernel
# distro image is made from.
#
#   tools/build-rootfs.sh
#
# The result is .build/out/raspios-trixie-arm64-lite-rootfs.tar.gz, with a
# fixed owner, mode and time for every entry, so a rebuild is reproducible.
# The unkernel distro uses it through RPOS_TARBALL=... or the release URL in
# distro/rpos/pins.sh.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
# shellcheck source=../rootfs.env
. "$repo/rootfs.env"
work=${ROOTFS_WORK:-"$repo/.build/rootfs"}
out=${ROOTFS_OUT:-"$repo/.build/out"}
image="$work/${RPOS_IMAGE_URL##*/}"
img="${image%.xz}"
dump="$work/rootfs"
tarball="$out/$RPOS_TARBALL_NAME"

mkdir -p "$work" "$out"

if [ ! -f "$image" ]; then
    echo "== downloading $RPOS_IMAGE_URL"
    curl -fL --retry 4 --retry-all-errors -o "$image.part" "$RPOS_IMAGE_URL"
    mv "$image.part" "$image"
fi
actual=$(sha256sum "$image" | cut -d' ' -f1)
[ "$actual" = "$RPOS_IMAGE_SHA256" ] || {
    echo "sha256 mismatch for $image: $actual" >&2; exit 1; }

if [ ! -f "$img" ]; then
    echo "== decompressing"
    xz -dk -T0 "$image"
fi

echo "== locating the root partition"
start=$(sfdisk -d "$img" | sed -n 's/^.*\.img2 *: *start= *\([0-9][0-9]*\).*/\1/p')
[ -n "$start" ] || { echo "could not find the root partition in $img" >&2; exit 1; }
offset=$((start * 512))

echo "== extracting the rootfs"
rm -rf "$dump"
mkdir -p "$dump"
debugfs -R "rdump / $dump" "$img?offset=$offset" 2>&1 |
    grep -v 'Operation not permitted' || true
[ -x "$dump/usr/bin/bash" ] || {
    echo "rootfs extraction is incomplete: $dump/usr/bin/bash is missing" >&2; exit 1; }

echo "== trimming what unkernel does not use"
rm -rf "$dump/boot" "$dump/lib/modules" "$dump/lib/firmware" \
    "$dump/usr/lib/firmware" "$dump/usr/share/doc" "$dump/usr/share/man" \
    "$dump/usr/share/locale" "$dump/var/lib/apt/lists" "$dump/var/cache/apt" \
    "$dump/var/log" "$dump/tmp" "$dump/opt/vc"
mkdir -p "$dump/tmp" "$dump/var/log" "$dump/var/cache/apt" \
    "$dump/var/lib/apt/lists" "$dump/var/cache/apt/archives/partial"
chmod 1777 "$dump/tmp"
# systemd-resolved owns this link; the kw layer's DHCP writes the file.
rm -f "$dump/etc/resolv.conf"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$dump/etc/resolv.conf"
chmod 644 "$dump/etc/resolv.conf"

echo "== restoring setuid bits that debugfs rdump drops"
for f in usr/bin/sudo usr/bin/su usr/bin/passwd usr/bin/chsh usr/bin/chfn \
         usr/bin/newgrp usr/bin/mount usr/bin/umount usr/bin/ping \
         usr/bin/fusermount3 usr/bin/pkexec usr/lib/openssh/ssh-keysign \
         usr/lib/polkit-1/polkit-agent-helper-1; do
    [ -f "$dump/$f" ] && chmod 4755 "$dump/$f"
done

echo "== packing $tarball"
tar --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
    -C "$dump" -cf - . | pigz -6 > "$tarball"

sha=$(sha256sum "$tarball" | cut -d' ' -f1)
size=$(stat -c %s "$tarball")
cat > "$out/rootfs.pins.env" <<EOF
RPOS_TARBALL=$tarball
RPOS_TARBALL_NAME=$RPOS_TARBALL_NAME
RPOS_SHA256=$sha
RPOS_SIZE=$size
EOF

echo "== done"
ls -lh "$tarball"
echo "sha256: $sha"
echo
echo "Build the unkernel distro with:"
echo "  RPOS_TARBALL='$tarball' KW_DISTRO_FORMATS=ext4 \\"
echo "    ~/Projects/various/unkernel/guest/build.sh distro rpos"
echo
echo "For a release, put this in distro/rpos/pins.sh:"
echo "  RPOS_SHA256=$sha"
