#!/usr/bin/env bash
# The wiki installer passes TSPI_MANIFEST_URL to this script using bash -c.
set -euo pipefail
branch=linux/tspi-4m-261127
url=${TSPI_MANIFEST_URL:-https://github.com/jlckfb/TaishanPi-manifests.git}
sdk="$PWD/TaishanPi-4M-Linux"
export REPO_URL=https://cnb.cool/jlckfb/git-repo REPO_REV=main
export PATH="$HOME/.bin:$PATH"

if [[ -e "$sdk" && ! -d "$sdk/.repo" && -n "$(ls -A "$sdk")" ]]; then
    echo "Directory already in use: $sdk" >&2
    exit 1
fi
if [[ -d "$sdk/.repo" ]]; then
    current=$(git --git-dir="$sdk/.repo/manifests.git" config remote.origin.url || true)
    track=$(git --git-dir="$sdk/.repo/manifests.git" config branch.default.merge || true)
    if [[ "$current" != "$url" || "$track" != "refs/heads/$branch" ]]; then
        echo "Existing checkout has a different manifest. Run from a new directory." >&2
        exit 1
    fi
fi

echo "TaishanPi 4M RK3588 Linux SDK | $branch | $sdk"
if ! read -r -p 'Install build dependencies on Ubuntu 22.04? [y/N] ' deps </dev/tty; then
    exit 1
fi
if [[ "$deps" =~ ^[Yy]([Ee][Ss])?$ ]]; then
    sudo apt-get update
    sudo apt-get install -y mount util-linux bash-completion vim sudo locales tzdata time rsync bc \
        python3 python3-pip python2 whiptail python3-requests build-essential crossbuild-essential-arm64 \
        ccache git git-lfs openssh-client make gcc g++ ruby openjdk-11-jdk libssl-dev liblz4-tool \
        expect patchelf chrpath gawk texinfo diffstat binfmt-support qemu-user-static bison flex \
        fakeroot cmake unzip device-tree-compiler libncurses-dev net-tools u-boot-tools dpkg-dev \
        libgmp-dev libmpc-dev binutils libelf-dev curl pv devscripts equivs software-properties-common \
        linux-headers-generic gcc-aarch64-linux-gnu g++-aarch64-linux-gnu debootstrap cpio iputils-ping \
        pigz tar aria2 zfs-fuse libncurses5 zip libgtk2.0-dev libxxf86vm1 less gnupg ca-certificates
    sudo update-binfmts --enable qemu-aarch64 || echo 'Check QEMU binfmt support before building rootfs.' >&2
fi
read -r -p 'Sync TaishanPi 4M Linux SDK now? [y/N] ' sync_now </dev/tty
[[ "$sync_now" =~ ^[Yy]([Ee][Ss])?$ ]] || exit 0
git lfs version
python3 --version
if ! command -v repo >/dev/null; then
    mkdir -p "$HOME/.bin"
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    curl -fsSL --retry 3 "$REPO_URL/-/git/raw/main/repo" -o "$tmp"
    head -1 "$tmp" | grep -q python
    install -m 755 "$tmp" "$HOME/.bin/repo"
fi
mkdir -p "$sdk"
cd "$sdk"
export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-$(git config user.name || echo 'TaishanPi Builder')}"
export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-$(git config user.email || echo builder@taishanpi.local)}"
export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}"
export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"
repo init -u "$url" -b "$branch" --manifest-depth=1 --depth=1 --no-clone-bundle --git-lfs </dev/null
repo sync -c --no-clone-bundle -j4
git -C tools lfs pull
git -C debian lfs pull
git -C external/camera_engine_rkaiq lfs pull
git -C prebuilts/gcc/linux-x86/aarch64/arm-gnu-toolchain-13.2.Rel1-x86_64-aarch64-none-elf lfs pull
test -x build.sh && test -d kernel || { echo 'SDK checkout incomplete' >&2; exit 1; }
if [[ "$deps" =~ ^[Yy]([Ee][Ss])?$ ]]; then
    sudo make -C live-build LANGUAGES= install
fi
echo "SDK ready at $sdk"
