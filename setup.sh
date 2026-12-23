#!/usr/bin/env bash

###############################################################################
# TaishanPi-4M Android14 SDK One-Click Install Script (RK3588)
# For: Ubuntu 22.04 LTS (Jammy Jellyfish)
# Usage: curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | bash -s -- -b android14/tspi-4-261126 -m github
# Run as a regular user. Only missing system packages require sudo.
###############################################################################

set -euo pipefail
export PATH="/usr/sbin:/sbin:$PATH"
unset CNB_TSPI4_PUSH_TOKEN CNB_TSPI4_PUSH_USRNAME
unset GIT_TRACE GIT_TRACE_PACKET GIT_TRACE_CURL GIT_TRACE2 GIT_TRACE2_EVENT GIT_CURL_VERBOSE

readonly MANIFEST_BRANCH=android14/tspi-4-261126
readonly SOURCE_BRANCH=tspi-4-Android14-261126
readonly REPO_URL=https://cnb.cool/jlckfb/git-repo
readonly REPO_REV=refs/tags/v2.62
readonly REPO_COMMIT=ade45de7707e25d8a11b3beedf754caa44aba34d
readonly REPO_LAUNCHER_SHA256=11bc6893e9e0c0940fc1cc95b75c645f9a29fca879d89ceaa898a4d761a2add7
SDK_DIR="$(pwd -P)/TaishanPi-4-Android14"
readonly SDK_DIR
readonly PROJECT_COUNT=1228

source_only=${TSPI_SOURCE_ONLY:-0}
no_install_deps=${TSPI_NO_INSTALL_DEPS:-0}
work_dir=
LOG_FILE=
CURRENT_STAGE=Startup
BG_PID=
REGION=
sdk_synced=0
RED='' GREEN='' YELLOW='' BLUE='' MAGENTA='' CYAN='' BOLD='' DIM='' NC=''
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    RED=$'\033[0;31m' GREEN=$'\033[0;32m' YELLOW=$'\033[1;33m'
    BLUE=$'\033[0;34m' MAGENTA=$'\033[0;35m' CYAN=$'\033[0;36m'
    BOLD=$'\033[1m' DIM=$'\033[2m' NC=$'\033[0m'
fi

usage() {
    cat <<'HELP'
Set up the TaishanPi 4M Android 14 SDK in ./TaishanPi-4-Android14.

Usage: bash setup.sh [--source-only] [--no-install-deps]

  --source-only       Install download tools and sync sources, skipping build packages.
  --no-install-deps   Skip APT and use the packages already installed.
  -h, --help          Show this help.

TSPI_SOURCE_ONLY=1 and TSPI_NO_INSTALL_DEPS=1 also work with the Wiki bootstrap.
TSPI_REGION=cn or TSPI_REGION=global selects the fallback Ubuntu mirrors.
In a terminal, confirm the download at Stage 5. Unattended runs sync automatically.
Re-run from the same parent directory to resume the download.
HELP
}

log() {
    printf '%s%s%s\n' "$1" "$2" "$NC"
    if [[ -n "$LOG_FILE" ]]; then
        printf '%s\n' "$2" >>"$LOG_FILE"
    fi
}

log_info()  { log "$GREEN" "[OK] $*"; }
log_warn()  { log "$YELLOW" "[!!] $*"; }
log_step()  { log "$CYAN$BOLD" ">>> $*"; }
log_debug() { log "$DIM" "  -> $*"; }

fail() {
    log "$RED" "[ERR] $*" >&2
    exit 1
}

print_box() {
    local message=$1 color=$2 border
    printf -v border '%*s' "$((${#message} + 8))" ''
    border="+${border// /=}+"
    printf '\n%s%s\n|    %s%s%s%s    |\n%s%s\n\n' \
        "$color" "$border" "$BOLD" "$message" "$NC" "$color" "$border" "$NC"
    printf '\n=== %s ===\n' "$message" >>"$LOG_FILE"
}

format_duration() {
    printf '%02d:%02d:%02d' "$(($1 / 3600))" "$(($1 / 60 % 60))" "$(($1 % 60))"
}

stage() {
    CURRENT_STAGE="Stage $1/6: $2"
    local start=$SECONDS
    shift 2
    print_box "$CURRENT_STAGE" "$BLUE"
    "$@"
    log_debug "Stage completed in $(format_duration "$((SECONDS - start))")"
}

