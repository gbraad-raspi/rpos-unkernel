# SPDX-License-Identifier: GPL-2.0-or-later
# Pinned inputs of the Raspberry Pi OS image (build.sh), sourced. The
# rootfs tarball is built by tools/build-rootfs.sh from the pinned desktop
# image and published by the rootfs workflow. RPOS_TARBALL=file overrides
# the download, which is how a local build works before a release exists.
RPOS_VERSION=trixie-2026-10-06-desktop
RPOS_TARBALL_NAME=rpos-desktop-arm64.tar.gz
RPOS_URL="https://github.com/gbraad-raspi/rpos-unkernel/releases/download/rpos-r1/$RPOS_TARBALL_NAME"
# Filled by tools/build-rootfs.sh after the release asset is made.
RPOS_SHA256=966feb582b2c40235c2f36cd0e2564ae4b27b58110a616133419fa9f04e2a9d5
