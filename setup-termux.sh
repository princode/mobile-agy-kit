#!/usr/bin/env bash
#
# mobile-agy-kit — Android Termux 一键初始化脚本
# 原生 Antigravity CLI (agy, android_arm64) + 双端同步私人大脑套件
#
# 用法:
#   curl -fsSL https://raw.githubusercontent.com/princode/mobile-agy-kit/main/setup-termux.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/princode/mobile-agy-kit/main/setup-termux.sh | bash -s -- --mirror cn
#

set -euo pipefail

KIT_REPO_DEFAULT="https://github.com/princode/mobile-agy-kit.git"
KIT_RAW_OWNER_REPO="princode/mobile-agy-kit"
KIT_BRANCH_DEFAULT="main"
KIT_INSTALL_DIR="${HOME}/.local/share/mobile-agy-kit"
KIT_CONFIG_DIR="${HOME}/.config/mobile-agy-kit"
PROXY_ENV_FILE="${KIT_CONFIG_DIR}/proxy.env"
LOCAL_BIN="${HOME}/.local/bin"
AGY_INSTALL_URL="https://antigravity.google/cli/install.sh"
AGY_ANDROID_MANIFEST="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/android_arm64.json"

MIRROR="${MIRROR:-}"
PROXY_URL=""
NO_PROXY_DETECT=0
BRAIN_DIR="${BRAIN_DIR:-${HOME}/brain}"
REPO_URL="${KIT_REPO_URL:-${KIT_REPO_DEFAULT}}"
BRANCH="${KIT_BRANCH:-${KIT_BRANCH_DEFAULT}}"
SKIP_UPGRADE=0
SKIP_AGY=0
DRY_RUN=0

# ---------- 彩色日志 ----------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RESET='\033[0m'
  C_BOLD='\033[1m'
  C_BLUE='\033[36m'
  C_GREEN='\033[32m'
  C_YELLOW='\033[33m'
  C_RED='\033[31m'
else
  C_RESET='' C_BOLD='' C_BLUE='' C_GREEN='' C_YELLOW='' C_RED=''
fi

info()  { printf '%b[INFO]%b %s\n' "${C_BLUE}" "${C_RESET}" "$*"; }
ok()    { printf '%b[ OK ]%b %s\n' "${C_GREEN}" "${C_RESET}" "$*"; }
warn()  { printf '%b[WARN]%b %s\n' "${C_YELLOW}" "${C_RESET}" "$*" >&2; }
err()   { printf '%b[ERR ]%b %s\n' "${C_RED}" "${C_RESET}" "$*" >&2; }
step()  { printf '\n%b==> %s%b\n' "${C_BOLD}${C_BLUE}" "$*" "${C_RESET}"; }

usage() {
  cat <<'EOF'
mobile-agy-kit Termux 安装脚本

用法:
  setup-termux.sh [选项]

选项:
  --mirror <cn|tuna|default>  切换 Termux APT 镜像源（cn/tuna = 清华大学 TUNA 镜像）
  --proxy <url>               手动指定本地代理（如 http://127.0.0.1:7890 或 socks5h://127.0.0.1:10808）
  --no-proxy                  跳过本地代理端口自动探测
  --brain-dir <path>          私人大脑仓库路径（默认: ~/brain）
  --repo-url <url>            指定套件 Git 仓库地址
  --branch <name>             指定套件分支（默认: main）
  --skip-upgrade              跳过 apt-get full-upgrade（仅二次刷新配置时使用）
  --skip-agy                  跳过 Antigravity CLI (agy) 安装
  --dry-run                   演练模式（打印步骤而不修改系统包或外部状态）
  -h, --help                  显示帮助信息
EOF
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --mirror)
        [ -n "${2:-}" ] || { err "--mirror 需要参数 (cn|tuna|default)"; exit 1; }
        MIRROR="$2"
        shift
        ;;
      --mirror=*)
        MIRROR="${1#*=}"
        ;;
      --proxy)
        [ -n "${2:-}" ] || { err "--proxy 需要参数"; exit 1; }
        PROXY_URL="$2"
        shift
        ;;
      --proxy=*)
        PROXY_URL="${1#*=}"
        ;;
      --no-proxy)
        NO_PROXY_DETECT=1
        ;;
      --brain-dir)
        [ -n "${2:-}" ] || { err "--brain-dir 需要路径参数"; exit 1; }
        BRAIN_DIR="$2"
        shift
        ;;
      --brain-dir=*)
        BRAIN_DIR="${1#*=}"
        ;;
      --repo-url)
        [ -n "${2:-}" ] || { err "--repo-url 需要地址参数"; exit 1; }
        REPO_URL="$2"
        shift
        ;;
      --branch)
        [ -n "${2:-}" ] || { err "--branch 需要分支名"; exit 1; }
        BRANCH="$2"
        shift
        ;;
      --skip-upgrade)
        SKIP_UPGRADE=1
        ;;
      --skip-agy)
        SKIP_AGY=1
        ;;
      --dry-run)
        DRY_RUN=1
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        err "未知参数: $1"
        usage
        exit 1
        ;;
    esac
    shift
  done
}

