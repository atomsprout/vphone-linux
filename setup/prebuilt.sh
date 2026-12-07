#!/usr/bin/env bash
# Pack a clean, built Ubuntu 26.04 checkout. Never modify the build products.
set -Eeuo pipefail
# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
# shellcheck disable=SC1091
source "$VSETUP_ROOT/lib/apfs.sh"
[ "${1:-}" = pack ] && [ $# -ge 2 ] || die "usage: $0 pack OUTDIR [--module FILE.ko ...]"
[ "$(uname -m)" = x86_64 ] || die "pack requires x86_64 Linux"
[ "$(os_release ID):$(os_release VERSION_ID)" = ubuntu:26.04 ] || die "pack on Ubuntu 26.04"
shift
mkdir -p "$1"
OUT=$(realpath "$1"); shift
modules=("$VSETUP_SRC/.build/linux-apfs-rw/apfs.ko")
while [ $# -gt 0 ]; do
  [ "$1" = --module ] && [ $# -ge 2 ] || die "expected --module FILE.ko"
  modules+=("$2"); shift 2
done
for tool in git tar zstd strip patchelf ldd modinfo sha256sum python3; do
  have "$tool" || die "pack needs $tool"
done
cd "$VSETUP_SRC"
git update-index --refresh >/dev/null || die "tracked files differ from HEAD"
git diff HEAD --quiet --ignore-submodules=none || die "tracked files differ from HEAD"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DEST=$STAGE/vphone-wsl-tools
mkdir -p "$DEST"
git archive HEAD | tar -x -C "$DEST"
# Exclude guest material even if a future revision accidentally tracks it.
prune() {
  python3 - "$1" <<'PY'
import pathlib, shutil, sys
root = pathlib.Path(sys.argv[1])
def forbidden(p):
    parts = p.relative_to(root).parts
    return (any(x.lower() in {'devices', 'vms', 'firmware', 'runs', 'guest-resources', '.cache', '.git',
                              'vphonesigntestfixtures', 'evidence', 'documents', 'screenshots'} for x in parts)
            or any(x.lower().startswith('appleparavirtgpumetal') for x in parts)
            or p.name.lower() in {'openavb.bin', 'opensep.bin', 'avpbooter.vresearch1.bin', 'avpsepbooter.vresearch1.bin'}
            or p.suffix.lower() in {'.ipsw', '.dmg', '.im4p', '.im4m', '.ko'})
for p in sorted(root.rglob('*'), key=lambda p: len(p.parts), reverse=True):
    if forbidden(p):
        if p.is_dir() and not p.is_symlink(): shutil.rmtree(p)
        else: p.unlink()
PY
}
prune "$DEST"
cli=linux-create/.build/out/out/Products/Release-linux-x86_64/vphone-cli
qemu=qemu/build/qemu-system-aarch64
mux=.build/usbmuxd-32k/usbmuxd
signer=$(command -v rcodesign || true)
[ -n "$signer" ] || signer=$HOME/.cargo/bin/rcodesign
# Do not follow a build-product symlink into the user's cache.
no_cache() {
  python3 - "$1" "$HOME/.cache" <<'PY'
import os, pathlib, sys
source, cache = map(pathlib.Path, sys.argv[1:])
cache = cache.resolve()
paths = [source]
if source.is_dir():
    paths.extend(pathlib.Path(d) / f for d, _, files in os.walk(source, followlinks=True) for f in files)
for p in paths:
    if p.resolve().is_relative_to(cache):
        sys.exit(f"refusing cache input: {p}")
PY
}
copy_binary() {
  no_cache "$1"
  [ -x "$1" ] || die "missing built binary: $1"
  mkdir -p "$(dirname "$DEST/$2")"
  cp -L "$1" "$DEST/$2"
  strip --strip-unneeded "$DEST/$2"
}
copy_binary "$cli" "$cli"
copy_binary "$qemu" "$qemu"
copy_binary "$mux" "$mux"
copy_binary "$signer" bin/rcodesign
# SwiftPM may put resource bundles beside the executable.
shopt -s nullglob
for resource in "$(dirname "$cli")"/*.resources; do
  no_cache "$resource"
  cp -aL "$resource" "$DEST/$(dirname "$cli")/"
done
# Preserve upstream paths for resource lookup, without a source checkout or .git.
cli_source=${VPHONE_CLI:-$VSETUP_SRC/cpu-tree/vphone-cli-$VPHONE_CLI_VERSION}
[ -e "$cli_source/.git" ] || die "missing vphone-cli checkout: $cli_source"
cli_target="$DEST/cpu-tree/vphone-cli-$VPHONE_CLI_VERSION"
mkdir -p "$cli_target"
git -C "$cli_source" archive HEAD | tar -x -C "$cli_target"
prune "$cli_target"
# QEMU searches relative to its executable. -L also covers installed build prefixes.
[ -d qemu/pc-bios ] || die "missing qemu/pc-bios"
mkdir -p "$DEST/qemu/pc-bios"
no_cache qemu/pc-bios
cp -aL qemu/pc-bios/. "$DEST/qemu/pc-bios/"
# Build-generated data may override files in the source directory.
if [ -d qemu/build/pc-bios ]; then
  no_cache qemu/build/pc-bios
  cp -aL qemu/build/pc-bios/. "$DEST/qemu/pc-bios/"
fi
mkdir -p "$DEST/lib/swift"
# ldd includes transitive dependencies. Copy only libraries from the Swift toolchain;
# all other SONAMEs must be provided by Ubuntu runtime packages.
deps=$(ldd "$cli")
[[ $deps != *"not found"* ]] || die "unresolved vphone-cli libraries: $deps"
while read -r library; do
  [ -n "$library" ] || continue
  no_cache "$library"
  cp -L "$library" "$DEST/lib/swift/$(basename "$library")"
done < <(printf '%s\n' "$deps" | awk '$2 == "=>" && $3 ~ /\/lib\/swift\// {print $3}')
[ -n "$(find "$DEST/lib/swift" -name '*.so*' -print -quit)" ] || die "ldd found no Swift runtime"
for library in "$DEST/lib/swift/"*; do
  strip --strip-unneeded "$library"
  patchelf --set-rpath '$ORIGIN' "$library"
done
relative=$(realpath --relative-to="$DEST/$(dirname "$cli")" "$DEST/lib/swift")
patchelf --set-rpath "\$ORIGIN/$relative" "$DEST/$cli"
# Record actual Ubuntu providers, including transitive dependencies, for inspection.
: > "$DEST/ldd-packages.txt"
for binary in "$cli" "$qemu" "$mux" "$signer"; do
  deps=$(ldd "$binary" 2>&1) || {
    [[ $deps = *"not a dynamic executable"* || $deps = *"statically linked"* ]] && continue
    die "ldd failed: $binary: $deps"
  }
  [[ $deps != *"not found"* ]] || die "unresolved libraries: $binary: $deps"
  while read -r library; do
    case $library in */lib/swift/*) continue ;; esac
    dpkg-query -S "$library" 2>/dev/null >> "$DEST/ldd-packages.txt" ||
      dpkg-query -S "$(realpath "$library")" >> "$DEST/ldd-packages.txt" || die "no Ubuntu package owns $library"
  done < <(printf '%s\n' "$deps" | awk '$2 == "=>" {print $3}')
done
sort -u -o "$DEST/ldd-packages.txt" "$DEST/ldd-packages.txt"
mkdir -p "$DEST/modules" "$DEST/licenses"
releases=()
for module in "${modules[@]}"; do
  [ -f "$module" ] || die "missing APFS module: $module"
  [ "$(modinfo -F name "$module")" = apfs ] || die "not an APFS module: $module"
  release=$(modinfo -F vermagic "$module" | cut -d' ' -f1)
  [[ $release =~ ^[0-9][a-zA-Z0-9._+-]*$ ]] || die "invalid vermagic: $module"
  [ ! -e "$DEST/modules/apfs-$release.ko" ] || die "duplicate module for $release"
  cp "$module" "$DEST/modules/apfs-$release.ko"
  strip --strip-debug "$DEST/modules/apfs-$release.ko"
  releases+=("$release")
done
licenses() {
  local name=$1 dir=$2 file rel count=0
  [ -d "$dir" ] || { warn "license source absent: $dir"; return; }
  while IFS= read -r -d '' file; do
    rel=${file#"$dir"/}
    mkdir -p "$DEST/licenses/$name/$(dirname "$rel")"
    cp -L "$file" "$DEST/licenses/$name/$rel"
    count=$((count + 1))
  done < <(find "$dir" -type d \( -name .git -o -name build -o -name target \) -prune -o \
    -type f \( -iname 'license*' -o -iname 'copying*' -o -iname 'copyright*' -o -iname 'notice*' \) -print0)
  [ "$count" -gt 0 ] || warn "no license files found for $name under $dir"
}
for name in qemu reims-vgpu metal2vulkan; do licenses "$name" "$VSETUP_SRC/$name"; done
licenses usbmuxd "$VSETUP_SRC/.build/usbmuxd-32k/src"
licenses linux-apfs-rw "$VSETUP_SRC/.build/linux-apfs-rw"
licenses vphone-cli "$cli_source"
# Toolchain licenses are outside usr/lib/swift; locate the root from ldd.
swift_lib=$(ldd "$cli" | awk '$2 == "=>" && $3 ~ /\/lib\/swift\// {print $3; exit}')
licenses Swift "${swift_lib%%/usr/lib/swift/*}"
for dir in "$HOME"/.cargo/registry/src/*/apple-codesign-*; do licenses apple-codesign "$dir"; done
{
  echo format=1
  echo "commit=$(git rev-parse HEAD)"
  for name in qemu reims-vgpu metal2vulkan; do
    echo "$name=$(git rev-parse "HEAD:$name")"
  done
  echo "vphone_cli_ref=$VPHONE_CLI_REF"
  echo "vphone_cli_commit=$(git -C "$cli_source" rev-parse HEAD)"
  echo "apfs_commit=$APFS_RW_COMMIT"
  echo "ubuntu=$(os_release VERSION_ID)"
  echo "kernels=${releases[*]}"
  echo "build_date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$DEST/PREBUILT"
# Check relocation with no inherited library search path.
for binary in "$DEST/$cli" "$DEST/$qemu"; do
  deps=$(env -u LD_LIBRARY_PATH ldd "$binary") || die "cannot inspect packed binary: $binary"
  [[ $deps != *"not found"* ]] || die "packed libraries unresolved: $deps"
done
( cd "$STAGE"; env -u LD_LIBRARY_PATH "$DEST/$cli" --help >/dev/null ) || die "packed vphone-cli cannot run"
env -u LD_LIBRARY_PATH "$DEST/$qemu" --version >/dev/null || die "packed QEMU cannot run"
env -u LD_LIBRARY_PATH "$DEST/bin/rcodesign" --version >/dev/null || die "packed rcodesign cannot run"
# Reject escaping links before writing an archive that cannot stand alone.
python3 - "$DEST" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1]).resolve()
for p in root.rglob('*'):
    if p.is_symlink() and not p.resolve().is_relative_to(root):
        sys.exit(f"archive symlink escapes its root: {p}")
PY
archive=$OUT/vphone-wsl-tools-x86_64.tar.zst
# Refuse accidental guest payloads in SwiftPM resources or copied QEMU data too.
tar --zstd -cf "$archive" -C "$STAGE" vphone-wsl-tools
listing=$STAGE/archive-list.txt
tar --zstd -tf "$archive" | tee "$listing"
if grep -Ei '(^|/)(devices|vms|firmware|runs|guest-resources|\.cache|\.git)(/|$)|AppleParavirtGPUMetal|(^|/)(OpenAVB|OpenSEP|AVPBooter\.vresearch1|AVPSEPBooter\.vresearch1)\.bin$|\.(ipsw|dmg|im4p|im4m)$' "$listing"; then
  rm -f "$archive" "$archive.sha256"
  die "forbidden payload in archive"
fi
( cd "$OUT"; sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256" )
log "Packed $archive"
