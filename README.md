<p align="center">
  <img src=".github/banner.png" alt="LCSC OPENKITS Banner" width="100%">
</p>

<h1 align="center">TaishanPi Manifests</h1>

<p align="center">
  <b>Unified repo manifest repository for TaishanPi development boards</b><br>
  TaishanPi 系列开发板的统一 repo manifest 仓库
</p>

---

## 🚀 Quick Start

### TaishanPi-3 (RK3576)

**One-Click Install** - Automatically sets up build environment and downloads SDK:

```bash
# Linux SDK (Buildroot/Debian/Ubuntu)
curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | bash -s -- -b linux/tspi-3-260402 -m github

# Android 14 SDK
curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | bash -s -- -b android14/tspi-3-260416 -m github
```

> 中国用户网络访问 GitHub 不稳定时，将 `-m github` 替换为 `-m gitee` 即可走 Gitee 镜像。

### TaishanPi-4M (RK3588)

Run one of the following commands as a regular user from a directory outside any existing SDK checkout. The installer checks build dependencies and creates `./TaishanPi-4-Linux` or `./TaishanPi-4-Android14`.

```bash
# Linux SDK (Buildroot, Debian, Ubuntu 24.04 Server or GNOME)
curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | bash -s -- -b linux/tspi-4-261127 -m github

# Android 14 SDK
curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | bash -s -- -b android14/tspi-4-261126 -m github
```

For the first 4M Android 14 release, use `-m github` for the manifest. The installer downloads source code and Git LFS objects from CNB without a CNB account. To resume an interrupted download, rerun the same command from the same parent directory.

To download the 4M Android 14 sources without installing build packages, set `TSPI_SOURCE_ONLY=1` on the `bash` command. The installer still checks and installs missing download tools.

```bash
curl -fsSL https://wiki.lckfb.com/storage/scripts/TaishanPi-manifests/install | TSPI_SOURCE_ONLY=1 bash -s -- -b android14/tspi-4-261126 -m github
```

> 中国用户网络访问 GitHub 不稳定时，将 `-m github` 替换为 `-m gitee` 即可走 Gitee 镜像。

---

## 💻 System Requirements

### TaishanPi-3 Host Requirements

| Component | Requirement |
|-----------|-------------|
| **OS** | Ubuntu 22.04 LTS (Jammy Jellyfish) |
| **CPU** | x86_64 with VT-x/AMD-V support |
| **RAM** | 16GB+ recommended |
| **Storage** | Linux: 120GB+ / Android: 300GB+ (source + build output) |
| **Network** | Stable internet connection |

**Note**: The installer automatically checks system compatibility and installs required dependencies.

### TaishanPi-4M Host Requirements

| Component | Requirement |
|-----------|-------------|
| **OS** | Ubuntu 22.04 LTS (x86_64) |
| **Storage** | Linux: ~25GB for source, plus build output. Android 14: the installer requires 150 GiB free for a fresh checkout. Allow 400 GiB including build output. |
| **CPU and RAM** | For Android 14, 16 cores and 32 GB RAM are recommended. |
| **Tools** | Git, Git LFS, Python 3, GnuPG and curl |
| **Network** | Stable internet connection |

---

## 📦 Available SDKs