fail_summary() {
    print_box "Install Failed" "$RED"
    printf '  Failed stage: %s\n' "$CURRENT_STAGE"
    grep -iE '(^E:|error:|fatal:|\[ERR\]|failed in |异常|错误)' "$LOG_FILE" | tail -n 6 || true
    printf '  Full log: %s\n' "$LOG_FILE"
}

cleanup() {
    local result=$?
    if [[ -n "$BG_PID" ]]; then
        kill "$BG_PID" 2>/dev/null || true
        wait "$BG_PID" 2>/dev/null || true
    fi
    if (( result != 0 )); then
        fail_summary >&2
    fi
    if [[ -n "$work_dir" ]]; then
        rm -rf -- "$work_dir"
    fi
    exit "$result"
}

run_logged() {
    "$@" 2>&1 | tee -a "$LOG_FILE"
}

show_spinner() {
    local message=$1 start=$SECONDS status=0 i=0
    local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    shift
    log_step "$message"
    "$@" </dev/null >>"$LOG_FILE" 2>&1 &
    BG_PID=$!
    if [[ -t 1 ]]; then
        while kill -0 "$BG_PID" 2>/dev/null; do
            printf '\r\033[K  %s %s... [%02d:%02d]' "${frames:i:1}" "$message" \
                "$(((SECONDS - start) / 60))" "$(((SECONDS - start) % 60))"
            i=$(((i + 1) % ${#frames}))
            sleep 0.1
        done
        printf '\r\033[K'
    fi
    wait "$BG_PID" || status=$?
    BG_PID=
    if (( status )); then
        log "$RED" "[ERR] $message (exit $status)" >&2
        return "$status"
    fi
    log_info "$message ($(format_duration "$((SECONDS - start))"))"
}

detect_region() {
    choose_manifest
    log_debug "Manifest source: ${TSPI_MANIFEST_SOURCE:-github} -> $MANIFEST_URL"
    log_debug "Manifest branch: $MANIFEST_BRANCH"
    case "${TSPI_REGION:-}" in
        cn|CN|china|China) REGION=cn ;;
        global|GLOBAL|international) REGION=global ;;
        '') ;;
        *) fail 'Set TSPI_REGION to cn or global.' ;;
    esac
    if (( no_install_deps )); then
        log_debug "Skipping APT mirror probes (--no-install-deps)"
        return
    fi
    if [[ -z "$REGION" ]] && command -v curl >/dev/null; then
        log_step "Detecting network environment"
        local region mirror elapsed best=10000
        for region in cn global; do
            if [[ "$region" == cn ]]; then
                mirror=https://mirrors.tuna.tsinghua.edu.cn/ubuntu
            else
                mirror=https://archive.ubuntu.com/ubuntu
            fi
            if elapsed=$(LC_ALL=C curl -fsSIL --max-time 4 -o /dev/null -w '%{time_total}' \
                "$mirror/dists/jammy/InRelease" 2>>"$LOG_FILE"); then
                elapsed=$(LC_ALL=C awk -v t="$elapsed" 'BEGIN {print int(t * 1000)}')
                log_debug "$mirror ($elapsed ms)"
                if (( elapsed < best )); then
                    REGION=$region
                    best=$elapsed
                fi
            fi
        done
    fi
    REGION=${REGION:-global}
    log_info "APT fallback region: $REGION"
}

check_system() {
    log_step "Checking system version and CPU architecture"
    (( EUID != 0 )) || fail 'Run the installer as a regular user.'
    [[ -r /etc/os-release ]] || fail 'Cannot find the host operating system release.'
    # shellcheck source=/dev/null
    . /etc/os-release
    [[ ${ID:-} == ubuntu && ${VERSION_ID:-} == 22.04 && $(uname -m) == x86_64 ]] ||
        fail 'Use an x86_64 Ubuntu 22.04 host.'
    log_info "System: Ubuntu 22.04 LTS (x86_64, $(nproc) logical CPUs)"
    check_sdk_directory
    check_storage
}

choose_manifest() {
    local expected_url
    case ${TSPI_MANIFEST_SOURCE:-github} in
        github) expected_url=https://github.com/jlckfb/TaishanPi-manifests.git ;;
        gitee) expected_url=https://gitee.com/taishanpi/TaishanPi-manifests.git ;;
        *) fail 'Select github or gitee as the Manifest source.' ;;
    esac
    MANIFEST_URL=${TSPI_MANIFEST_URL:-$expected_url}
    [[ ${MANIFEST_URL%.git} == "${expected_url%.git}" ]] ||
        fail 'The Manifest URL does not match the selected mirror.'
}

