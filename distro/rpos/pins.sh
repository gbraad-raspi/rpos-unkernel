# SPDX-License-Identifier: GPL-2.0-or-later
# Pinned inputs of the Raspberry Pi OS image (build.sh), sourced. The
# rootfs tarball is built by tools/build-rootfs.sh from the pinned Lite
# image and published by the rootfs workflow. RPOS_TARBALL=file overrides
# the download, which is how a local build works before a release exists.
RPOS_VERSION=trixie-2026-10-06
RPOS_TARBALL_NAME=raspios-trixie-arm64-lite-rootfs.tar.gz
RPOS_URL="https://github.com/gbraad-raspi/rpos-unkernel/releases/download/rpos-r1/$RPOS_TARBALL_NAME"
# Filled by tools/build-rootfs.sh after the release asset is made.
RPOS_SHA256=b332e227dcc35830a5d26806c8d43e0476fd5d77d19264ed5f2087e504f9428d
