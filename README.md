# Raspberry Pi OS for unkernel

Raspberry Pi OS desktop arm64 for unkernel. It starts the Pi OS LXDE session
(openbox-rpd, lxpanel-pi, pcmanfm-pi) on the kw framebuffer, which the page
shows as its display. The console user is `user` (uid 1000) with passwordless
sudo and apt. Chromium and lxterminal are in the image.

## Build

```sh
tools/build-rootfs.sh
RPOS_TARBALL="$PWD/.build/out/rpos-desktop-arm64.tar.gz" \
  KW_DISTRO_FORMATS=erofs KW_EROFS_COMPRESS=zstd,level=19 \
  tools/build-distro.sh
npx unkernel --distro ~/Projects/various/unkernel/vendor/build/distro/rpos.erofs
```

Zig 0.16 builds glimmer. The desktop is trimmed to fit the GitHub Pages site:
Chromium stays; Firefox, firmware, locales, docs and printer support go.

## GitHub Pages

Push to `main`. The workflow builds the desktop rootfs tarball, the erofs
image and the page, and deploys `.output/public`. In **Settings > Pages**, use
**GitHub Actions**; the page works at the project URL. For the root custom
domain, set `rpos.gbraad.nl` and point DNS at the Pages host.

Pages allows a 1 GB site. The desktop erofs image is close to that limit; the
trim list in `tools/build-rootfs.sh` and `distro/rpos/build.sh` keeps it there.

## Layout

| Path | What |
| --- | --- |
| `tools/build-rootfs.sh` | Pinned Raspberry Pi OS desktop rootfs tarball |
| `tools/build-distro.sh` | Copies the distro into unkernel and builds the image |
| `tools/build-web.sh` | Builds the unkernel page with rpos only |
| `distro/rpos/` | The distro build, `kw-init`, `kw-desktop` and the image files |
| `deploy/` | Docker, Caddy and Pages notes |

## Limits

- No systemd or logind: `kw-init` starts the kw layer, the console and
  `kw-desktop` (Xorg on `/dev/fb0` and the LXDE session).
- The page's display view shows the framebuffer; the terminal stays available.
- The desktop image is large; a local file is faster than HTTP.
