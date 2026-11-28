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

# 2. The base bundle: UNKERNEL_BUNDLE, a local build, or the npm package.
pkg="$repo/.toolchain/unkernel-pkg"
npm_bundle() {
    if [ ! -f "$pkg/package/dist/unkernel.wasm" ]; then
        rm -rf "$pkg"; mkdir -p "$pkg"
        (cd "$pkg" && npm pack "unkernel@$version" >/dev/null && tar -xzf unkernel-*.tgz)
    fi
    printf '%s\n' "$pkg/package/dist/unkernel.wasm"
}
if [ -z "$bundle" ] && [ -f "$unkernel/vendor/build/bundle/unkernel.wasm" ]; then
    bundle="$unkernel/vendor/build/bundle/unkernel.wasm"
fi
if [ -z "$bundle" ]; then
    bundle=$(npm_bundle)
fi
[ -f "$bundle" ] || { echo "no base bundle $bundle" >&2; exit 1; }

# 3. The base init makes the /dev, /proc, /sys, /run and /data mount points
# of the new root, which the moves after pivot_root use; a release base's
# init may not, so patch it. Extract the bundle's initramfs, patch its init,
# and re-bundle (bundle.mjs replaces the unkernel.* custom sections, so the
# kernel is reused). An initramfs without /init and /bin/busybox cannot
# boot; a bundle this script once rebuilt wrongly has one, so a base like
# that is dropped in favour of the npm package.
work=$(mktemp -d)
restore=("rm -rf '$work'")
trap "$(printf '%s; ' "${restore[@]}")" EXIT

# initrd WASM OUT: the unkernel.initrd payload of WASM (raw or gzipped cpio).
initrd() {
    node --input-type=module - "$1" "$2" "$unkernel/kernel/tools/bundle.mjs" <<'JS'
import { readFile, writeFile } from "node:fs/promises";
const { sections } = await import(process.argv[4]);
const wasm = await readFile(process.argv[2]);
for (const s of sections(wasm)) {
    if (s.id === 0 && s.name === "unkernel.initrd") {
        // The section is [id][size][name length][name][payload]; skip the header.
        let p = s.start + 1;
        const uleb = () => { let v = 0, sh = 1, c; do { c = wasm[p++]; v += (c & 0x7f) * sh; sh *= 128; } while (c & 0x80); return v; };
        uleb();                      // the section's size
        const nameLen = uleb();      // p += uleb() would read p first
        p += nameLen;
        await writeFile(process.argv[3], wasm.subarray(p, s.end));
        process.exit(0);
    }
}
process.exit("build-web: no unkernel.initrd section in " + process.argv[2]);
JS
}

# unpack INITRD DIR: the initramfs files in DIR; false when the init or its
# shell is not there.
unpack() {
    mkdir -p "$2"
    if gzip -t "$1" 2>/dev/null; then
        gzip -dc "$1" > "$work/base.cpio"
    else
        cp "$1" "$work/base.cpio"
    fi
    (cd "$2" && cpio -idm < "$work/base.cpio" >/dev/null 2>&1 || true)
    rm -f "$work/base.cpio"
    [ -e "$2/init" ] && [ -e "$2/bin/busybox" ]
}

root="$work/root"
initrd "$bundle" "$work/base.initrd"
if ! unpack "$work/base.initrd" "$root"; then
    echo "base: $bundle has no usable initramfs; using the npm package" >&2
    bundle=$(npm_bundle)
    initrd "$bundle" "$work/base.initrd"
    rm -rf "$root"
    unpack "$work/base.initrd" "$root" ||
        { echo "base: no usable initramfs in $bundle" >&2; exit 1; }
fi
python3 -I - "$root/init" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
if 'mkdir -p "$1"/dev' not in s:
    old = 'mount -t overlay overlay -o "lowerdir=/kw/layer:/kw/distro,upperdir=$1,workdir=$2,redirect_dir=off,index=off,xino=off,metacopy=off" /mnt'
    new = ('# rpos: root mount points\n'
           '\tmkdir -p "$1"/dev "$1"/proc "$1"/sys "$1"/run "$1"/data "$1"/tmp\n'
           '\t' + old)
    if old not in s:
        sys.exit('base init: the overlay mount line was not found')
    open(p, 'w').write(s.replace(old, new, 1))
PY
chmod 755 "$root/init"
# The files are unpacked as this user; the archive keeps them root-owned.
(cd "$root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$work/patched.cpio.gz")
list=$(gzip -dc "$work/patched.cpio.gz" | cpio -it 2>/dev/null || true)
for f in init bin/busybox; do
    # cpio writes the names without the leading "./" find gives it.
    printf '%s\n' "$list" | grep -qxE "(\./)?$f" ||
        { echo "base: the repacked initramfs lost $f" >&2; exit 1; }
