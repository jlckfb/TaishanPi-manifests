#!/bin/bash

###############################################################################
# TaishanPi-4M Linux SDK One-Click Install Script (RK3588)
# For: Ubuntu 22.04 LTS (Jammy Jellyfish)
# Usage: curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | bash -s -- -b linux/tspi-4-261127 -m github
# Run as a normal user. Only build environment setup requires sudo.
###############################################################################

set -euo pipefail
export PATH="$HOME/.bin:/usr/sbin:/sbin:$PATH"
export REPO_URL="https://cnb.cool/jlckfb/git-repo"
export REPO_REV="main"

SDK_DIR="$PWD/TaishanPi-4-Linux"
MANIFEST_BRANCH="linux/tspi-4-261127"
MANIFEST_URL="${TSPI_MANIFEST_URL:-https://github.com/jlckfb/TaishanPi-manifests.git}"
# CNB project branches are separate from the manifest branch.
SOURCE_BRANCH="tspi-4-Linux-261127"
LOG_FILE=$(mktemp /tmp/taishanpi4m-install-XXXXXXXX.log)
WORK_DIR=$(mktemp -d)
CURRENT_STAGE="Startup"
BG_PID=""
WARNINGS=0

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

log() {
    printf '%b%s%b\n' "$1" "$2" "$NC"
    printf '%s\n' "$2" >> "$LOG_FILE"
}
log_info()  { log "$GREEN" "[OK] $*"; }
log_warn()  { WARNINGS=$((WARNINGS + 1)); log "$YELLOW" "[!!] $*"; }
log_step()  { log "$CYAN$BOLD" ">>> $*"; }
log_debug() { log "$DIM" "  -> $*"; }
fail()      { log "$RED" "[ERR] $*" >&2; exit 1; }

print_box() {
    local message=$1 color=$2 border
    printf -v border '%*s' "$((${#message} + 8))" ''
    border="+${border// /=}+"
    printf '\n%b%s\n|    %s    |\n%s%b\n\n' "$color" "$border" "$message" "$border" "$NC"
    printf '\n%s\n' "$message" >> "$LOG_FILE"
}

stage() {
    CURRENT_STAGE="Stage $1/8: $2"
    print_box "$CURRENT_STAGE" "$BLUE"
}

