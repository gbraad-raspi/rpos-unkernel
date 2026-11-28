#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# The Raspberry Pi OS distro image for unkernel: vendor/build/distro/rpos.
# {erofs,ext4}, the read-only root that the base initramfs mounts under the
# root overlay. It is the arm64 desktop image's root file system, trimmed,
# with the unkernel user and an init that starts the kw layer and the LXDE
# session instead of systemd.
#
#   /usr/sbin/init            -> /usr/local/sbin/kw-init: the kw layer's
#                             rc, welcome and net, a login shell on hvc0
#                             and kwtty serve (respawned); poweroff, halt
#                             and reboot signal it; shutdown at the end
#   /usr/lib/kw-distro        "rpos"
#   /usr/lib/kw-image         rpos-<version>-<hash of the tree>
#   user                      the default user of the console and kwtty
#                             sessions (uid 1000, /bin/bash, /home/user
#                             with /etc/skel's files and the README), in
#                             sudo, audio, video, input and users; sudo
#                             without a password (/etc/sudoers.d/kw-user)
#
# Build (after tools/build-rootfs.sh and tools/install-into-unkernel.sh):
#
#   RPOS_TARBALL=... KW_DISTRO_FORMATS=ext4 \
#     ~/Projects/various/unkernel/guest/build.sh distro rpos
#
# Zig 0.16 (ZIG=... or on PATH) builds /usr/bin/glimmer; without it the
# image is built without glimmer, with a warning.
set -euo pipefail

. "$(dirname "$0")/../../lib/env.sh"   # root, build, guest, dl, base_bundle, zig
. "$guest/lib/stage.sh"                # distro_unpack, install_tree, install_common, install_user, install_readme
. "$guest/lib/image.sh"                # distro_images
. "$(dirname "$0")/pins.sh"            # RPOS_*
umask 022
here="$guest/distro/rpos"

if [ -z "${RPOS_TARBALL:-}" ] && [ -z "$RPOS_SHA256" ]; then
	echo "rpos: set RPOS_TARBALL to the tarball from tools/build-rootfs.sh," \
		"or fill RPOS_SHA256 in distro/rpos/pins.sh" >&2
	exit 2
fi

distro_unpack rpos RPOS
# install_tree strips a header block from every file; it cannot take the
# empty .keep files, which the loop below creates in the stage instead.
rm -f "$here"/rootfs/mnt/*/.keep
install_tree "$here/rootfs" "$stage"

# The desktop image is large. Keep the LXDE session, Chromium and its
# libraries; drop what the page does not need. The same list is in
# tools/build-rootfs.sh, so a release tarball that was not trimmed there
# still fits the 1 GiB GitHub Pages site.
rm -rf "$stage/boot" "$stage/lib/modules" "$stage/usr/lib/modules" \
	"$stage/usr/lib/firmware" "$stage/usr/share/doc" "$stage/usr/share/man" \
	"$stage/usr/share/locale" "$stage/usr/share/info" "$stage/usr/src" \
	"$stage/usr/include" "$stage/usr/share/help" "$stage/usr/share/userguide" \
	"$stage/usr/share/pocketsphinx" "$stage/usr/share/python-babel-localedata" \
	"$stage/usr/share/i18n" "$stage/usr/share/hplip" "$stage/usr/share/liblouis" \
	"$stage/usr/share/cups" "$stage/usr/lib/cups" \
	"$stage/usr/lib/udev" "$stage/usr/lib/git-core" "$stage/usr/lib/gcc" \
	"$stage/usr/lib/raspi-firmware" "$stage/usr/lib/7zip" "$stage/usr/lib/firefox" \
	"$stage/usr/bin/firefox" "$stage/usr/share/applications/firefox.desktop" \
	"$stage/opt/vc" "$stage/var/cache/apt" "$stage/var/lib/apt/lists"

# The base init moves /dev, /proc, /sys, /run, /data and a tmpfs onto these
# directories of the new root (guest/base/initramfs/init). Without them the
# moves fail, /proc is never mounted, and no shell or desktop starts. The
# .keep files keep the otherwise empty directories in the tar and the image.
for d in dev proc sys run data tmp; do
	mkdir -p "$stage/mnt/$d"
	: > "$stage/mnt/$d/.keep"
done

if [ -n "${zig:-}" ] && [ -x "$zig" ]; then
	install_common "$stage"
elif command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
	aarch64-linux-gnu-gcc -static -O2 -s -o "$stage/usr/bin/glimmer" \
		"$guest/src/glimmer.c" -lm && chmod 755 "$stage/usr/bin/glimmer" ||
		echo "rpos: WARNING: could not build glimmer with aarch64-linux-gnu-gcc" >&2
else
	echo "rpos: WARNING: no Zig 0.16 or aarch64-linux-gnu-gcc: /usr/bin/glimmer is not built" >&2
fi

# Interactive shells get the kw layer's profile (PATH, shims).
grep -qs '/usr/lib/kw/shrc' "$stage/etc/bash.bashrc" 2>/dev/null ||
	echo '[ -r /usr/lib/kw/shrc ] && . /usr/lib/kw/shrc' >> "$stage/etc/bash.bashrc"

chmod 0440 "$stage/etc/sudoers.d/kw-user"

# Raspberry Pi OS's image has a placeholder pi user at uid 1000 and its
# group. unkernel's user is also "user" at uid 1000, so remove it first.
if awk -F: '$1 == "pi" || $3 == 1000 { f = 1 } END { exit !f }' "$stage/etc/passwd" 2>/dev/null; then
	echo "rpos: removing the image's placeholder pi user (uid 1000)"
	for f in passwd shadow group gshadow; do
		[ -f "$stage/etc/$f" ] && sed -i '/^pi:/d' "$stage/etc/$f"
	done
	for f in group gshadow; do
		[ -f "$stage/etc/$f" ] || continue
		awk -F: -v OFS=: '{
			n = split($4, m, ","); s = ""
			for (i = 1; i <= n; i++) if (m[i] != "pi") s = s == "" ? m[i] : s "," m[i]
			$4 = s; print
		}' "$stage/etc/$f" > "$stage/etc/$f.kw" && cat "$stage/etc/$f.kw" > "$stage/etc/$f"
		rm -f "$stage/etc/$f.kw"
	done
fi

groups=
for g in sudo audio video input users; do
	grep -q "^$g:" "$stage/etc/group" && groups="$groups $g"
done
install_user "$stage" /bin/bash $groups

install_readme "$stage" rpos \
	NAME="Raspberry Pi OS" USERLAND="glibc, Debian" PKG="apt install" \
	MIRROR="Raspberry Pi's" AUTO=KW_AUTO_APT DISTRO=rpos \
	REPO=https://github.com/gbraad-raspi/rpos-unkernel

distro_images rpos "$stage" "$RPOS_TARBALL" "rpos-$RPOS_VERSION" "${user_owner[@]}"