is_termux() {
  if [ -n "${TERMUX_VERSION:-}" ]; then
    return 0
  fi
  if [ -n "${PREFIX:-}" ] && [[ "${PREFIX}" == *com.termux* ]]; then
    return 0
  fi
  if [ "$(uname -o 2>/dev/null || true)" = "Android" ]; then
    return 0
  fi
  return 1
}

run_cmd() {
  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] $*"
    return 0
  fi
  "$@"
}

# ---------- Step 1: 切换清华 TUNA 镜像 ----------
configure_mirror() {
  local mirror_lc
  mirror_lc="$(printf '%s' "${MIRROR}" | tr '[:upper:]' '[:lower:]')"
  if [ -z "${mirror_lc}" ] || [ "${mirror_lc}" = "default" ]; then
    return 0
  fi

  case "${mirror_lc}" in
    cn|tuna|tsinghua)
      step "1. 切换 Termux APT 为清华大学 TUNA 镜像源"
      local prefix="${PREFIX:-/data/data/com.termux/files/usr}"
      local apt_dir="${prefix}/etc/apt"
      local sources_file="${apt_dir}/sources.list"

      if [ "${DRY_RUN}" -eq 1 ]; then
        info "[dry-run] 写入 ${sources_file} -> https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main"
        return 0
      fi

      if [ ! -d "${apt_dir}" ]; then
        warn "未找到 Termux APT 目录 (${apt_dir})，跳过镜像切换"
        return 0
      fi

      if [ -f "${sources_file}" ] && [ ! -f "${sources_file}.orig" ]; then
        cp "${sources_file}" "${sources_file}.orig"
      fi

      cat > "${sources_file}" <<'EOF'
# Configured by mobile-agy-kit (--mirror cn / Tsinghua TUNA)
deb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main stable main
EOF

      if [ -f "${apt_dir}/sources.list.d/x11.list" ]; then
        printf 'deb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-x11 x11 main\n' \
          > "${apt_dir}/sources.list.d/x11.list"
      fi
      if [ -f "${apt_dir}/sources.list.d/root.list" ]; then
        printf 'deb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-root root stable\n' \
          > "${apt_dir}/sources.list.d/root.list"
      fi

      # 同步更新 Termux pkg 的 chosen_mirrors 符号链接，避免后续 pkg 切回默认慢源
      local tuna_mirror_def="${prefix}/etc/termux/mirrors/chinese_mainland/mirrors.tuna.tsinghua.edu.cn"
      local chosen_mirror="${prefix}/etc/termux/chosen_mirrors"
      if [ -f "${tuna_mirror_def}" ]; then
        ln -sf "${tuna_mirror_def}" "${chosen_mirror}" 2>/dev/null || true
      fi

      ok "已切换到清华 TUNA 镜像源"
      ;;
    *)
      warn "未知镜像选项 '${MIRROR}'（支持: cn, tuna, default），保持当前镜像"
      ;;
  esac
}