check_sdk_directory() {
    local manifest current='' branch='' contents marker parent
    # The repo launcher searches ancestors for an existing client on first init.
    parent=$(dirname -- "$SDK_DIR")
    while [[ "$parent" != / ]]; do
        [[ ! -f "$parent/.repo/repo/main.py" ]] ||
            fail "Run the installer outside the existing repo checkout at $parent."
        parent=$(dirname -- "$parent")
    done
    [[ ! -L "$SDK_DIR" ]] || fail "The SDK destination is a symlink: $SDK_DIR"
    [[ ! -e "$SDK_DIR" ]] && return 0
    [[ -d "$SDK_DIR" && -r "$SDK_DIR" && -w "$SDK_DIR" ]] ||
        fail "The SDK destination is not a writable directory: $SDK_DIR"
    if [[ -L "$SDK_DIR/.repo" ]]; then
        fail "The SDK destination has a symlinked .repo: $SDK_DIR"
    fi
    if [[ -d "$SDK_DIR/.repo" ]]; then
        manifest="$SDK_DIR/.repo/manifests.git"
        [[ ! -L "$manifest" ]] || fail "The SDK destination has a symlinked Manifest repository."
        if [[ -d "$manifest" ]]; then
            command -v git >/dev/null || fail 'Install Git before resuming an existing checkout.'
            current=$(git --git-dir="$manifest" config --get remote.origin.url || true)
            branch=$(git --git-dir="$manifest" config --get branch.default.merge || true)
        fi
        if [[ ${current%.git} == "${MANIFEST_URL%.git}" && "$branch" == "refs/heads/$MANIFEST_BRANCH" ]]; then
            return 0
        fi
        marker="$SDK_DIR/.repo/tspi-install-origin"
        [[ ( -z "$current" || ${current%.git} == "${MANIFEST_URL%.git}" ) &&
            ( -z "$branch" || "$branch" == "refs/heads/$MANIFEST_BRANCH" ) &&
            -f "$marker" && ! -L "$marker" &&
            $(<"$marker") == "$MANIFEST_URL $MANIFEST_BRANCH" ]] ||
            fail "The SDK destination uses a different Manifest or branch: $SDK_DIR"
        return 0
    fi
    contents=$(find "$SDK_DIR" -mindepth 1 -maxdepth 1 -print -quit) ||
        fail "Unable to read the SDK destination: $SDK_DIR"
    [[ -z "$contents" ]] || fail "The SDK destination is already in use: $SDK_DIR"
}

check_storage() {
    local target available usage
    log_step "Checking disk space"
    target=$(dirname -- "$SDK_DIR")
    if [[ -d "$SDK_DIR" ]]; then
        target="$SDK_DIR"
    fi
    read -r available usage < <(df -B1 --output=avail,pcent -- "$target" | awk 'NR == 2 {print $1, $2}') ||
        fail "Unable to measure available space at $target."
    [[ "$available" =~ ^[0-9]+$ ]] || fail "Unable to measure available space at $target."
    log_info "Disk usage: $usage ($((available / 1024**3)) GiB available at $target)"
    if [[ ! -d "$SDK_DIR/.repo" ]] && (( available < 150 * 1024**3 )); then
        fail "A fresh checkout requires 150 GiB available at $target."
    fi
    if (( source_only == 0 && available < 400 * 1024**3 )); then
        log_warn "Allow 400 GiB for checkout and a clean build."
    fi
}

