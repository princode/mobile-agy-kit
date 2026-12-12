#!/usr/bin/env bash
#
# End-to-end integration tests for mobile-agy-kit
#

set -euo pipefail

KIT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="$(mktemp -d)"
trap 'rm -rf "${TMP_BASE}"' EXIT

PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); printf '  [PASS] %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$*" >&2; }

assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [ "${expected}" = "${actual}" ]; then
    ok "${msg}"
  else
    fail "${msg} (expected='${expected}', actual='${actual}')"
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" msg="$3"
  if printf '%s' "${haystack}" | grep -Fq -- "${needle}"; then
    ok "${msg}"
  else
    fail "${msg} (missing '${needle}')"
  fi
}

echo "=== 1. Syntax & Static Checks ==="
for sh_file in \
  "${KIT_ROOT}/setup-termux.sh" \
  "${KIT_ROOT}/bin/ai" \
  "${KIT_ROOT}/bin/brain-sync" \
  "${KIT_ROOT}/bin/brain-capture" \
  "${KIT_ROOT}/bin/brain-proxy" \
  "${KIT_ROOT}/bin/brain-doctor" \
  "${KIT_ROOT}/pc/setup-pc.sh" \
  "${KIT_ROOT}"/shortcuts/*; do
  if bash -n "${sh_file}"; then
    ok "bash -n: ${sh_file#"${KIT_ROOT}/"}"
  else
    fail "bash -n failed: ${sh_file}"
  fi
done

if python3 -m py_compile "${KIT_ROOT}/bin/brain-remind"; then
  ok "py_compile: bin/brain-remind"
else
  fail "py_compile failed: bin/brain-remind"
fi

echo "=== 2. Config & Template Validation ==="
python3 - "${KIT_ROOT}" <<'PYEOF'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])

# Validate agy-settings.json
agy = json.loads((root / "configs/agy-settings.json").read_text(encoding="utf-8"))
assert agy["$schema"] == "https://antigravity.google/schemas/v1/settings.json"
assert agy["usageIndicators"] == ["context", "quota"]

# Validate hooks.json (strict SessionStart flat structure)
hooks = json.loads((root / "templates/.agents/hooks.json").read_text(encoding="utf-8"))
assert "personal-brain-remind" in hooks
ss = hooks["personal-brain-remind"]["SessionStart"]
assert isinstance(ss, list) and len(ss) == 1
assert ss[0]["type"] == "command"
assert "brain-remind hook" in ss[0]["command"]

# Validate SKILL.md frontmatter
skill = (root / "templates/.agents/skills/personal-brain/SKILL.md").read_text(encoding="utf-8")
assert skill.startswith("---\n")
assert "name: personal-brain" in skill
assert "description:" in skill

# Validate termux.properties extra-keys Java properties + JSON structure
lines = (root / "configs/termux.properties").read_text(encoding="utf-8").splitlines()
joined = []
capturing = False
for line in lines:
    if not capturing and line.startswith("extra-keys ="):
        capturing = True
        part = line.split("=", 1)[1].strip()
        if part.endswith("\\"):
            joined.append(part[:-1])
        else:
            joined.append(part)
            capturing = False
    elif capturing:
        part = line.strip()
        if part.endswith("\\"):
            joined.append(part[:-1])
        else:
            joined.append(part)
            capturing = False

extra_keys = json.loads("".join(joined))
assert isinstance(extra_keys, list) and len(extra_keys) == 2, f"Expected 2 rows, got {len(extra_keys)}"
row1 = {k["key"]: k for k in extra_keys[0] if isinstance(k, dict)}
assert row1["TAB"]["popup"]["macro"] == "SHIFT TAB"
assert row1["ESC"]["popup"]["macro"] == "CTRL c"
assert row1["CTRL"]["popup"]["macro"] == "CTRL o"
assert row1["ALT"]["popup"]["macro"] == "CTRL r"

# Validate tmux.conf
tmux_conf = (root / "configs/tmux.conf").read_text(encoding="utf-8")
assert "set -g mouse on" in tmux_conf
assert "set -g extended-keys on" in tmux_conf

# Validate pc/brain.ps1 key features
ps1 = (root / "pc/brain.ps1").read_text(encoding="utf-8")
assert "[switch]$RemoteControl" in ps1
assert "--remote-control" in ps1
assert "usageIndicators" in ps1
assert "brain-remind.cmd" in ps1

print("ALL_CONFIG_CHECKS_OK")
PYEOF
ok "All configs/templates/termux.properties/tmux.conf/pc/brain.ps1 validated"

echo "=== 3. Isolated setup-termux.sh Simulation (Mirror CN + Full-Upgrade Order + Merge + Idempotency) ==="
FAKE_HOME="${TMP_BASE}/home_termux"
FAKE_PREFIX="${TMP_BASE}/termux_prefix"
FAKE_APT_BIN="${TMP_BASE}/fake_apt_bin"
APT_LOG="${TMP_BASE}/apt.log"
mkdir -p "${FAKE_HOME}/.gemini/antigravity-cli" "${FAKE_PREFIX}/etc/apt/sources.list.d" "${FAKE_APT_BIN}"
printf 'deb https://packages-cf.termux.dev/apt/termux-main stable main\n' > "${FAKE_PREFIX}/etc/apt/sources.list"
printf '{"model": "gemini-pro", "customKey": true}\n' > "${FAKE_HOME}/.gemini/antigravity-cli/settings.json"

cat > "${FAKE_APT_BIN}/apt-get" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "${APT_LOG}"
EOF
chmod +x "${FAKE_APT_BIN}/apt-get"

# Run full setup-termux.sh (without --skip-upgrade) against mock apt-get
PATH="${FAKE_APT_BIN}:${PATH}" HOME="${FAKE_HOME}" PREFIX="${FAKE_PREFIX}" TERMUX_VERSION="0.118.1" MOBILE_AGY_TEST_MODE=1 \
  "${KIT_ROOT}/setup-termux.sh" --mirror cn --skip-agy --no-proxy >/dev/null

# Verify apt-get execution order: update -> full-upgrade -y -> install
APT_LINE1="$(sed -n '1p' "${APT_LOG}")"
APT_LINE2="$(sed -n '2p' "${APT_LOG}")"
APT_LINE3="$(sed -n '3p' "${APT_LOG}")"
assert_eq "update" "${APT_LINE1}" "setup-termux.sh runs apt-get update first"
assert_contains "${APT_LINE2}" "full-upgrade -y" "setup-termux.sh runs apt-get full-upgrade -y before installing packages"
assert_contains "${APT_LINE3}" "install -y" "setup-termux.sh installs packages only after full-upgrade"

# Verify piped execution (`curl ... | bash -s -- --mirror cn --dry-run`) works with unset BASH_SOURCE
PIPE_OUT="$(cat "${KIT_ROOT}/setup-termux.sh" | bash -s -- --mirror cn --dry-run)"
assert_contains "${PIPE_OUT}" "mirrors.tuna.tsinghua.edu.cn" "piped setup-termux.sh supports --mirror cn"
assert_contains "${PIPE_OUT}" "full-upgrade -y" "piped setup-termux.sh plans full-upgrade -y"

# Verify Tsinghua mirror written
assert_contains "$(cat "${FAKE_PREFIX}/etc/apt/sources.list")" "mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main" "Tsinghua mirror configured"

# Verify real tmux loads configs/tmux.conf cleanly with mouse on
if command -v tmux >/dev/null 2>&1; then
  TMUX_SOCK="mobile-agy-test-$$"
  if tmux -L "${TMUX_SOCK}" -f "${KIT_ROOT}/configs/tmux.conf" new-session -d -s verify "sleep 5"; then
    MOUSE_VAL="$(tmux -L "${TMUX_SOCK}" show-options -g -v mouse)"
    tmux -L "${TMUX_SOCK}" kill-server >/dev/null 2>&1 || true
    assert_eq "on" "${MOUSE_VAL}" "real tmux loads configs/tmux.conf with mouse=on"
  else
    fail "real tmux failed to load configs/tmux.conf"
  fi
fi

# Verify tools & symlinks installed
for bin_name in ai brain brain-remind brain-sync brain-capture q brain-proxy brain-doctor; do
  if [ -x "${FAKE_HOME}/.local/bin/${bin_name}" ]; then
    ok "Installed executable ~/.local/bin/${bin_name}"
  else
    fail "Missing executable ~/.local/bin/${bin_name}"
  fi
done

# Verify AGY settings.json merged without clobbering existing model/customKey
python3 - "${FAKE_HOME}/.gemini/antigravity-cli/settings.json" <<'PYEOF'
import json, sys
d = json.loads(open(sys.argv[1], encoding="utf-8").read())
assert d["model"] == "gemini-pro", "Lost existing user key!"
assert d["customKey"] is True, "Lost customKey!"
assert "context" in d["usageIndicators"] and "quota" in d["usageIndicators"]
PYEOF
ok "AGY settings.json safely merged existing user settings + usageIndicators"

# Verify SSH ED25519 key generated
[ -f "${FAKE_HOME}/.ssh/id_ed25519" ] && [ -f "${FAKE_HOME}/.ssh/id_ed25519.pub" ] \
  && ok "ED25519 SSH key pair generated" || fail "SSH key pair missing"

# Verify ~/.bashrc idempotency on second run
PATH="${FAKE_APT_BIN}:${PATH}" HOME="${FAKE_HOME}" PREFIX="${FAKE_PREFIX}" TERMUX_VERSION="0.118.1" MOBILE_AGY_TEST_MODE=1 \
  "${KIT_ROOT}/setup-termux.sh" --mirror cn --skip-upgrade --skip-agy --no-proxy >/dev/null
MARKER_COUNT="$(grep -c '# >>> mobile-agy-kit >>>' "${FAKE_HOME}/.bashrc")"
assert_eq "1" "${MARKER_COUNT}" "~/.bashrc update is idempotent across re-runs"

echo "=== 4. End-to-End q (brain-capture), brain-sync, brain-proxy, ai, brain-doctor ==="
export HOME="${FAKE_HOME}"
export PATH="${FAKE_HOME}/.local/bin:${PATH}"
export BRAIN_DIR="${FAKE_HOME}/brain"
git -C "${BRAIN_DIR}" config user.name "Test User"
git -C "${BRAIN_DIR}" config user.email "test@example.com"

# Test q / brain-capture
BRAIN_CAPTURE_DATE="2026-12-12" q "测试灵感速记" >/dev/null
BRAIN_CAPTURE_DATE="2026-12-12" q -t idea,mobile --todo "买充电宝" >/dev/null
printf '来自管道的笔记\n' | BRAIN_CAPTURE_DATE="2026-12-12" q >/dev/null
INBOX_CONTENT="$(cat "${BRAIN_DIR}/inbox/2026-12-12.md")"
assert_contains "${INBOX_CONTENT}" "# 2026-12-12 灵感收件箱" "q created daily heading"
assert_contains "${INBOX_CONTENT}" "测试灵感速记" "q appended plain capture"
assert_contains "${INBOX_CONTENT}" "- [ ] [" "q appended todo checkbox"
assert_contains "${INBOX_CONTENT}" "#idea #mobile 买充电宝" "q appended tags"
assert_contains "${INBOX_CONTENT}" "来自管道的笔记" "q captured from stdin pipe"

# Test brain-sync with local bare remote + simulated first-time SSH stderr warning
BARE_REMOTE="${TMP_BASE}/brain-remote.git"
git init --bare -b main "${BARE_REMOTE}" >/dev/null 2>&1
REAL_GIT="$(command -v git)"
WARN_GIT_BIN="${TMP_BASE}/warn_git_bin"
mkdir -p "${WARN_GIT_BIN}"
cat > "${WARN_GIT_BIN}/git" <<EOF
#!/usr/bin/env bash
for arg in "\$@"; do
  if [ "\${arg}" = "ls-remote" ]; then
    echo "Warning: Permanently added 'github.com' (ED25519) to the list of known hosts." >&2
    break
  fi
done
exec "${REAL_GIT}" "\$@"
EOF
chmod +x "${WARN_GIT_BIN}/git"
LINK_OUT="$(PATH="${WARN_GIT_BIN}:${PATH}" brain-sync link "${BARE_REMOTE}")"
assert_contains "${LINK_OUT}" "检测到远端为空仓库，执行首次推送" "brain-sync link ignores SSH stderr warning on empty remote"
git --git-dir="${BARE_REMOTE}" show-ref --verify --quiet refs/heads/main \
  && ok "brain-sync link initialized & pushed main to empty bare remote" \
  || fail "brain-sync link did not push main to bare remote"

# Second device clones, commits, and pushes
PC_CLONE="${TMP_BASE}/pc-brain"
git clone "${BARE_REMOTE}" "${PC_CLONE}" >/dev/null 2>&1
git -C "${PC_CLONE}" config user.name "PC User"
git -C "${PC_CLONE}" config user.email "pc@example.com"
printf 'PC note\n' > "${PC_CLONE}/notes/from-pc.md"
git -C "${PC_CLONE}" add -A
git -C "${PC_CLONE}" commit -m "pc: add note" --quiet
git -C "${PC_CLONE}" push origin main --quiet

# Leave uncommitted local file on phone and verify pull --rebase --autostash succeeds
printf 'Phone dirty draft\n' > "${BRAIN_DIR}/notes/phone-draft.md"
brain-sync pull >/dev/null
[ -f "${BRAIN_DIR}/notes/from-pc.md" ] && [ -f "${BRAIN_DIR}/notes/phone-draft.md" ] \
  && ok "brain-sync pull --rebase --autostash preserved dirty draft & pulled PC note" \
  || fail "brain-sync pull failed"

brain-sync push -m "phone: sync draft" >/dev/null
git -C "${PC_CLONE}" pull --quiet
[ -f "${PC_CLONE}/notes/phone-draft.md" ] \
  && ok "brain-sync push delivered phone draft to remote/PC" \
  || fail "brain-sync push failed"

# Test brain-proxy set / status / env / off
brain-proxy set 7890 >/dev/null
assert_contains "$(brain-proxy env)" 'export https_proxy="http://127.0.0.1:7890"' "brain-proxy set 7890 saved proxy.env"
brain-proxy off >/dev/null
assert_contains "$(brain-proxy env)" "unset http_proxy" "brain-proxy off cleared proxy.env"

# Test ai launcher with mock agy, mock wake-lock, narrow screen vs wide screen, and post-exit auto-push
MOCK_BIN="${TMP_BASE}/mock_bin"
mkdir -p "${MOCK_BIN}"
MOCK_LOG="${TMP_BASE}/mock.log"

cat > "${MOCK_BIN}/agy" <<EOF
#!/usr/bin/env bash
echo "AGY_ARGS=\$*" >> "${MOCK_LOG}"
echo "AGY_CLI_HIDE_LOGO=\${AGY_CLI_HIDE_LOGO:-UNSET}" >> "${MOCK_LOG}"
printf 'created inside agy\n' > "${BRAIN_DIR}/notes/agy-session.md"
EOF
cat > "${MOCK_BIN}/termux-wake-lock" <<EOF
#!/usr/bin/env bash
echo "WAKE_LOCK" >> "${MOCK_LOG}"
EOF
cat > "${MOCK_BIN}/termux-wake-unlock" <<EOF
#!/usr/bin/env bash
echo "WAKE_UNLOCK" >> "${MOCK_LOG}"
EOF
cat > "${MOCK_BIN}/ttyd" <<EOF
#!/usr/bin/env bash
echo "TTYD_ARGS=\$*" >> "${MOCK_LOG}"
EOF
chmod +x "${MOCK_BIN}"/*

# Narrow screen (<65 cols) should auto-set AGY_CLI_HIDE_LOGO=1
: > "${MOCK_LOG}"
PATH="${MOCK_BIN}:${PATH}" COLUMNS=50 ai --no-tmux -p "test" >/dev/null
MOCK_OUT="$(cat "${MOCK_LOG}")"
assert_contains "${MOCK_OUT}" "AGY_CLI_HIDE_LOGO=1" "ai narrow screen (<65 cols) auto-enabled AGY_CLI_HIDE_LOGO=1"
assert_contains "${MOCK_OUT}" "WAKE_LOCK" "ai acquired termux-wake-lock"
assert_contains "${MOCK_OUT}" "WAKE_UNLOCK" "ai released termux-wake-unlock on exit"

# Post-exit auto-push delivered notes/agy-session.md to remote
git -C "${PC_CLONE}" pull --quiet
[ -f "${PC_CLONE}/notes/agy-session.md" ] \
  && ok "ai auto-committed and pushed session changes on exit" \
  || fail "ai auto-push on exit failed"

# Wide screen (>=65 cols) should NOT force AGY_CLI_HIDE_LOGO=1
: > "${MOCK_LOG}"
PATH="${MOCK_BIN}:${PATH}" COLUMNS=100 ai --no-tmux --no-sync -p "wide" >/dev/null
assert_contains "$(cat "${MOCK_LOG}")" "AGY_CLI_HIDE_LOGO=UNSET" "ai wide screen did not force AGY_CLI_HIDE_LOGO"

# --web mode must bind strictly to 127.0.0.1:7681 with -W writable flag
: > "${MOCK_LOG}"
PATH="${MOCK_BIN}:${PATH}" ai --web --no-open >/dev/null
assert_contains "$(cat "${MOCK_LOG}")" "TTYD_ARGS=-i 127.0.0.1 -p 7681 -W" "ai --web binds strictly to 127.0.0.1:7681 with -W"

# Test brain-doctor --offline passes with 0 failures
if PATH="${MOCK_BIN}:${PATH}" TERMUX_VERSION="0.118.1" brain-doctor --offline >/dev/null; then
  ok "brain-doctor --offline exited 0 (0 failures)"
else
  fail "brain-doctor --offline reported failure"
fi

echo "=== 5. Isolated pc/setup-pc.sh Simulation ==="
FAKE_PC_HOME="${TMP_BASE}/home_pc"
mkdir -p "${FAKE_PC_HOME}"
HOME="${FAKE_PC_HOME}" SHELL="/bin/bash" "${KIT_ROOT}/pc/setup-pc.sh" --skip-agy >/dev/null
[ -x "${FAKE_PC_HOME}/.local/bin/ai" ] && [ -x "${FAKE_PC_HOME}/.local/bin/brain-remind" ] \
  && ok "pc/setup-pc.sh installed tools cleanly" || fail "pc/setup-pc.sh failed"
assert_contains "$(cat "${FAKE_PC_HOME}/.bashrc")" "alias brain-rc='ai --no-tmux --remote-control'" "pc/setup-pc.sh configured brain-rc alias"

echo ""
echo "Integration summary: PASS=${PASS}, FAIL=${FAIL}"
[ "${FAIL}" -eq 0 ]