done
# bundle() replaces every unkernel.* section, so the base's command line,
# data disk template and SMP patch go back after it: the page uses them
# (the command line, a Disk, more than one CPU).
out="$unkernel/vendor/build/bundle/unkernel.wasm"
mkdir -p "$unkernel/vendor/build/bundle"
node --input-type=module - "$bundle" "$work/patched.cpio.gz" "$out" \
    "$unkernel/kernel/tools/bundle.mjs" <<'JS'
import { readFile, writeFile, rename } from "node:fs/promises";
const { bundle, sections } = await import(process.argv[5]);
const src = await readFile(process.argv[2]);
const initrd = await readFile(process.argv[3]);
const out = process.argv[4];
const keep = ["unkernel.cmdline", "unkernel.datadisk", "unkernel.kernel.smp.kwpatch"];
const extra = sections(src).filter((s) => s.id === 0 && keep.includes(s.name));
const bytes = Buffer.concat([
    Buffer.from(bundle(src, initrd, { gzip: false }).bytes),
    ...extra.map((s) => src.subarray(s.start, s.end)),
]);
const got = new Set(sections(bytes).filter((s) => s.id === 0).map((s) => s.name));
for (const n of ["unkernel.initrd", ...extra.map((s) => s.name)])
    if (!got.has(n)) throw new Error(`the bundle lost ${n}`);
await writeFile(out + ".tmp", bytes);
await rename(out + ".tmp", out);
console.log(`bundled ${out} (kept ${extra.map((s) => s.name).join(", ") || "no other sections"})`);
JS
bundle="$out"

# 4. The page's image directory and distros.json, both from the bundle.
rm -rf "$distro_dir"; mkdir -p "$distro_dir"
ln -f "$image" "$distro_dir/rpos.$format" 2>/dev/null ||
    cp "$image" "$distro_dir/rpos.$format"
cp "$unkernel/vendor/build/distro/rpos.id" "$distro_dir/rpos.id"
node "$unkernel/guest/tools/distros-json.mjs" "$distro_dir" --bundle "$bundle"

# 5. Dependencies and the page.
if [ ! -x "$unkernel/web/node_modules/.bin/vite" ]; then
    (cd "$unkernel" && pnpm install --frozen-lockfile)
fi
# The page's background is black: no wallpaper image, and no first-paint
# hint of the saved one. The rule goes in the HTML head, before the page's
# own inline hint style (it is !important, so it wins), so the page never
# paints the hint for a moment.
index_html="$unkernel/web/index.html"
if [ -f "$index_html" ] && ! grep -q 'rpos black page' "$index_html"; then
    cp "$index_html" "$index_html.rpos-bg.bak"
    restore+=("mv '$index_html.rpos-bg.bak' '$index_html'")
    python3 -I - "$index_html" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
css = ('<style>/* rpos black page */'
       'html,body,#app{background:#000 !important;background-image:none !important}'
       '#desktop{background:#000 !important;background-image:none !important}'
       '.wallpaper{display:none !important}'
       '</style>')
if '<head>' not in s:
    sys.exit('page index.html: no <head>')
open(p, 'w').write(s.replace('<head>', '<head>' + css, 1))
PY
fi
# The page's absolute image path (/distros/<name>-<sha>.erofs) does not work
# under the GitHub Pages project path; make it relative, and restore the
# checkout afterwards.
kernel_ts="$unkernel/web/scripts/kernel.ts"
if [ -f "$kernel_ts" ] && grep -q 'd\.url = `/distros/' "$kernel_ts"; then
    cp "$kernel_ts" "$kernel_ts.rpos-base.bak"
    restore+=("mv '$kernel_ts.rpos-base.bak' '$kernel_ts'")
    sed -i 's|d\.url = `/distros/|d.url = `./distros/|' "$kernel_ts"
fi
if [ ${#restore[@]} -gt 0 ]; then
    trap "$(printf '%s; ' "${restore[@]}")" EXIT
fi
(cd "$unkernel/web" &&
    KW_KERNEL="$bundle" \
    KW_DISTROS="$distro_dir" \
    KW_GL="${KW_GL:-0}" \
    KW_VK="${KW_VK:-0}" \
        pnpm exec vite build --base=./)

# 6. The deployable Node server.
rm -rf "$repo/.output"
cp -a "$unkernel/web/.output" "$repo/.output"
if [ "${PAGES:-0}" = 1 ]; then
    cp "$repo/deploy/CNAME" "$repo/.output/public/CNAME"
fi

echo
echo "Built $repo/.output"
if [ -f "$repo/.output/server/index.mjs" ]; then
    echo "Run it with:"
    echo "  node '$repo/.output/server/index.mjs'"
    echo "Then open http://localhost:3000/ (the page defaults to rpos)."
else
    echo "Static output (the GitHub Pages preset): serve .output/public/"
fi
