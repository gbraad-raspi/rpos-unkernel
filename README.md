# Raspberry Pi OS for unkernel

Raspberry Pi OS Lite arm64 for unkernel. The console user is `user` (uid 1000)
with passwordless sudo and apt. The image has no Raspberry Pi OS desktop; the
page shows unkernel's own terminal and display.

## Build

```sh
tools/build-rootfs.sh
RPOS_TARBALL="$PWD/.build/out/raspios-trixie-arm64-lite-rootfs.tar.gz" \
  tools/build-distro.sh
npx unkernel --distro ~/Projects/various/unkernel/vendor/build/distro/rpos.ext4
```

The image is `rpos.ext4` (or `rpos.erofs`). Zig 0.16 adds glimmer; without it
the image still builds.

## GitHub Pages

Push to `main`. In **Settings > Pages**, set the source to **GitHub Actions**
and the custom domain to `rpos.gbraad.nl`; point DNS at the Pages host. The
workflow builds the erofs image and the page and deploys `.output/public`.

Pages allows a 1 GB site. The ext4 image is 1.1 GB, so Pages uses erofs.

## Layout

| Path | What |
| --- | --- |
| `tools/build-rootfs.sh` | Pinned Raspberry Pi OS Lite rootfs tarball |
| `tools/build-distro.sh` | Copies the distro into unkernel and builds the image |
| `tools/build-web.sh` | Builds the unkernel page with rpos only |
| `distro/rpos/` | The distro build and the files added to the image |
| `deploy/` | Docker, Caddy and Pages notes |

## Limits

- No Raspberry Pi OS desktop; the image is Lite.
- No systemd or logind; `kw-init` starts the shell, network and `kwtty`.
- The erofs build uses unkernel's pinned erofs-utils.
- The image is large; a local file is faster than HTTP.