cleanup() {
    local status=$?
    if [[ -n "$BG_PID" ]]; then
        kill "$BG_PID" 2>/dev/null || true
        wait "$BG_PID" 2>/dev/null || true
    fi
    rm -rf -- "$WORK_DIR"
    if (( status != 0 )); then
        print_box "Install Failed" "$RED" >&2
        printf 'Failed stage: %s\n' "$CURRENT_STAGE" >&2
        tail -n 8 "$LOG_FILE" >&2
        printf 'Full log: %s\n' "$LOG_FILE" >&2
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# The bootstrap is piped to bash. Read answers from the terminal, never the pipe.
confirm() {
    local answer
    read -r -p "$1 [y/N]: " answer </dev/tty || fail "An interactive terminal is required."
    [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]
}

show_spinner() {
    local message=$1 start=$SECONDS elapsed i=0 status=0
    local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
    shift
    printf '>>> %s\n' "$message" >> "$LOG_FILE"
    "$@" </dev/null >> "$LOG_FILE" 2>&1 &
    BG_PID=$!
    while kill -0 "$BG_PID" 2>/dev/null; do
        elapsed=$((SECONDS - start))
        printf '\r\033[K  %s %s... [%02d:%02d]' "${frames[i]}" "$message" "$((elapsed / 60))" "$((elapsed % 60))"
        i=$(((i + 1) % ${#frames[@]}))
        sleep 0.1
    done
    wait "$BG_PID" || status=$?
    BG_PID=""
    printf '\r\033[K'
    if (( status == 0 )); then
        log_info "$message ($((SECONDS - start))s)"
    else
        log "$RED" "[ERR] $message (exit $status)"
        return "$status"
    fi
}

detect_region() {
    log_debug "Manifest source: ${TSPI_MANIFEST_SOURCE:-default} -> $MANIFEST_URL"
    log_debug "Manifest branch: $MANIFEST_BRANCH"
    local cn="https://mirrors.tuna.tsinghua.edu.cn/ubuntu" global="https://archive.ubuntu.com/ubuntu"
    case "${TSPI_REGION:-}" in
        cn|CN|china|China) MIRROR="$cn" ;;
        global|GLOBAL|international) MIRROR="$global" ;;
        *)
            log_step "Checking Ubuntu mirror latency"
            local url latency best=999999
            MIRROR=""
            for url in "$cn" "$global"; do
                if latency=$(curl -fsSL --max-time 4 -o /dev/null -w '%{time_total}' \
                    "$url/dists/jammy/InRelease" 2>> "$LOG_FILE"); then
                    latency=$(LC_ALL=C awk -v t="$latency" 'BEGIN { print int(t * 1000) }')
                    log_debug "$url ($latency ms)"
                    if (( latency < best )); then
                        best=$latency
                        MIRROR="$url"
                    fi
                fi
            done
            ;;
    esac
    log_debug "APT fallback mirror: ${MIRROR:-none}"
}

check_system() {
    (( EUID != 0 )) || fail "Run as a normal user. The installer requests sudo when needed."
    [[ -r /etc/os-release ]] || fail "Cannot identify the host system."
    # shellcheck source=/dev/null
    source /etc/os-release
    [[ "$ID" == ubuntu && "$VERSION_ID" == 22.04 ]] || fail "Ubuntu 22.04 LTS is required."
    [[ "$(uname -m)" == x86_64 ]] || fail "An x86_64 host is required."
    log_info "System: Ubuntu 22.04 LTS (x86_64)"
    local target="$PWD" available
    if [[ -d "$SDK_DIR" ]]; then target="$SDK_DIR"; fi
    available=$(df -BG --output=avail "$target" | awk 'NR == 2 {print int($1)}')
    log_info "Disk space: ${available} GiB available at $target"
    log_debug "Download ~7.4GB, checkout ~25GB. Allow extra space for build output."
    if [[ ! -d "$SDK_DIR/.repo" ]] && (( available < 25 )); then
        log_warn "Disk space may be insufficient for a fresh checkout."
    fi
}

# Try the host configuration first. Never replace /etc/apt/sources.list or kill APT.
install_dependencies() {
    local -a packages=(
        mount util-linux bash-completion vim sudo locales tzdata time rsync bc
        python3 python-is-python3 python3-pip python2 whiptail python3-requests python3-pyelftools
        build-essential crossbuild-essential-arm64 ccache git git-lfs openssh-client
        make gcc g++ ruby openjdk-11-jdk libssl-dev liblz4-tool expect patchelf
        chrpath gawk texinfo diffstat binfmt-support qemu-user-static kmod bison flex
        fakeroot cmake unzip device-tree-compiler libncurses-dev net-tools u-boot-tools
        dpkg-dev libgmp-dev libmpc-dev binutils libelf-dev curl pv devscripts equivs
        software-properties-common linux-headers-generic gcc-aarch64-linux-gnu
        g++-aarch64-linux-gnu debootstrap cpio iputils-ping pigz tar aria2 zfs-fuse
        libncurses5 zip libgtk2.0-dev libxxf86vm1 less gnupg ca-certificates
    )
    local -a apt=(sudo -n DEBIAN_FRONTEND=noninteractive apt-get
                  -o DPkg::Lock::Timeout=120 -o Acquire::Retries=3)
    if show_spinner "Updating package lists" "${apt[@]}" update &&
        show_spinner "Installing build dependencies" "${apt[@]}" install -y "${packages[@]}"; then
        return 0
    fi
    [[ -n "$MIRROR" ]] || fail "Check the configured APT sources and package manager log."
    log_step "Retrying with a temporary APT source ($MIRROR)"
    local suite
    for suite in jammy jammy-updates jammy-security; do
        printf 'deb %s %s main restricted universe multiverse\n' "$MIRROR" "$suite"
    done > "$WORK_DIR/ubuntu.list"
    apt+=(-o "Dir::Etc::sourcelist=$WORK_DIR/ubuntu.list" -o "Dir::Etc::sourceparts=-")
    show_spinner "Updating mirror package lists" "${apt[@]}" update
    show_spinner "Installing build dependencies" "${apt[@]}" install -y "${packages[@]}"
}

install_live_build() {
    show_spinner "Downloading TaishanPi-4M live-build" git clone --depth=1 -b "$SOURCE_BRANCH" \
        https://cnb.cool/TaishanPi-4-Rockchip-Linux/live-build "$WORK_DIR/live-build"
    sudo -v
    show_spinner "Installing live-build" sudo -n make -C "$WORK_DIR/live-build" LANGUAGES= install
}

configure_system() {
    local mod
    for mod in overlay veth bridge; do
        { sudo -n modprobe "$mod"; } >> "$LOG_FILE" 2>&1 || log_debug "Optional module unavailable: $mod"
    done
    command -v qemu-aarch64-static >/dev/null || fail "qemu-aarch64-static is missing."
    if { sudo -n update-binfmts --enable qemu-aarch64; } >> "$LOG_FILE" 2>&1 &&
        grep -qx enabled /proc/sys/fs/binfmt_misc/qemu-aarch64 2>/dev/null; then
        log_info "QEMU aarch64 binfmt enabled"
    else
        log_warn "Check QEMU binfmt support before building a root filesystem."
    fi
}

setup_repo_tool() {
    local tool
    for tool in git git-lfs python3 gpg curl; do
        command -v "$tool" >/dev/null || fail "Missing $tool. Install the prerequisites or enable dependency installation."
    done
    if ! command -v repo >/dev/null; then
        mkdir -p "$HOME/.bin"
        show_spinner "Downloading repo tool" curl -fsSL --retry 3 \
            "$REPO_URL/-/git/raw/$REPO_REV/repo" -o "$WORK_DIR/repo"
        head -n 1 "$WORK_DIR/repo" | grep -q python || fail "Invalid repo launcher."
        install -m 755 "$WORK_DIR/repo" "$HOME/.bin/repo"
    fi
    log_info "Repo tool: $(command -v repo)"
}

check_sdk_dir() {
    local manifest="$SDK_DIR/.repo/manifests.git" current track
    if [[ -d "$SDK_DIR/.repo" ]]; then
        current=$(git --git-dir="$manifest" config remote.origin.url || true)
        track=$(git --git-dir="$manifest" config branch.default.merge || true)
        if [[ "$current" != "$MANIFEST_URL" || "$track" != "refs/heads/$MANIFEST_BRANCH" ]]; then
            fail "Different manifest in $SDK_DIR (${track:-unknown branch}). Run from a new directory."
        fi
        log_info "Resuming checkout at $SDK_DIR"
    elif [[ -e "$SDK_DIR" || -L "$SDK_DIR" ]]; then
        [[ -d "$SDK_DIR" && -r "$SDK_DIR" && -z "$(ls -A "$SDK_DIR")" ]] ||
            fail "Directory already in use: $SDK_DIR"
    fi
}

clone_sdk() {
    check_sdk_dir
    mkdir -p "$SDK_DIR"
    cd "$SDK_DIR"
    # Keep fallback identities local to this installer process.
    export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-$(git config user.name || echo 'TaishanPi Builder')}"
    export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-$(git config user.email || echo builder@taishanpi.local)}"
    export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}"
    export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"

    show_spinner "Initializing repo manifest" repo init -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" \
        --manifest-depth=1 --depth=1 --no-clone-bundle --git-lfs
    repo list -a -p > "$WORK_DIR/projects" 2>> "$LOG_FILE"
    [[ -s "$WORK_DIR/projects" ]] || fail "No projects in the manifest."
    log_info "Syncing $(wc -l < "$WORK_DIR/projects") projects to $SDK_DIR"
    local jobs
    for jobs in 4 2 1; do
        if show_spinner "Syncing SDK repositories (j=$jobs)" repo sync -c --no-clone-bundle -j"$jobs"; then
            return 0
        fi
        if (( jobs > 1 )); then
            log_step "Retrying with fewer parallel downloads in 5 seconds"
            sleep 5
        fi
    done
    fail "repo sync failed after three attempts. Rerun the installer to resume."
}

