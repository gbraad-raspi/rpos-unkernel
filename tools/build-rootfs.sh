#!/usr/bin/env bash
# Builds the Raspberry Pi OS desktop arm64 rootfs tarball that the unkernel
# distro image is made from.
#
#   tools/build-rootfs.sh
#   tools/build-rootfs.sh --no-extract   # reuse .build/rootfs/rootfs-dump
#
# The result is .build/out/rpos-desktop-arm64.tar.gz. The image is the
# official 2026-10-06 Trixie arm64 desktop release (rootfs.env); its ext4
# root partition is read with debugfs, so no root or loop device is needed.
# The unkernel distro uses it through RPOS_TARBALL=... or the release URL in
# distro/rpos/pins.sh. KEEP_IMAGE=1 keeps the image and its .xz for a rerun.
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
extract=1

for arg in "$@"; do
    case "$arg" in
        --no-extract) extract=0 ;;
        *) echo "usage: $0 [--no-extract]" >&2; exit 2 ;;
    esac
done

mkdir -p "$work" "$out"

if [ "$extract" = 1 ]; then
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
    # rdump cannot chown as an ordinary user; modes and contents are what matter.
    debugfs -R "rdump / $dump" "$img?offset=$offset" 2>&1 |
        grep -v 'Operation not permitted' || true
    [ -x "$dump/usr/bin/labwc" ] || {
        echo "rootfs extraction is incomplete: $dump/usr/bin/labwc is missing" >&2; exit 1; }
    if [ "${KEEP_IMAGE:-0}" = 0 ]; then
        rm -f "$image" "$img"
    fi
fi

[ -d "$dump" ] || { echo "$dump is missing; run without --no-extract" >&2; exit 1; }

echo "== trimming what the page does not need"
rm -rf "$dump/boot" "$dump/lib/modules" "$dump/usr/lib/modules" \
    "$dump/usr/lib/firmware" "$dump/usr/share/doc" "$dump/usr/share/man" \
    "$dump/usr/share/locale" "$dump/usr/share/info" "$dump/usr/src" \
    "$dump/usr/include" "$dump/usr/share/help" "$dump/usr/share/userguide" \
    "$dump/usr/share/pocketsphinx" "$dump/usr/share/python-babel-localedata" \
    "$dump/usr/share/i18n" "$dump/usr/share/hplip" "$dump/usr/share/liblouis" \
    "$dump/usr/share/cups" "$dump/usr/lib/cups" \
    "$dump/usr/lib/udev" "$dump/usr/lib/git-core" "$dump/usr/lib/gcc" \
    "$dump/usr/lib/raspi-firmware" "$dump/usr/lib/7zip" "$dump/usr/lib/firefox" \
    "$dump/usr/bin/firefox" "$dump/usr/share/applications/firefox.desktop" \
    "$dump/lost+found" "$dump/var/cache/apt" "$dump/var/lib/apt/lists" \
    "$dump/var/log" "$dump/tmp" "$dump/run" "$dump/opt/vc"
mkdir -p "$dump/tmp" "$dump/var/log" "$dump/var/cache/apt" \
    "$dump/var/lib/apt/lists" "$dump/var/cache/apt/archives/partial"
chmod 1777 "$dump/tmp"
# systemd-resolved owns this link; the kw layer's DHCP writes the file.
rm -f "$dump/etc/resolv.conf"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$dump/etc/resolv.conf"
chmod 644 "$dump/etc/resolv.conf"

# The Pi OS X11 session should not start a polkit agent: the kw layer has no
# logind session, so it would show "No session for pid" at login.
if [ -f "$dump/etc/xdg/lxsession/rpd-x/desktop.conf" ]; then
    sed -i 's|^polkit/command=.*|polkit/command=|' \
        "$dump/etc/xdg/lxsession/rpd-x/desktop.conf"
fi
rm -f "$dump/etc/xdg/autostart/lxpolkit.desktop" \
      "$dump/etc/xdg/autostart/polkit-mate-authentication-agent-1.desktop"

echo "== restoring setuid bits that debugfs rdump drops"
for f in usr/bin/sudo usr/bin/su usr/bin/passwd usr/bin/chsh usr/bin/chfn \
         usr/bin/newgrp usr/bin/mount usr/bin/umount usr/bin/ping \
         usr/bin/fusermount3 usr/bin/pkexec usr/lib/openssh/ssh-keysign \
         usr/lib/polkit-1/polkit-agent-helper-1; do
    [ -f "$dump/$f" ] && chmod 4755 "$dump/$f"
done

echo "== packing $tarball"
tar --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
    --hard-dereference \
    --exclude='./dev' --exclude='./dev/*' \
    --exclude='./proc' --exclude='./proc/*' \
    --exclude='./sys' --exclude='./sys/*' \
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
