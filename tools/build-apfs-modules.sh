#!/usr/bin/env bash
# Build a separate patched APFS module for each Microsoft kernel release.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
source "$ROOT/setup/lib/apfs.sh"
[ $# -gt 0 ] || { echo "usage: $0 RELEASE..." >&2; exit 1; }
mkdir -p "$ROOT/.build/modules"
for release in "$@"; do
  [[ $release =~ ^[0-9][a-zA-Z0-9._+-]*$ ]] || { echo "invalid release: $release" >&2; exit 1; }
  tree=$(WSL_KERNEL_RELEASE="$release" "$ROOT/tools/wsl-kernel-tree.sh")
  dir="$ROOT/.build/linux-apfs-rw-$release"
  if [ ! -e "$dir" ]; then
    git clone https://github.com/atomsprout/linux-apfs-rw.git "$dir"
    git -C "$dir" checkout --detach "$APFS_RW_COMMIT"
    git -C "$dir" apply "$ROOT/patches/linux-apfs-rw-ios27.patch"
  fi
  [ "$(git -C "$dir" rev-parse HEAD)" = "$APFS_RW_COMMIT" ] || { echo "wrong APFS revision: $dir" >&2; exit 1; }
  git -C "$dir" apply --reverse --check "$ROOT/patches/linux-apfs-rw-ios27.patch"
  make -C "$dir" CC="${WSL_KERNEL_CC:-gcc-13}" KERNEL_DIR="$tree"
  [ "$(modinfo -F vermagic "$dir/apfs.ko" | cut -d' ' -f1)" = "$release" ] || {
    echo "wrong vermagic: $dir/apfs.ko" >&2; exit 1;
  }
  install -m 644 "$dir/apfs.ko" "$ROOT/.build/modules/apfs-$release.ko"
  strip --strip-debug "$ROOT/.build/modules/apfs-$release.ko"
  echo "$ROOT/.build/modules/apfs-$release.ko"
done