fetch_lfs_objects() {
    local project attempt files count=0
    while IFS= read -r project; do
        [[ -f "$project/.gitattributes" ]] || continue
        grep -Eq 'filter[[:space:]]*=[[:space:]]*lfs' "$project/.gitattributes" || continue
        for attempt in 1 2 3; do
            if show_spinner "Git LFS: $project (attempt $attempt/3)" git -C "$project" lfs pull; then
                files=$(git -C "$project" lfs ls-files 2>> "$LOG_FILE")
                if ! grep -qE '^[0-9a-f]+ - ' <<< "$files"; then
                    break
                fi
                log_debug "LFS pointers remain in $project"
            fi
            (( attempt < 3 )) || fail "Incomplete LFS download in $project. Rerun the installer to resume."
            sleep 5
        done
        count=$((count + 1))
    done < "$WORK_DIR/projects"
    log_info "Git LFS checked in $count projects"
    [[ -x build.sh && -d kernel ]] || fail "SDK checkout incomplete. Check build.sh and kernel."
}

main() {
    local start=$SECONDS deps=false
    print_box "TaishanPi-4M SDK One-Click Installer (RK3588)" "$MAGENTA"
    log_debug "Log file: $LOG_FILE"
    log_debug "SDK directory: $SDK_DIR"

    stage 1 "Network Detection"
    detect_region
    stage 2 "System Check"
    check_system
    stage 3 "Configure System"
    if confirm "Install build dependencies on Ubuntu 22.04?"; then
        deps=true
        sudo -v
        log_info "sudo available"
    else
        log_debug "Skipping build environment setup"
    fi

    stage 4 "Install Tools"
    if "$deps"; then
        install_dependencies
        install_live_build
    else
        log_debug "Using existing tools"
    fi
    stage 5 "System Config"
    if "$deps"; then
        configure_system
    else
        log_debug "Skipping kernel module and QEMU setup"
    fi

    stage 6 "Setup Repo"
    if confirm "Sync TaishanPi-4M Linux SDK now?"; then
        setup_repo_tool
        stage 7 "Clone SDK"
        clone_sdk
        stage 8 "Fetch LFS Objects"
        fetch_lfs_objects
        log_info "SDK ready at $SDK_DIR"
        log_info "Run ./build.sh lunch in the SDK directory to select a board configuration."
    else
        log_info "SDK sync skipped by user"
    fi

    if (( WARNINGS > 0 )); then
        print_box "Finished with warnings" "$YELLOW"
    else
        print_box "Finished" "$GREEN"
    fi
    log_info "Total time: $((SECONDS - start))s"
    log_info "Full log: $LOG_FILE"
}

main "$@"
