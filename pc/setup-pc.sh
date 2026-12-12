#!/usr/bin/env bash
#
# pc/setup-pc.sh — macOS / Linux 电脑端配套一键配置脚本
# 与 Android Termux 共用同一个私有大脑 Git 仓库（默认 ~/brain）
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
LOCAL_BIN="${HOME}/.local/bin"
BRAIN_DIR="${BRAIN_DIR:-${HOME}/brain}"
AGY_INSTALL_URL="https://antigravity.google/cli/install.sh"
SKIP_AGY=0
DRY_RUN=0

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RESET='\033[0m' C_BOLD='\033[1m' C_CYAN='\033[36m'
  C_GREEN='\033[32m' C_YELLOW='\033[33m' C_RED='\033[31m'
else
  C_RESET='' C_BOLD='' C_CYAN='' C_GREEN='' C_YELLOW='' C_RED=''
fi

info() { printf '%b[INFO]%b %s\n' "${C_CYAN}" "${C_RESET}" "$*"; }
ok()   { printf '%b[ OK ]%b %s\n' "${C_GREEN}" "${C_RESET}" "$*"; }
warn() { printf '%b[WARN]%b %s\n' "${C_YELLOW}" "${C_RESET}" "$*" >&2; }
step() { printf '\n%b==> %s%b\n' "${C_BOLD}${C_CYAN}" "$*" "${C_RESET}"; }

usage() {
  cat <<'EOF'
pc/setup-pc.sh — macOS / Linux 电脑端私人大脑配套安装脚本

用法:
  ./pc/setup-pc.sh [选项]

选项:
  --brain-dir <path>   指定大脑仓库路径（默认: ~/brain）
  --skip-agy           跳过 Antigravity CLI (agy) 安装
  --dry-run            演练模式（仅打印计划步骤）
  -h, --help           显示帮助
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --brain-dir)
      BRAIN_DIR="${2:-${BRAIN_DIR}}"
      shift
      ;;
    --brain-dir=*)
      BRAIN_DIR="${1#*=}"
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
      echo "[ERR] 未知参数: $1" >&2
      usage
      exit 1
      ;;
  esac
  shift
done

step "1. 检查基础依赖 (git / python3 / curl)"
for dep in git python3 curl; do
  if command -v "${dep}" >/dev/null 2>&1; then
    ok "${dep}: $(command -v "${dep}")"
  else
    warn "缺少 ${dep}，请先使用包管理器安装（macOS: brew install ${dep}；Ubuntu/Debian: sudo apt install ${dep}）"
  fi
done

step "2. 安装或检查 Antigravity CLI (agy)"
if [ "${SKIP_AGY}" -eq 1 ]; then
  info "已指定 --skip-agy，跳过"
elif command -v agy >/dev/null 2>&1 || [ -x "${LOCAL_BIN}/agy" ]; then
  ok "已检测到 agy"
elif [ "${DRY_RUN}" -eq 1 ]; then
  info "[dry-run] curl -fsSL ${AGY_INSTALL_URL} | bash -s -- --dir ${LOCAL_BIN}"
else
  mkdir -p "${LOCAL_BIN}"
  if curl -fsSL "${AGY_INSTALL_URL}" | bash -s -- --dir "${LOCAL_BIN}"; then
    ok "agy 安装完成"
  else
    warn "agy 安装失败，请检查网络或代理后手动运行: curl -fsSL ${AGY_INSTALL_URL} | bash"
  fi
fi

step "3. 安装工具到 ${LOCAL_BIN}"
if [ "${DRY_RUN}" -eq 1 ]; then
  info "[dry-run] 复制 bin/* 到 ${LOCAL_BIN} 并创建 brain / q 软链"
else
  mkdir -p "${LOCAL_BIN}"
  for tool in ai brain-remind brain-sync brain-capture brain-proxy brain-doctor; do
    cp "${KIT_ROOT}/bin/${tool}" "${LOCAL_BIN}/${tool}"
    chmod +x "${LOCAL_BIN}/${tool}"
  done
  ln -sf "${LOCAL_BIN}/ai" "${LOCAL_BIN}/brain"
  ln -sf "${LOCAL_BIN}/brain-capture" "${LOCAL_BIN}/q"
  ok "已安装 ai, brain, brain-remind, brain-sync, brain-capture, q, brain-proxy, brain-doctor"
fi

step "4. 合并 AGY settings.json (启用 usageIndicators: context, quota)"
AGY_SETTINGS="${HOME}/.gemini/antigravity-cli/settings.json"
if [ "${DRY_RUN}" -eq 1 ]; then
  info "[dry-run] 合并 configs/agy-settings.json -> ${AGY_SETTINGS}"
else
  mkdir -p "$(dirname "${AGY_SETTINGS}")"
  python3 - "${KIT_ROOT}/configs/agy-settings.json" "${AGY_SETTINGS}" <<'PYEOF'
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
        os.replace(dst_path, dst_path + ".bak")
        data = {}
if "$schema" not in data and "$schema" in template:
    data["$schema"] = template["$schema"]
ind = data.get("usageIndicators")
if not isinstance(ind, list):
    ind = []
for item in template.get("usageIndicators", ["context", "quota"]):
    if item not in ind:
        ind.append(item)
data["usageIndicators"] = ind
for k, v in template.items():
    if k not in data:
        data[k] = v
