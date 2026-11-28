#!/usr/bin/env bash
# Builds the unkernel web page with the rpos distro as its only image, and
# copies the Node server output to .output/ for deploy/.
#
#   tools/build-web.sh
#
# Needs an unkernel checkout (UNKERNEL, default ~/Projects/various/unkernel),
# the image (this runs tools/build-distro.sh), a base bundle (UNKERNEL_BUNDLE,
# or a local build, or the npm package), Node 24 and pnpm. The npm commands
# use the proxy variables when set.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
unkernel=${UNKERNEL:-"$HOME/Projects/various/unkernel"}
version=${UNKERNEL_VERSION:-0.2.0-261127-3b71fa5}
format=${KW_DISTRO_FORMATS:-ext4}
distro_dir="$repo/.build/web/distros"
bundle=${UNKERNEL_BUNDLE:-""}
node_bin=${NODE:-$(ls -d "$repo"/.toolchain/node-*/bin/node 2>/dev/null | head -1 || true)}
if [ -z "$node_bin" ]; then
    node_bin=$(command -v node || true)
fi
[ -n "$node_bin" ] || { echo "need Node 24 (set NODE=)" >&2; exit 1; }
export PATH="$(dirname "$node_bin"):$PATH"

# 1. The image.
image="$unkernel/vendor/build/distro/rpos.$format"
if [ ! -f "$image" ] || [ "${RPOS_REBUILD:-0}" = 1 ]; then
    KW_DISTRO_FORMATS="$format" KW_DISTRO_HINT="${KW_DISTRO_HINT:-0}" \
        bash "$here/build-distro.sh" "$unkernel"
fi
[ -f "$image" ] || { echo "no $image" >&2; exit 1; }

# 2. The base bundle: a local one, the npm package, or UNKERNEL_BUNDLE.
if [ -z "$bundle" ] && [ -f "$unkernel/vendor/build/bundle/unkernel.wasm" ]; then
    bundle="$unkernel/vendor/build/bundle/unkernel.wasm"
fi
if [ -z "$bundle" ]; then
    pkg="$repo/.toolchain/unkernel-pkg"
    if [ ! -f "$pkg/package/dist/unkernel.wasm" ]; then
        rm -rf "$pkg"; mkdir -p "$pkg"
        (cd "$pkg" && npm pack "unkernel@$version" >/dev/null && tar -xzf unkernel-*.tgz)
    fi
    bundle="$pkg/package/dist/unkernel.wasm"
fi

# 3. The page's image directory and distros.json, both from the bundle.
rm -rf "$distro_dir"; mkdir -p "$distro_dir"
ln -f "$image" "$distro_dir/rpos.$format" 2>/dev/null ||
    cp "$image" "$distro_dir/rpos.$format"
cp "$unkernel/vendor/build/distro/rpos.id" "$distro_dir/rpos.id"
node "$unkernel/guest/tools/distros-json.mjs" "$distro_dir" --bundle "$bundle"

# 4. Dependencies and the page.
if [ ! -x "$unkernel/web/node_modules/.bin/vite" ]; then
    (cd "$unkernel" && pnpm install --frozen-lockfile)
fi
# The page's absolute image path (/distros/<name>-<sha>.erofs) does not work
# under the GitHub Pages project path; make it relative, and restore the
# checkout afterwards.
kernel_ts="$unkernel/web/scripts/kernel.ts"
if [ -f "$kernel_ts" ] && grep -q 'd\.url = `/distros/' "$kernel_ts"; then
    cp "$kernel_ts" "$kernel_ts.rpos-base.bak"
    trap 'mv "$kernel_ts.rpos-base.bak" "$kernel_ts"' EXIT
    sed -i 's|d\.url = `/distros/|d.url = `./distros/|' "$kernel_ts"
fi
(cd "$unkernel/web" &&
    KW_KERNEL="$bundle" \
    KW_DISTROS="$distro_dir" \
    KW_GL="${KW_GL:-0}" \
    KW_VK="${KW_VK:-0}" \
        pnpm exec vite build --base=./)

# 5. The deployable Node server.
rm -rf "$repo/.output"
cp -a "$unkernel/web/.output" "$repo/.output"
if [ "${PAGES:-0}" = 1 ]; then
    cp "$repo/deploy/CNAME" "$repo/.output/public/CNAME"
fi

echo
echo "Built $repo/.output"
echo "Run it with:"
echo "  node '$repo/.output/server/index.mjs'"
echo "Then open http://localhost:3000/ (the page defaults to rpos)."