| Platform | Board | Branch | Download | Disk Needed | Code Hosting |
|----------|-------|--------|----------|-------------|---------------|
| **Linux** | TaishanPi-3 | `linux/tspi-3-260402` | ~30GB | 120GB+ | [cnb.cool](https://cnb.cool/TaishanPi-3-Rockchip-Linux) |
| **Android 14** | TaishanPi-3 | `android14/tspi-3-260416` | ~100GB | 300GB+ | [cnb.cool](https://cnb.cool/TaishanPi-3-Rockchip-Android) |
| **Linux** | TaishanPi-4M | `linux/tspi-4-261127` | ~7.4GB | ~25GB + build output | [cnb.cool](https://cnb.cool/TaishanPi-4-Rockchip-Linux) |
| **Android 14** | TaishanPi-4M | `android14/tspi-4-261126` | 25–55 GiB estimated | 400 GiB recommended | [cnb.cool](https://cnb.cool/TaishanPi-4-Rockchip-Android) |

---

## 🛠️ Manual Installation

For advanced users who want to download source code only (without build dependencies):

<details>
<summary><b>Click to expand manual installation steps</b></summary>

### 1. Install repo tool

```bash
mkdir -p ~/.bin
curl -fsSL https://cnb.cool/jlckfb/git-repo/-/git/raw/main/repo -o ~/.bin/repo
chmod a+rx ~/.bin/repo
export PATH="$HOME/.bin:$PATH"
export REPO_URL="https://cnb.cool/jlckfb/git-repo"
export REPO_REV="main"
```

### 2. Download SDK

**TaishanPi-3 Linux SDK:**
```bash
mkdir -p ~/TaishanPi-3-Linux && cd ~/TaishanPi-3-Linux
repo init -u https://github.com/jlckfb/TaishanPi-manifests.git -b linux/tspi-3-260402 --depth=1 --no-clone-bundle
repo sync -c --no-clone-bundle -j$(nproc)
```

**TaishanPi-3 Android 14 SDK:**
```bash
mkdir -p ~/TaishanPi-3-Android14 && cd ~/TaishanPi-3-Android14
repo init -u https://github.com/jlckfb/TaishanPi-manifests.git -b android14/tspi-3-260416 --depth=1 --no-clone-bundle
repo sync -c --no-clone-bundle -j$(nproc)
```

**TaishanPi-4M Linux SDK:**

Install Git LFS before syncing the 4M SDK.

```bash
sudo apt-get install -y git-lfs
git lfs install
mkdir -p ~/TaishanPi-4-Linux && cd ~/TaishanPi-4-Linux
repo init -u https://github.com/jlckfb/TaishanPi-manifests.git -b linux/tspi-4-261127 --manifest-depth=1 --depth=1 --no-clone-bundle --git-lfs
repo sync -c --no-clone-bundle -j4
```

**TaishanPi-4M Android 14 SDK:**

Start outside any existing SDK checkout. These commands create a new directory, sync the sources, then fetch and verify the three Git LFS files. To resume an interrupted sync, enter `TaishanPi-4-Android14` and repeat the commands from `repo sync` onward, including `GIT_LFS_SKIP_SMUDGE=1`.

```bash
sudo apt-get install -y git-lfs
git lfs install
(
  set -e
  mkdir TaishanPi-4-Android14
  cd TaishanPi-4-Android14
  repo init -u https://github.com/jlckfb/TaishanPi-manifests.git \
    -b android14/tspi-4-261126 \
    --repo-url=https://cnb.cool/jlckfb/git-repo --repo-rev=refs/tags/v2.62 \
    --manifest-depth=1 --depth=1 --git-lfs --no-clone-bundle
  GIT_LFS_SKIP_SMUDGE=1 repo sync -c --no-manifest-update --no-tags --no-clone-bundle -j4
  git -C prebuilts/module_sdk/art lfs pull cnb
  git -C packages/modules/Virtualization lfs pull cnb
  git -C prebuilts/module_sdk/art lfs fsck
  git -C packages/modules/Virtualization lfs fsck
)
```

> 已同步到 Gitee 的分支可将 `repo init -u` 的 URL 替换为 `https://gitee.com/taishanpi/TaishanPi-manifests.git`。

### 3. Fetch LFS files (if needed)

Skip this step for TaishanPi-4M Android 14. The commands above already fetch its LFS objects.

```bash
# Install git-lfs if not already installed
sudo apt-get install git-lfs

# Pull LFS objects for repos that use them
repo forall -c 'git lfs ls-files 2>/dev/null | head -1 | grep -q . && git lfs pull'
```

</details>

---

## 📁 Repository Structure

```
TaishanPi-manifests/
├── main                         # Bootstrap script + README
├── linux/tspi-3-260402          # Linux SDK manifest + setup script
├── linux/tspi-4-261127          # Linux SDK manifest + setup script
├── android14/tspi-3-260416      # Android 14 SDK manifest + setup script
└── android14/tspi-4-261126      # Android 14 SDK manifest + setup script
```

Each SDK branch contains:
- `default.xml` - repo manifest defining all repositories
- `setup.sh` - Automated installation script with dependency management

---

## 📋 Branch Naming Convention

Format: `{os}{version}/{board}-{date}`

Examples:
- `linux/tspi-3-260402` - Linux SDK for TaishanPi-3, released 2026-04-02
- `linux/tspi-4-261127` - Linux SDK for TaishanPi-4M, released 2026-11-27
- `android14/tspi-3-260416` - Android 14 SDK for TaishanPi-3, released 2026-04-16
- `android14/tspi-4-261126` - Android 14 SDK for TaishanPi-4M, based on the 2026-11-26 source snapshot

---

## 📖 Documentation

**TaishanPi Wiki:**
- [English Documentation](https://wiki.lckfb.com/en/tspi-series/)
- [中文文档](https://wiki.lckfb.com/zh-hans/tspi-series/)

**Official Websites:**
- [LCKFB China (中文官网)](https://lckfb.com/)
- [LCKFB Global (Global Website)](https://openkits.easyeda.com/)

---

## 🤝 Contributing

Contributions are welcome! Please follow these guidelines:
- Use English for commit messages (see existing commits for format)
- Test changes on Ubuntu 22.04 LTS before sub
- Update documentation when adding new features

---

## 📄 License

This repository contains manifest files and installation scripts. Individual SDK components are licensed separately - refer to each repository for specific license information.