# ---------- Step 2: 先 full-upgrade 防 libcurl/OpenSSL 符号报错，再装依赖 ----------
upgrade_and_install_packages() {
  step "2. 升级基础库并安装依赖 (先 apt-get full-upgrade 防 libcurl/OpenSSL 符号报错)"

  if ! is_termux && [ "${DRY_RUN}" -eq 0 ] && [ "${MOBILE_AGY_TEST_MODE:-0}" != "1" ]; then
    warn "当前并非 Android Termux 环境（请使用 pc/setup-pc.sh），跳过 Termux apt-get 升级"
    return 0
  fi

  if [ "${SKIP_UPGRADE}" -eq 0 ]; then
    info "执行 apt-get update && apt-get full-upgrade -y ..."
    if [ "${DRY_RUN}" -eq 1 ]; then
      info "[dry-run] DEBIAN_FRONTEND=noninteractive apt-get update"
      info "[dry-run] DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
    else
      DEBIAN_FRONTEND=noninteractive apt-get update
      DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold"
      ok "基础系统库全量升级完成（libcurl / OpenSSL ABI 已对齐）"
    fi
  else
    info "已指定 --skip-upgrade，跳过 full-upgrade"
  fi

  local core_pkgs=(git python tmux openssh curl ca-certificates coreutils ncurses-utils jq)
  local opt_pkgs=(ttyd termux-api ripgrep)

  info "安装核心软件包: ${core_pkgs[*]}"
  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] apt-get install -y ${core_pkgs[*]}"
    info "[dry-run] apt-get install -y ${opt_pkgs[*]} (optional)"
  else
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
      -o Dpkg::Options::="--force-confdef" \
      -o Dpkg::Options::="--force-confold" \
      "${core_pkgs[@]}"

    for pkg_name in "${opt_pkgs[@]}"; do
      if DEBIAN_FRONTEND=noninteractive apt-get install -y \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold" \
        "${pkg_name}" >/dev/null 2>&1; then
        ok "已安装可选组件: ${pkg_name}"
      else
        warn "可选组件 ${pkg_name} 安装失败或暂不可用，跳过（不影响主流程）"
      fi
    done
  fi
}

# ---------- Step 3: 自动探测本地代理端口 ----------
save_and_export_proxy() {
  local url="$1"
  export http_proxy="${url}"
  export https_proxy="${url}"
  export HTTP_PROXY="${url}"
  export HTTPS_PROXY="${url}"
  export all_proxy="${url}"
  export ALL_PROXY="${url}"
  export no_proxy="127.0.0.1,localhost,::1"
  export NO_PROXY="127.0.0.1,localhost,::1"

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 保存代理配置 ${url} -> ${PROXY_ENV_FILE}"
    return 0
  fi

  mkdir -p "${KIT_CONFIG_DIR}"
  cat > "${PROXY_ENV_FILE}" <<EOF
# Auto-generated by mobile-agy-kit
export http_proxy="${url}"
export https_proxy="${url}"
export HTTP_PROXY="${url}"
export HTTPS_PROXY="${url}"
export all_proxy="${url}"
export ALL_PROXY="${url}"
export no_proxy="127.0.0.1,localhost,::1"
export NO_PROXY="127.0.0.1,localhost,::1"
EOF
  ok "已启用并持久化代理: ${url}"
}

tcp_port_open() {
  local host="$1"
  local port="$2"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.settimeout(0.35)
try:
    s.connect((sys.argv[1], int(sys.argv[2])))
    sys.exit(0)
except Exception:
    sys.exit(1)
finally:
    s.close()
' "${host}" "${port}" 2>/dev/null
    return $?
  fi
  timeout 1 bash -c "exec 3<>/dev/tcp/${host}/${port}" >/dev/null 2>&1
}

probe_proxy_url() {
  local candidate="$1"
  if ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  # 用极轻量的 204 端点或 GitHub 验证该端口确实是代理（而非 Clash 9090 API 等普通 Web 服务）
  curl --proxy "${candidate}" --connect-timeout 2 --max-time 4 -fsSI "https://www.gstatic.com/generate_204" >/dev/null 2>&1 \
    || curl --proxy "${candidate}" --connect-timeout 2 --max-time 4 -fsSI "https://github.com" >/dev/null 2>&1
}