tmp = dst_path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.chmod(tmp, 0o600)
os.replace(tmp, dst_path)
PYEOF
  ok "已更新 ${AGY_SETTINGS}"
fi

step "5. 初始化私人大脑目录 (${BRAIN_DIR})"
if [ "${DRY_RUN}" -eq 1 ]; then
  info "[dry-run] 初始化 ${BRAIN_DIR} 模板"
else
  mkdir -p "${BRAIN_DIR}/inbox" "${BRAIN_DIR}/notes" "${BRAIN_DIR}/projects" "${BRAIN_DIR}/.agents/skills/personal-brain"
  for pair in \
    "templates/AGENTS.md:AGENTS.md" \
    "templates/reminders.json:reminders.json" \
    "templates/.gitignore:.gitignore" \
    "templates/.agents/hooks.json:.agents/hooks.json" \
    "templates/.agents/skills/personal-brain/SKILL.md:.agents/skills/personal-brain/SKILL.md"; do
    src_rel="${pair%%:*}"
    dst_rel="${pair#*:}"
    if [ ! -f "${BRAIN_DIR}/${dst_rel}" ]; then
      cp "${KIT_ROOT}/${src_rel}" "${BRAIN_DIR}/${dst_rel}"
    fi
  done
  for d in inbox notes projects; do
    if [ -z "$(ls -A "${BRAIN_DIR}/${d}" 2>/dev/null || true)" ]; then
      touch "${BRAIN_DIR}/${d}/.gitkeep"
    fi
  done
  if [ ! -d "${BRAIN_DIR}/.git" ]; then
    git -C "${BRAIN_DIR}" init -b main >/dev/null 2>&1 || git -C "${BRAIN_DIR}" init >/dev/null 2>&1
  fi
  ok "大脑工作区已就绪: ${BRAIN_DIR}"
fi

step "6. 配置 Shell 环境 (~/.bashrc / ~/.zshrc)"
update_rc() {
  local rc_file="$1"
  [ "${DRY_RUN}" -eq 1 ] && { info "[dry-run] 更新 ${rc_file}"; return 0; }
  touch "${rc_file}"
  python3 - "${rc_file}" "${KIT_ROOT}/configs/bashrc.snippet" "${BRAIN_DIR}" <<'PYEOF'
import sys
rc_path, snippet_path, brain_dir = sys.argv[1:4]
m_start = "# >>> mobile-agy-kit >>>"
m_end   = "# <<< mobile-agy-kit <<<"
with open(rc_path, "r", encoding="utf-8") as f:
    content = f.read()
with open(snippet_path, "r", encoding="utf-8") as f:
    snippet = f.read().replace("__BRAIN_DIR__", brain_dir).strip()
snippet += "\nalias brain-rc='ai --no-tmux --remote-control'"
block = f"{m_start}\n{snippet}\n{m_end}\n"
if m_start in content and m_end in content:
    before = content.split(m_start, 1)[0]
    after  = content.split(m_end, 1)[1].lstrip("\n")
    out = (before.rstrip("\n") + "\n\n" if before.strip() else "") + block + ("\n" + after if after else "")
else:
    out = (content.rstrip("\n") + "\n\n" if content.strip() else "") + block
with open(rc_path, "w", encoding="utf-8") as f:
    f.write(out)
PYEOF
  ok "已更新 ${rc_file}"
}

if [ "$(uname -s)" = "Darwin" ] || [ -f "${HOME}/.zshrc" ] || [[ "${SHELL:-}" == *zsh* ]]; then
  update_rc "${HOME}/.zshrc"
fi
if [ -f "${HOME}/.bashrc" ] || [[ "${SHELL:-}" == *bash* ]]; then
  update_rc "${HOME}/.bashrc"
fi

step "7. 检查 ED25519 SSH 密钥"
if [ "${DRY_RUN}" -eq 1 ]; then
  info "[dry-run] 检查/生成 ~/.ssh/id_ed25519"
else
  mkdir -p "${HOME}/.ssh"
  chmod 700 "${HOME}/.ssh"
  if [ ! -f "${HOME}/.ssh/id_ed25519" ]; then
    ssh-keygen -t ed25519 -N "" -C "pc-$(hostname -s 2>/dev/null || echo desktop)" -f "${HOME}/.ssh/id_ed25519" >/dev/null
    chmod 600 "${HOME}/.ssh/id_ed25519"
    ok "已生成全新 ED25519 SSH 密钥"
  else
    ok "保留已有 ~/.ssh/id_ed25519"
  fi
  printf '\n--- SSH 公钥 (~/.ssh/id_ed25519.pub) ---\n'
  cat "${HOME}/.ssh/id_ed25519.pub"
  printf -- '----------------------------------------\n\n'
fi

cat <<EOF
🎉 电脑端 mobile-agy-kit 配置完成！

下一步：
  1. 重新加载终端：source ~/.zshrc 或 source ~/.bashrc
  2. 关联与手机端相同的私有大脑仓库：
     brain-sync link git@github.com:<你的账号>/<私有大脑仓库>.git
  3. 常用命令：
     ai --no-tmux      # 桌面端直接启动（无需 tmux）
     brain-rc          # 启动并开启 --remote-control（手机浏览器远程操控）
     q "速记灵感"       # 1 秒速记到 inbox/YYYY-MM-DD.md
     brain-doctor      # 全链路自检
EOF
