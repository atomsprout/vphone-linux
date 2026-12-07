# shellcheck shell=bash disable=SC2034
# The system packages setup.sh installs, one list per package family. Kept apart from setup.sh
# so CI can check every name still resolves (.github/workflows/validate.yml installs nothing:
# `dnf install --assumeno`, `apt-get install --simulate`, `pacman -Sp` in each distro's
# container). One unknown name makes dnf/apt install nothing at all, so a renamed or dropped
# package must fail there before it fails on a user's PC.

# Fedora (and RHEL-likes): the tested reference. The last line is what swiftly lists for the
# Swift toolchain on Fedora.
FEDORA_PKGS=(git gcc gcc-c++ clang lld binutils make cmake ninja-build meson
  python3 python3-pillow rsync glib2-devel pixman-devel lzfse-devel libslirp-devel
  libssh-devel libzstd-devel nettle-devel gnutls-devel gtk3-devel
  sdl2-compat-devel bzip2-devel libX11-devel libXScrnSaver-devel wayland-devel libxkbcommon-devel
  vulkan-loader vulkan-loader-devel vulkan-tools
  socat gdb perf unzip curl zstd
  usbip fuse-sshfs fuse3 7zip kernel-devel
  libusb1-devel libplist-devel libimobiledevice-glue-devel openssl-devel libcurl-devel
  libimobiledevice-devel libusbmuxd-devel libtatsu-devel libarchive-devel
  zip libedit-devel sqlite-devel libuuid-devel python3-devel libstdc++-static)

# Debian 13+, Ubuntu 25.04+, Mint... setup.sh adds usbip where the distro packages it (Debian), or
# linux-tools-generic where it ships it instead (Ubuntu), and linux-headers-generic (or WSL's
# kernel-build tools). Older releases (Ubuntu 24.04) have no libimobiledevice-glue or libtatsu
# and a libimobiledevice older than the 1.4 vphone-cli's restore code links: setup.sh stops there. binutils-gold, zip,
# gnupg2, libpython3-dev, libxml2-dev, libncurses-dev and libz3-dev are what swiftly lists for
# the Swift toolchain; bc, flex, bison and libelf-dev build linux-apfs-rw on WSL's kernel tree.
DEBIAN_PKGS=(git gcc g++ clang lld binutils make cmake ninja-build meson
  python3 python3-pil python3-setuptools pkg-config rsync unzip curl zstd
  libglib2.0-dev libpixman-1-dev liblzfse-dev libslirp-dev libssh-dev
  libzstd-dev nettle-dev libgnutls28-dev libgtk-3-dev libsdl2-dev
  libbz2-dev libx11-dev libxss-dev libxkbcommon-dev libwayland-dev wayland-protocols
  libvulkan-dev mesa-vulkan-drivers vulkan-tools
  socat gdb hwdata
  sshfs fuse3 7zip bc flex bison libelf-dev
  binutils-gold zip gnupg2 libpython3-dev libxml2-dev libncurses-dev libz3-dev libedit-dev libsqlite3-dev
  libusb-1.0-0-dev libplist-dev libimobiledevice-glue-dev libssl-dev libcurl4-openssl-dev
  libimobiledevice-dev libusbmuxd-dev libtatsu-dev libarchive-dev)

# Arch Linux and derivatives (Omarchy, EndeavourOS, CachyOS, Manjaro...):
#  - lzfse is AUR-only: setup.sh builds it (without LTO, arch_install_lzfse).
#  - libxml2-legacy gives the Swift toolchain its libxml2.so.2; base-devel is for makepkg.
#  - flex, bison, dtc, libdecor, libdrm and the X11 extension libraries are reims-vgpu's
#    (reims-vgpu/scripts/install-ctl.sh); its SDL3 window needs the X11/Wayland ones.
#  - The running kernel's headers are added by setup.sh (arch_kernel_headers).
ARCH_PKGS=(git base-devel gcc clang lld binutils make cmake
  ninja meson pkgconf python python-pillow python-setuptools rsync
  glib2 glib2-devel pixman libslirp libssh zstd nettle gnutls gtk3 sdl2-compat bzip2 zlib
  libx11 libxss libxkbcommon wayland vulkan-icd-loader vulkan-headers vulkan-tools
  libxext libxrandr libxcursor libxi libxfixes libxtst libdecor libdrm flex bison dtc
  socat gdb perf usbip sshfs fuse3 7zip zip unzip curl gnupg
  libusb libplist libimobiledevice-glue libimobiledevice libusbmuxd libtatsu
  libarchive openssl libxml2-legacy libedit sqlite)

# Ubuntu 26.04 runtime SONAME providers; apt pulls in their supporting libraries.
DEBIAN_RUNTIME_PKGS=(
  # Shell/Python pipeline, downloads, APFS mounts, USB/IP and SSH/SSHFS.
  bash coreutils findutils grep sed gawk util-linux procps sudo kmod udev
  python3 python3-pil curl ca-certificates rsync unzip zip zstd tar 7zip
  openssh-client sshfs fuse3 socat lsof hwdata usbutils systemd
  # QEMU backends and reims-vgpu's Vulkan/window loader.
  libglib2.0-0t64 libpixman-1-0 liblzfse1 libslirp0 libssh-4 libzstd1
  libnettle8t64 libgnutls30t64 libgtk-3-0t64 libsdl2-2.0-0 libbz2-1.0
  libx11-6 libxss1 libxkbcommon0 libwayland-client0 libwayland-cursor0
  libwayland-egl1 libxext6 libxrandr2 libxcursor1 libxi6 libxfixes3 libxtst6
  libdecor-0-0 libdrm2 libvulkan1 mesa-vulkan-drivers
  # vphone-cli, usbmuxd, rcodesign and bundled Swift/Foundation libraries.
  libc6 libgcc-s1 libstdc++6 zlib1g liblzma5 libssl3t64 libcurl4t64
  libusb-1.0-0 libplist-2.0-4 libimobiledevice-glue-1.0-0
  libimobiledevice-1.0-6 libusbmuxd-2.0-7 libtatsu0 libarchive13t64
  libxml2-16 libicu78 libedit2 libsqlite3-0 libuuid1 libncurses6 libtinfo6)

# Installed only when a prebuilt module does not cover the user's kernel.
DEBIAN_KERNEL_BUILD_PKGS=(gcc-13 cpio dwarves make bc flex bison libelf-dev libssl-dev git binutils)