detect_local_proxy() {
  step "3. 检测本地代理端口"

  if [ -n "${PROXY_URL}" ]; then
    if [[ "${PROXY_URL}" =~ ^[0-9]+$ ]]; then
      PROXY_URL="http://127.0.0.1:${PROXY_URL}"
    fi
    save_and_export_proxy "${PROXY_URL}"
    return 0
  fi

  if [ "${NO_PROXY_DETECT}" -eq 1 ]; then
    info "已指定 --no-proxy，跳过代理探测"
    return 0
  fi

  # 若当前环境已有代理，沿用之
  local existing="${https_proxy:-${HTTPS_PROXY:-${http_proxy:-${HTTP_PROXY:-${ALL_PROXY:-${all_proxy:-}}}}}}"
  if [ -n "${existing}" ]; then
    info "沿用当前环境变量中的代理: ${existing}"
    save_and_export_proxy "${existing}"
    return 0
  fi

  # 若已有保存的代理配置且端口存活，加载之
  if [ -f "${PROXY_ENV_FILE}" ]; then
    # shellcheck disable=SC1090
    source "${PROXY_ENV_FILE}" || true
    local saved="${https_proxy:-${http_proxy:-}}"
    if [ -n "${saved}" ] && probe_proxy_url "${saved}"; then
      ok "沿用已保存且可用的本地代理: ${saved}"
      return 0
    fi
  fi

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 扫描本地常用代理端口: HTTP(7890 7897 10809 2080 20171 1081 8118 8888 8080) / SOCKS5(7891 10808 1080 20170)"
    return 0
  fi

  # 常见 Android 代理工具端口（Clash/Mihomo/FlClash/v2rayNG/NekoBox/Sing-box）
  local http_ports=(7890 7897 10809 2080 20171 1081 8118 8888 8080)
  local socks_ports=(7891 10808 1080 20170)
  local open_fallback=""
  local p candidate

  for p in "${http_ports[@]}"; do
    if tcp_port_open 127.0.0.1 "${p}"; then
      candidate="http://127.0.0.1:${p}"
      if probe_proxy_url "${candidate}"; then
        save_and_export_proxy "${candidate}"
        return 0
      fi
      # 混合端口也尝试 socks5h
      candidate="socks5h://127.0.0.1:${p}"
      if probe_proxy_url "${candidate}"; then
        save_and_export_proxy "${candidate}"
        return 0
      fi
      [ -z "${open_fallback}" ] && open_fallback="http://127.0.0.1:${p}"
    fi
  done

  for p in "${socks_ports[@]}"; do
    if tcp_port_open 127.0.0.1 "${p}"; then
      candidate="socks5h://127.0.0.1:${p}"
      if probe_proxy_url "${candidate}"; then
        save_and_export_proxy "${candidate}"
        return 0
      fi
      [ -z "${open_fallback}" ] && open_fallback="socks5h://127.0.0.1:${p}"
    fi
  done

  if [ -n "${open_fallback}" ]; then
    warn "检测到端口开放 (${open_fallback}) 但出网验证未通过，暂不强制启用（可随时运行 brain-proxy set 手动指定）"
  else
    info "未检测到本地代理端口，将使用直连或系统 VPN (TUN) 模式"
  fi
}