install_packages() {
    local mirror suite
    local -a apt=(sudo -n env DEBIAN_FRONTEND=noninteractive apt-get
                  -o DPkg::Lock::Timeout=120 -o Acquire::Retries=3)
    local -a mirrors=(https://archive.ubuntu.com/ubuntu https://mirrors.kernel.org/ubuntu)
    if [[ "$REGION" == cn ]]; then
        mirrors=(https://mirrors.tuna.tsinghua.edu.cn/ubuntu https://mirrors.ustc.edu.cn/ubuntu)
    fi

    log_step "Checking sudo permissions for missing packages"
    sudo -v || fail 'APT requires sudo. Use --no-install-deps on a preconfigured host.'
    if show_spinner "Updating package lists" "${apt[@]}" update &&
        show_spinner "Installing system packages" "${apt[@]}" install -y "$@"; then
        return 0
    fi

    # Retry with a temporary list. Keep the host's sources and cached lists intact.
    apt+=(-o "Dir::Etc::sourcelist=$work_dir/ubuntu.list" -o Dir::Etc::sourceparts=-
          -o APT::Get::List-Cleanup=0 -o APT::Update::Error-Mode=any)
    for mirror in "${mirrors[@]}"; do
        log_warn "Retrying with a temporary APT mirror: $mirror"
        for suite in jammy jammy-updates jammy-security; do
            printf 'deb %s %s main restricted universe multiverse\n' "$mirror" "$suite"
        done >"$work_dir/ubuntu.list"
        if show_spinner "Updating mirror package lists" "${apt[@]}" update &&
            show_spinner "Installing system packages" "${apt[@]}" install -y "$@"; then
            return 0
        fi
    done
    fail 'Package installation failed. Check the APT log and Ubuntu Jammy sources.'
}

install_dependencies() {
    log_step "Checking dependencies"
    local -a packages=(git git-lfs python3 gnupg curl ca-certificates util-linux)
    local -a missing=()
    local package status
    if (( source_only == 0 )); then
        packages+=(
            build-essential flex bison gperf zip zlib1g-dev gcc-multilib g++-multilib
            libc6-dev-i386 lib32ncurses-dev lib32z1-dev libx11-dev libgl1-mesa-dev
            ccache libxml2-utils xsltproc unzip python3-pyelftools device-tree-compiler
            libfdt-dev libssl-dev liblz4-tool python3-dev libncurses5 libtinfo5 python2
            openjdk-8-jdk rsync bc cpio file pkg-config
        )
    fi
    if (( no_install_deps )); then
        log_debug "Skipping APT, using installed tools"
    else
        for package in "${packages[@]}"; do
            status=$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null || true)
            if [[ "$status" != 'install ok installed' ]]; then
                missing+=("$package")
            fi
        done
        if (( ${#missing[@]} )); then
            log_info "Installing missing dependencies: ${missing[*]}"
            install_packages "${missing[@]}"
        fi
    fi

    local tool
    for tool in git git-lfs python3 gpg curl sha256sum flock; do
        command -v "$tool" >/dev/null || fail "Missing download prerequisite: $tool"
    done
    if (( source_only == 0 )); then
        for tool in make gcc g++ dtc python2; do
            command -v "$tool" >/dev/null ||
                fail "Missing build prerequisite: $tool. Use --source-only to download the SDK alone."
        done
        [[ -x /usr/lib/jvm/java-8-openjdk-amd64/bin/java ]] ||
            fail 'The SDK build expects JDK 8 at /usr/lib/jvm/java-8-openjdk-amd64.'
        log_info "Build tools checked"
    fi
    log_info "Download tools checked"
}

setup_repo_tool() {
    launcher="$work_dir/repo"
    show_spinner "Downloading repo tool ($REPO_REV)" \
        curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 \
        "$REPO_URL/-/git/raw/$REPO_COMMIT/repo" -o "$launcher" ||
        fail 'Unable to download the pinned repo launcher.'
    printf '%s  %s\n' "$REPO_LAUNCHER_SHA256" "$launcher" | sha256sum --status -c - ||
        fail 'The repo launcher failed its SHA-256 check.'
    log_info "Verified repo launcher SHA-256"
    if ! command -v repo >/dev/null && [[ ! -e "$HOME/.bin/repo" && ! -L "$HOME/.bin/repo" ]]; then
        mkdir -p -- "$HOME/.bin"
        install -m 755 "$launcher" "$HOME/.bin/repo"
        log_info "Installed repo to $HOME/.bin/repo"
        log_debug "For manual repo commands, run: export PATH=\"\$HOME/.bin:\$PATH\""
    fi
    export GIT_TERMINAL_PROMPT=0
    export REPO_CONFIG_DIR="$work_dir"
    export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-$(git config --get user.name || printf 'TaishanPi Builder')}"
    export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-$(git config --get user.email || printf 'builder@taishanpi.local')}"
    export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}"
    export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"
}

init_checkout() {
    mkdir -p -- "$SDK_DIR/.repo"
    cd -- "$SDK_DIR"
    if [[ ! -e .repo/tspi-install-origin && ! -L .repo/tspi-install-origin ]]; then
        printf '%s %s\n' "$MANIFEST_URL" "$MANIFEST_BRANCH" >.repo/tspi-install-origin
    fi
    show_spinner "Initializing repo manifest" \
        python3 "$launcher" init -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" \
        --repo-url="$REPO_URL" --repo-rev="$REPO_REV" --manifest-name=default.xml \
        --manifest-depth=1 --depth=1 --git-lfs --no-clone-bundle ||
        fail 'repo init failed. Re-run from the same directory to resume.'
    [[ $(git -C .repo/repo rev-parse HEAD) == "$REPO_COMMIT" ]] ||
        fail 'The repo tool checkout does not match the pinned commit.'
    python3 "$launcher" manifest -o "$work_dir/manifest.xml" >>"$LOG_FILE" 2>&1 ||
        fail 'Unable to export the initialized Manifest.'
}

sync_checkout() {
    local jobs attempt=0
    log_info "Syncing $PROJECT_COUNT projects to $SDK_DIR"
    for jobs in 4 2 1; do
        attempt=$((attempt + 1))
        # Keep the validated manifest fixed across retries.
        if GIT_LFS_SKIP_SMUDGE=1 show_spinner "Syncing SDK repositories (attempt $attempt/3, j=$jobs)" \
            python3 "$launcher" sync -c --no-manifest-update --no-tags --no-clone-bundle -j"$jobs"; then
            return 0
        fi
        if (( jobs > 1 )); then
            log_warn "Sync failed, retrying with fewer parallel downloads in 5 seconds"
            sleep 5
        fi
    done
    fail 'repo sync did not finish after three attempts. Re-run from the same directory to resume.'
}

confirm_clone() {
    local reply='' prompt='Clone TaishanPi-4M Android14 SDK now? [y/N]: '
    # The Wiki bootstrap supplies the script on stdin. Read answers from the terminal.
    if [[ -t 0 ]]; then
        read -r -n 1 -p "$prompt" reply || reply=''
    elif [[ -t 1 || -t 2 ]]; then
        read -r -n 1 -p "$prompt" reply </dev/tty || reply=''
    else
        log_debug "No terminal attached, continuing with SDK download"
        return 0
    fi
    printf '\n'
    [[ "$reply" == [Yy] ]]
}

clone_sdk() {
    log_debug "SDK directory: $SDK_DIR"
    if ! confirm_clone; then
        log_warn "SDK clone skipped by user"
        return 0
    fi
    # Guard both new and resumed downloads against concurrent installers.
    exec {lock_fd}>>"$SDK_DIR.setup.lock"
    flock -n "$lock_fd" || fail "Another installer is using $SDK_DIR."
    check_sdk_directory
    if [[ -d "$SDK_DIR/.repo" ]]; then
        log_info "Resuming checkout at $SDK_DIR"
    fi
    init_checkout
    run_logged check_manifest_and_checkout manifest || fail 'Manifest validation failed.'
    log_info "Verified $PROJECT_COUNT project revisions in $MANIFEST_BRANCH"
    sync_checkout
    sdk_synced=1
}

check_manifest_and_checkout() {
    local phase="$1"
    python3 -u - "$phase" "$work_dir/manifest.xml" "$SOURCE_BRANCH" "$PROJECT_COUNT" <<'PY'
import hashlib
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET


CNB_ROOT = "https://cnb.cool/TaishanPi-4-Rockchip-Android"
EXPECTED_LFS = {
    "prebuilts/module_sdk/art": {
        "1/host-exports/x86_64/bin/dex2oat64",
        "1/host-exports/x86_64/bin/dex2oatd64",
    },
    "packages/modules/Virtualization": {"libs/apkverify/tests/data/input.272629760"},
}
REQUIRED_FILES = (
    "build/envsetup.sh",
    "device/rockchip/rk3588/TSPI_4M/tspi_4m.mk",
    "kernel-6.1/arch/arm64/boot/dts/rockchip/tspi-4m.dts",
    "external/camera_engine_rkaiq/iqfiles/isp3x/ov5695_TSPI-4M_CHT842-MD.json",
)


def git_output(project, *args):
    result = subprocess.run(
        ("git", "-C", project, *args), stdout=subprocess.PIPE, check=False
    )
    if result.returncode:
        raise RuntimeError(f"Git check failed in {project} ({args[0]}).")
    return result.stdout


def safe_relative_path(value):
    parts = PurePosixPath(value).parts
    return bool(parts) and value == "/".join(parts) and all(
        part not in ("/", ".", "..", ".git", ".repo") for part in parts
    )


def projects_from_manifest(filename, source_branch, expected_count):
    root = ET.parse(filename).getroot()
    default = root.find("default")
    if root.tag != "manifest" or default is None:
        raise RuntimeError("Expected an expanded repo Manifest with defaults.")
    remotes = {node.get("name"): node.get("fetch", "").rstrip("/") for node in root.findall("remote")}
    projects = {}
    names = set()
    for node in root.findall("project"):
        name = node.attrib["name"]
        path = node.get("path", name)
        revision = node.get("revision", "")
        remote = node.get("remote", default.get("remote", ""))
        upstream = node.get("upstream", default.get("upstream", ""))
        if not safe_relative_path(path) or path in projects or name.casefold() in names:
            raise RuntimeError(f"Duplicate or invalid SDK path or repository name: {path}")
        if not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or remotes.get(remote) != CNB_ROOT:
            raise RuntimeError(f"Unexpected CNB repository for {path}.")
        if not re.fullmatch(r"[0-9a-f]{40}", revision) or upstream != f"refs/heads/{source_branch}":
            raise RuntimeError(f"Missing or invalid release pin for {path}.")
        if node.get("clone-depth") != "1":
            raise RuntimeError(f"Missing shallow clone configuration for {path}.")
        projects[path] = (revision, remote)
        names.add(name.casefold())
    if len(projects) != expected_count or not EXPECTED_LFS.keys() <= projects.keys():
        raise RuntimeError(f"Manifest has {len(projects)} projects, expected {expected_count}.")
    return projects


def lfs_pointer(project, filename):
    if not safe_relative_path(filename):
        raise RuntimeError(f"Invalid LFS path in {project}.")
    pointer = git_output(project, "cat-file", "blob", f"HEAD:{filename}")
    match = re.fullmatch(
        rb"version https://git-lfs.github.com/spec/v1\noid sha256:([a-f0-9]{64})\nsize ([0-9]+)\n",
        pointer,
    )
    if not match:
        raise RuntimeError(f"Invalid Git LFS pointer at {project}/{filename}.")
    return match[1].decode("ascii"), int(match[2])


def payload_matches(path, digest, size):
    if path.is_symlink() or not path.is_file() or path.stat().st_size != size:
        return False
    actual = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            actual.update(block)
    return actual.hexdigest() == digest


def fetch_lfs(project, remote, files):
    pointers = {filename: lfs_pointer(project, filename) for filename in files}
    paths = {Path(project, filename): pointer for filename, pointer in pointers.items()}
    env = os.environ.copy()
    env.pop("GIT_LFS_SKIP_SMUDGE", None)
    install = subprocess.run(
        ("git", "-C", project, "lfs", "install", "--local", "--skip-repo"), check=False, env=env
    )
    if install.returncode:
        raise RuntimeError(f"Git LFS configuration failed in {project}.")
    for attempt in range(1, 4):
        print(f"Fetching Git LFS objects in {project} (attempt {attempt}/3).", flush=True)
        pull = subprocess.run(
            ("git", "-C", project, "-c", "lfs.concurrenttransfers=2",
             "-c", "lfs.activitytimeout=600", "-c", "lfs.dialtimeout=30", "lfs", "pull", remote),
            check=False,
            env=env,
        )
        if pull.returncode == 0:
            unverified = [
                str(path) for path, (digest, size) in paths.items()
                if not payload_matches(path, digest, size)
            ]
            if not unverified:
                print(f"[OK] {project}: verified {len(files)} LFS file(s) by size and SHA-256.")
                return
            print(f"Unverified Git LFS payloads: {', '.join(unverified)}", file=sys.stderr)
        if attempt < 3:
            time.sleep(5)
    raise RuntimeError(f"Git LFS payload verification failed in {project}. Re-run to resume.")


def verify_checkout(projects):
    print(f"Verifying {len(projects)} locked checkouts and release LFS files.")
    for number, (project, (revision, remote)) in enumerate(projects.items(), 1):
        checkout = Path(project)
        if checkout.resolve() != Path.cwd() / project or not (checkout / ".git").exists():
            raise RuntimeError(f"Missing or invalid checkout at {project}.")
        if git_output(project, "rev-parse", "--verify", "HEAD").decode().strip() != revision:
            raise RuntimeError(f"Checkout does not match the pinned commit in {project}.")
        files = set(os.fsdecode(git_output(project, "lfs", "ls-files", "--name-only")).splitlines())
        if files != EXPECTED_LFS.get(project, set()):
            raise RuntimeError(f"Git LFS file list differs from the release in {project}.")
        if files:
            fetch_lfs(project, remote, sorted(files))
        if number % 100 == 0 or number == len(projects):
            print(f"Verified {number}/{len(projects)} projects.")
    for filename in REQUIRED_FILES:
        if not Path(filename).is_file() or Path(filename).stat().st_size == 0:
            raise RuntimeError(f"SDK file is missing or empty: {filename}")
    for filename in ("build.sh", "restore_patches.sh"):
        if not Path(filename).is_file() or not os.access(filename, os.X_OK):
            raise RuntimeError(f"SDK entry point is missing or non-executable: {filename}")


phase, filename, source_branch, count = sys.argv[1:]
try:
    projects = projects_from_manifest(filename, source_branch, int(count))
    if phase == "checkout":
        verify_checkout(projects)
except (KeyError, OSError, RuntimeError, ValueError, ET.ParseError) as error:
    sys.exit(str(error))
PY
}

fetch_lfs_objects() {
    if (( ! sdk_synced )); then
        log_debug "Skipping LFS fetch because SDK sync was skipped"
        return 0
    fi
    log_step "Checking project revisions and fetching Git LFS objects"
    log_debug "$(git lfs version)"
    run_logged check_manifest_and_checkout checkout || fail 'The SDK checkout is incomplete.'
    log_info "All Git LFS objects verified"
    # Some image packaging tools use a bare "python". Keep the shim inside
    # this checkout, while U-Boot invokes Python 2 explicitly.
    local host_bin="$SDK_DIR/.repo/tspi-host-bin"
    [[ ! -L "$host_bin" ]] || fail "The build host tool directory is a symlink: $host_bin"
    mkdir -p -- "$host_bin"
    ln -sfnT -- "$(command -v python3)" "$host_bin/python"
}

finish() {
    if (( sdk_synced )); then
        print_box "Installation Complete! All stages passed." "$GREEN"
        log_info "SDK ready at $SDK_DIR"
        if (( source_only )); then
            log_debug "Build packages were skipped. Install them before building."
        fi
        printf "\n  cd %q\n  export PATH=%q:\$PATH\n" "$SDK_DIR" "$SDK_DIR/.repo/tspi-host-bin"
        printf '  source build/envsetup.sh\n  lunch tspi_4m-userdebug\n  ./build.sh -UKAu -J16\n\n'
    else
        print_box "Setup complete. SDK download skipped." "$YELLOW"
    fi
    log_info "Total time: $(format_duration "$((SECONDS - $1))")"
    log_info "Full log: $LOG_FILE"
}

main() {
    local start=$SECONDS
    while (( $# )); do
        case "$1" in
            --source-only) source_only=1 ;;
            --no-install-deps) no_install_deps=1 ;;
            -h|--help) usage; return 0 ;;
            *) fail "Unknown option: $1" ;;
        esac
        shift
    done
    [[ "$source_only" =~ ^[01]$ && "$no_install_deps" =~ ^[01]$ ]] ||
        fail 'TSPI_SOURCE_ONLY and TSPI_NO_INSTALL_DEPS accept 0 or 1.'
    # Keep temporary paths valid after init_checkout changes directories.
    TMPDIR=$(realpath -e -- "${TMPDIR:-/tmp}")
    export TMPDIR
    LOG_FILE=$(mktemp "$TMPDIR/taishanpi4-android14-install-XXXXXXXX.log")
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    work_dir=$(mktemp -d "$TMPDIR/tspi4-XXXXXXXX")
    print_box "TaishanPi-4M Android14 SDK Installer" "$MAGENTA"
    log_debug "Log file: $LOG_FILE"
    if (( source_only )); then
        log_debug "Source-only mode: skipping build dependencies"
    fi

    stage 1 "Network Detection" detect_region
    stage 2 "System Check" check_system
    stage 3 "Install Dependencies" install_dependencies
    stage 4 "Setup Repo" setup_repo_tool
    stage 5 "Clone SDK" clone_sdk
    stage 6 "Fetch LFS Objects" fetch_lfs_objects
    finish "$start"
}

main "$@"