# ---------- Step 4: 获取或定位 mobile-agy-kit 源码 ----------
download_kit_via_cdn_fallback() {
  local target_dir="$1"
  local base_url="https://cdn.jsdelivr.net/gh/${KIT_RAW_OWNER_REPO}@${BRANCH}"
  local files=(
    "bin/ai"
    "bin/brain-remind"
    "bin/brain-sync"
    "bin/brain-capture"
    "bin/brain-proxy"
    "bin/brain-doctor"
    "configs/termux.properties"
    "configs/tmux.conf"
    "configs/agy-settings.json"
    "configs/bashrc.snippet"
    "templates/AGENTS.md"
    "templates/reminders.json"
    "templates/.gitignore"
    "templates/.agents/hooks.json"
    "templates/.agents/skills/personal-brain/SKILL.md"
    "shortcuts/AI-Brain"
    "shortcuts/AI-Web-Terminal"
    "shortcuts/Quick-Capture"
    "shortcuts/Brain-Remind"
    "shortcuts/Brain-Sync"
    "pc/brain.ps1"
    "pc/setup-pc.sh"
  )

  warn "GitHub 直连克隆失败，尝试通过 jsDelivr CDN 下载套件文件..."
  mkdir -p "${target_dir}"
  local rel dst
  for rel in "${files[@]}"; do
    dst="${target_dir}/${rel}"
    mkdir -p "$(dirname "${dst}")"
    if ! curl -fsSL --connect-timeout 8 --max-time 20 "${base_url}/${rel}" -o "${dst}"; then
      err "CDN 下载失败: ${base_url}/${rel}"
      return 1
    fi
  done
  chmod +x "${target_dir}"/bin/* "${target_dir}"/shortcuts/* "${target_dir}/pc/setup-pc.sh" 2>/dev/null || true
  ok "已通过 CDN 完整获取套件文件 → ${target_dir}"
}

resolve_kit_source() {
  step "4. 定位或拉取 mobile-agy-kit 套件文件"

  local script_path="${BASH_SOURCE[0]:-}"
  if [ -n "${script_path}" ] && [ -f "${script_path}" ]; then
    local script_dir
    script_dir="$(cd "$(dirname "${script_path}")" && pwd)"
    if [ -f "${script_dir}/bin/ai" ] && [ -f "${script_dir}/configs/termux.properties" ]; then
      KIT_SRC_DIR="${script_dir}"
      ok "使用本地仓库目录: ${KIT_SRC_DIR}"
      return 0
    fi
  fi

  KIT_SRC_DIR="${KIT_INSTALL_DIR}"
  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 克隆/更新 ${REPO_URL} (${BRANCH}) -> ${KIT_SRC_DIR}"
    return 0
  fi

  mkdir -p "$(dirname "${KIT_SRC_DIR}")"
  if [ -d "${KIT_SRC_DIR}/.git" ]; then
    info "更新本地套件仓库: ${KIT_SRC_DIR}"
    if ! git -C "${KIT_SRC_DIR}" pull --ff-only origin "${BRANCH}" >/dev/null 2>&1; then
      warn "git pull 失败，尝试重新拉取..."
      git -C "${KIT_SRC_DIR}" fetch --depth 1 origin "${BRANCH}" >/dev/null 2>&1 \
        && git -C "${KIT_SRC_DIR}" reset --hard "origin/${BRANCH}" >/dev/null 2>&1 \
        || warn "保持现有本地套件副本继续安装"
    fi
    ok "套件仓库就绪: ${KIT_SRC_DIR}"
    return 0
  fi

  rm -rf "${KIT_SRC_DIR}"
  if git clone --depth 1 --branch "${BRANCH}" "${REPO_URL}" "${KIT_SRC_DIR}"; then
    ok "已克隆套件仓库 → ${KIT_SRC_DIR}"
  else
    download_kit_via_cdn_fallback "${KIT_SRC_DIR}"
  fi
}

# ---------- Step 5: 安装官方原生 android_arm64 Antigravity CLI (agy) ----------
install_agy_android_direct() {
  info "尝试从官方 android_arm64 manifest 直接安装 agy..."
  local manifest_json version url sha512 tmp_dir archive extracted actual_sha
  manifest_json="$(curl -fsSL --connect-timeout 10 --max-time 20 "${AGY_ANDROID_MANIFEST}")" || return 1

  version="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("version",""))' "${manifest_json}" 2>/dev/null || true)"
  url="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("url",""))' "${manifest_json}" 2>/dev/null || true)"
  sha512="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("sha512",""))' "${manifest_json}" 2>/dev/null || true)"

  if [ -z "${url}" ] || [ -z "${sha512}" ]; then
    err "无法解析官方 android_arm64 manifest"
    return 1
  fi

  info "官方最新版本: ${version} (android_arm64)"
  tmp_dir="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${tmp_dir}'" RETURN

  archive="${tmp_dir}/cli_android_arm64.tar.gz"
  curl -fsSL --connect-timeout 15 --max-time 180 -o "${archive}" "${url}" || return 1

  actual_sha="$(sha512sum "${archive}" | awk '{print $1}')"
  if [ "${actual_sha}" != "${sha512}" ]; then
    err "SHA-512 校验失败，已中止安装"
    return 1
  fi

  tar -xzf "${archive}" -C "${tmp_dir}" antigravity || return 1
  extracted="${tmp_dir}/antigravity"
  mkdir -p "${LOCAL_BIN}"
  cp "${extracted}" "${LOCAL_BIN}/agy"
  chmod +x "${LOCAL_BIN}/agy"
  "${LOCAL_BIN}/agy" install --dir "${LOCAL_BIN}" >/dev/null 2>&1 || true
  ok "已安装官方原生 android_arm64 agy ${version} → ${LOCAL_BIN}/agy"
}

install_agy() {
  step "5. 安装官方原生 Antigravity CLI (agy / android_arm64)"

  if [ "${SKIP_AGY}" -eq 1 ]; then
    info "已指定 --skip-agy，跳过 agy 安装"
    return 0
  fi

  if [ -x "${LOCAL_BIN}/agy" ]; then
    local existing_ver
    existing_ver="$("${LOCAL_BIN}/agy" --version 2>/dev/null || echo "installed")"
    ok "检测到已安装 agy: ${LOCAL_BIN}/agy (${existing_ver})"
    return 0
  fi

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] curl -fsSL ${AGY_INSTALL_URL} | bash -s -- --dir ${LOCAL_BIN}"
    return 0
  fi

  local arch
  arch="$(uname -m 2>/dev/null || echo unknown)"
  if is_termux && [ "${arch}" != "aarch64" ] && [ "${arch}" != "arm64" ]; then
    warn "当前 Android 架构为 ${arch}，官方原生 Termux 构建仅提供 android_arm64 (aarch64)"
  fi

  mkdir -p "${LOCAL_BIN}"
  info "正在运行官方安装脚本 (${AGY_INSTALL_URL})..."
  if curl -fsSL --connect-timeout 10 --max-time 180 "${AGY_INSTALL_URL}" | bash -s -- --dir "${LOCAL_BIN}"; then
    if [ -x "${LOCAL_BIN}/agy" ]; then
      local ver
      ver="$("${LOCAL_BIN}/agy" --version 2>/dev/null || echo "installed")"
      ok "官方原生 agy 安装成功: ${ver}"
      return 0
    fi
  fi

  # 如果官方脚本未识别或网络波动，尝试直接拉取官方 android_arm64 manifest
  if is_termux && { [ "${arch}" = "aarch64" ] || [ "${arch}" = "arm64" ]; }; then
    if install_agy_android_direct; then
      return 0
    fi
  fi

  warn "agy 下载失败（常见原因：国内网络未开启代理或未放行 antigravity.google / storage.googleapis.com）"
  warn "套件其余工具与配置将继续安装；开启代理后运行以下两行即可补装 agy："
  warn "  brain-proxy auto && source ~/.config/mobile-agy-kit/proxy.env"
  warn "  curl -fsSL ${AGY_INSTALL_URL} | bash"
}

# ---------- Step 6: 安装核心工具到 ~/.local/bin ----------
install_bin_tools() {
  step "6. 安装移动端核心工具到 ${LOCAL_BIN}"

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 复制 bin/{ai,brain-remind,brain-sync,brain-capture,brain-proxy,brain-doctor} -> ${LOCAL_BIN}"
    info "[dry-run] 创建软链 brain -> ai, q -> brain-capture"
    return 0
  fi

  mkdir -p "${LOCAL_BIN}"
  local tools=(ai brain-remind brain-sync brain-capture brain-proxy brain-doctor)
  local tool
  for tool in "${tools[@]}"; do
    cp "${KIT_SRC_DIR}/bin/${tool}" "${LOCAL_BIN}/${tool}"
    chmod +x "${LOCAL_BIN}/${tool}"
  done

  ln -sf "${LOCAL_BIN}/ai" "${LOCAL_BIN}/brain"
  ln -sf "${LOCAL_BIN}/brain-capture" "${LOCAL_BIN}/q"
  ok "已安装: ${tools[*]} 以及别名 brain、q"
}

# ---------- Step 7: 部署 Termux / tmux / AGY / Widget 配置 ----------
backup_and_copy() {
  local src="$1"
  local dst="$2"
  mkdir -p "$(dirname "${dst}")"
  if [ -f "${dst}" ] && ! cmp -s "${src}" "${dst}"; then
    local bak="${dst}.bak.$(date +%Y%m%d%H%M%S)"
    cp "${dst}" "${bak}"
    info "已备份原有配置 → ${bak}"
  fi
  cp "${src}" "${dst}"
}

merge_agy_settings() {
  local src="$1"
  local dst="${HOME}/.gemini/antigravity-cli/settings.json"
  mkdir -p "$(dirname "${dst}")"

  python3 - "${src}" "${dst}" <<'PYEOF'
import json, os, sys
src_path, dst_path = sys.argv[1], sys.argv[2]

with open(src_path, "r", encoding="utf-8") as f:
    template = json.load(f)

data = {}
if os.path.exists(dst_path):
    try:
        with open(dst_path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
            if isinstance(loaded, dict):
                data = loaded
    except Exception:
        bak = dst_path + ".bak"
        os.replace(dst_path, bak)
        data = {}

# 保留用户已有配置，合并必需的 $schema 与 usageIndicators
if "$schema" not in data and "$schema" in template:
    data["$schema"] = template["$schema"]

existing_ind = data.get("usageIndicators")
if not isinstance(existing_ind, list):
    existing_ind = []
for item in template.get("usageIndicators", ["context", "quota"]):
    if item not in existing_ind:
        existing_ind.append(item)
data["usageIndicators"] = existing_ind

for k, v in template.items():
    if k not in data:
        data[k] = v

tmp_path = dst_path + ".tmp"
with open(tmp_path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.chmod(tmp_path, 0o600)
os.replace(tmp_path, dst_path)
PYEOF
}

deploy_configs() {
  step "7. 部署手机专属优化配置 (Termux / tmux / AGY / Widget)"

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 部署 termux.properties, tmux.conf, agy settings.json, ~/.shortcuts/*"
    return 0
  fi

  # termux.properties
  backup_and_copy "${KIT_SRC_DIR}/configs/termux.properties" "${HOME}/.termux/termux.properties"
  if command -v termux-reload-settings >/dev/null 2>&1; then
    termux-reload-settings || true
  fi
  ok "已部署 ~/.termux/termux.properties（双行触屏快捷键）"

  # tmux.conf
  backup_and_copy "${KIT_SRC_DIR}/configs/tmux.conf" "${HOME}/.tmux.conf"
  ok "已部署 ~/.tmux.conf（mouse on 触屏滚屏 + 移动端精简状态栏）"

  # AGY settings.json
  merge_agy_settings "${KIT_SRC_DIR}/configs/agy-settings.json"
  ok "已更新 ~/.gemini/antigravity-cli/settings.json（已启用 usageIndicators: [\"context\", \"quota\"]）"

  # Termux:Widget 快捷方式
  mkdir -p "${HOME}/.shortcuts"
  chmod 700 "${HOME}/.shortcuts"
  local w
  for w in "${KIT_SRC_DIR}"/shortcuts/*; do
    [ -f "${w}" ] || continue
    cp "${w}" "${HOME}/.shortcuts/$(basename "${w}")"
    chmod +x "${HOME}/.shortcuts/$(basename "${w}")"
  done
  ok "已安装 Termux:Widget 桌面快捷方式 → ~/.shortcuts/"
}

# ---------- Step 8: 初始化私人大脑目录 ~/brain ----------
init_brain_workspace() {
  step "8. 初始化私人大脑目录 (${BRAIN_DIR})"

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 初始化 ${BRAIN_DIR}（inbox/notes/projects/.agents/reminders.json/AGENTS.md）"
    return 0
  fi

  mkdir -p \
    "${BRAIN_DIR}/inbox" \
    "${BRAIN_DIR}/notes" \
    "${BRAIN_DIR}/projects" \
    "${BRAIN_DIR}/.agents/skills/personal-brain"

  # 不覆盖用户已有文件（仅在缺失时写入）
  local pairs=(
    "templates/AGENTS.md:AGENTS.md"
    "templates/reminders.json:reminders.json"
    "templates/.gitignore:.gitignore"
    "templates/.agents/hooks.json:.agents/hooks.json"
    "templates/.agents/skills/personal-brain/SKILL.md:.agents/skills/personal-brain/SKILL.md"
  )
  local pair src_rel dst_rel
  for pair in "${pairs[@]}"; do
    src_rel="${pair%%:*}"
    dst_rel="${pair#*:}"
    if [ ! -f "${BRAIN_DIR}/${dst_rel}" ]; then
      cp "${KIT_SRC_DIR}/${src_rel}" "${BRAIN_DIR}/${dst_rel}"
    fi
  done

  # 确保空目录也能被 Git 追踪并同步到另一端
  for d in inbox notes projects; do
    if [ -z "$(ls -A "${BRAIN_DIR}/${d}" 2>/dev/null || true)" ]; then
      touch "${BRAIN_DIR}/${d}/.gitkeep"
    fi
  done

  if [ ! -d "${BRAIN_DIR}/.git" ]; then
    git -C "${BRAIN_DIR}" init -b main >/dev/null 2>&1 || git -C "${BRAIN_DIR}" init >/dev/null 2>&1
    ok "已初始化本地 Git 仓库: ${BRAIN_DIR}"
  else
    ok "保留现有私人大脑 Git 仓库: ${BRAIN_DIR}"
  fi
}

# ---------- Step 9: 幂等配置 ~/.bashrc ----------
configure_bashrc() {
  step "9. 配置 ~/.bashrc"

  local bashrc="${HOME}/.bashrc"
  local marker_start="# >>> mobile-agy-kit >>>"
  local marker_end="# <<< mobile-agy-kit <<<"

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 写入 mobile-agy-kit 配置段到 ${bashrc}"
    return 0
  fi

  touch "${bashrc}"

  python3 - "${bashrc}" "${KIT_SRC_DIR}/configs/bashrc.snippet" "${BRAIN_DIR}" "${marker_start}" "${marker_end}" <<'PYEOF'
import sys

bashrc_path, snippet_path, brain_dir, m_start, m_end = sys.argv[1:6]
with open(bashrc_path, "r", encoding="utf-8") as f:
    content = f.read()

with open(snippet_path, "r", encoding="utf-8") as f:
    snippet = f.read().replace("__BRAIN_DIR__", brain_dir).strip()

block = f"{m_start}\n{snippet}\n{m_end}\n"

if m_start in content and m_end in content:
    before = content.split(m_start, 1)[0]
    after = content.split(m_end, 1)[1].lstrip("\n")
    new_content = before.rstrip("\n")
    if new_content:
        new_content += "\n\n"
    new_content += block
    if after:
        new_content += "\n" + after
else:
    new_content = content.rstrip("\n")
    if new_content:
        new_content += "\n\n"
    new_content += block

with open(bashrc_path, "w", encoding="utf-8") as f:
    f.write(new_content)
PYEOF

  ok "已幂等更新 ${bashrc}"
}

# ---------- Step 10: 生成 ED25519 SSH 公钥并打印 ----------
setup_ssh_key() {
  step "10. 生成 ED25519 SSH 密钥（用于 GitHub 私人大脑同步）"

  local ssh_dir="${HOME}/.ssh"
  local key_file="${ssh_dir}/id_ed25519"
  local pub_file="${key_file}.pub"

  if [ "${DRY_RUN}" -eq 1 ]; then
    info "[dry-run] 检查/生成 ${key_file} 并打印公钥"
    return 0
  fi

  mkdir -p "${ssh_dir}"
  chmod 700 "${ssh_dir}"

  if [ ! -f "${key_file}" ]; then
    local device_tag="termux"
    if command -v getprop >/dev/null 2>&1; then
      device_tag="termux-$(getprop ro.product.model 2>/dev/null | tr ' ' '-' | tr -cd 'A-Za-z0-9._-' || echo android)"
    elif command -v hostname >/dev/null 2>&1; then
      device_tag="$(hostname 2>/dev/null || echo termux)"
    fi
    ssh-keygen -t ed25519 -N "" -C "${device_tag}" -f "${key_file}" >/dev/null
    chmod 600 "${key_file}"
    chmod 644 "${pub_file}"
    ok "已生成全新 ED25519 SSH 密钥: ${key_file}"
  else
    ok "保留已有 ED25519 SSH 密钥: ${key_file}"
  fi

  # 写入友好的 GitHub SSH Host 配置（幂等）
  local ssh_cfg="${ssh_dir}/config"
  touch "${ssh_cfg}"
  chmod 600 "${ssh_cfg}"
  if ! grep -q "Host github.com" "${ssh_cfg}" 2>/dev/null; then
    cat >> "${ssh_cfg}" <<'EOF'

# Added by mobile-agy-kit
Host github.com
  HostName github.com
  User git
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes
  ServerAliveInterval 30
  ServerAliveCountMax 3
EOF
  fi

  printf '\n%b==================== 你的 ED25519 SSH 公钥 ====================%b\n' "${C_BOLD}${C_GREEN}" "${C_RESET}"
  cat "${pub_file}"
  printf '%b===============================================================%b\n\n' "${C_BOLD}${C_GREEN}" "${C_RESET}"
}

print_next_steps() {
  cat <<EOF
🎉 mobile-agy-kit 安装完成！

下一步（只需 2 分钟）：
  1. 重新加载环境变量：
     source ~/.bashrc

  2. 将上方 SSH 公钥添加到 GitHub：
     https://github.com/settings/keys

  3. 关联你的私有大脑 GitHub 仓库（手机 + 电脑共用）：
     brain-sync link git@github.com:<你的账号>/<私有大脑仓库>.git

  4. 运行全链路自检：
     brain-doctor

  5. 启动私人大脑：
     ai                  # 或 brain（自动同步 + 顶部小闹表 + tmux 触屏滚屏）
     ai --web            # 本机 127.0.0.1:7681 Web 终端（中文输入法兜底）
     q "突然想到的灵感"   # 1 秒速记到 inbox/YYYY-MM-DD.md
     brain-remind list   # 查看周期提醒与打卡

EOF
}

main() {
  parse_args "$@"
  step "mobile-agy-kit — Android Termux 原生 AGY 私人大脑安装器"
  info "大脑目录: ${BRAIN_DIR}"

  configure_mirror
  upgrade_and_install_packages
  detect_local_proxy
  resolve_kit_source
  install_agy
  install_bin_tools
  deploy_configs
  init_brain_workspace
  configure_bashrc
  setup_ssh_key
  print_next_steps
}

main "$@"
