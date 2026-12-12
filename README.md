# mobile-agy-kit

> **Android Termux 原生 Antigravity CLI (`agy`) + 双端同步私人大脑套件**
>
> 零虚拟机、零 proot、零 Root，直接在 Android Termux 上运行 Google 官方原生 `android_arm64` Bionic 构建的 `agy`，并搭配周期提醒小闹表、1 秒灵感速记、触屏快捷键优化、本机 Web 终端中文输入法兜底，以及 Windows / macOS / Linux 电脑端 Git 双端无缝同步。

---

## 一行命令安装（全新空白 Termux 一次跑通）

> **前提**：请使用 [F-Droid](https://f-droid.org/packages/com.termux/) 或 [GitHub Releases](https://github.com/termux/termux-app/releases) 安装最新版 Termux（不要用 Google Play 旧版）。

### 国内网络 / 全新空白 Termux（推荐）

使用 **jsDelivr CDN 拉取引导脚本 + `--mirror cn` 自动切换清华 TUNA 镜像 + 先全量升级基础库防 libcurl/OpenSSL 符号报错 + 自动探测本地 Clash/v2rayNG 代理端口**：

```bash
curl -fsSL https://cdn.jsdelivr.net/gh/princode/mobile-agy-kit@main/setup-termux.sh | bash -s -- --mirror cn
```

### 海外网络 / 已开系统 VPN (TUN 模式)

直接从 GitHub Raw 拉取（如需国内加速 Termux 软件包，同样可加 `-s -- --mirror cn`）：

```bash
curl -fsSL https://raw.githubusercontent.com/princode/mobile-agy-kit/main/setup-termux.sh | bash
```

> 安装完成后按屏幕提示：
> 1. `source ~/.bashrc`
> 2. 将自动生成并打印的 **ED25519 SSH 公钥** 添加到 [GitHub SSH Keys](https://github.com/settings/keys)
> 3. 关联你的私有大脑仓库：`brain-sync link git@github.com:<你的账号>/<私有大脑仓库>.git`
> 4. 运行 `brain-doctor` 自检，然后输入 `ai`（或 `brain`）即可开聊！

---

## 核心功能一览

### 1. `setup-termux.sh` — 面向空白 Termux 的零踩坑引导器
- **镜像优先**：支持 `--mirror cn` 一键切换清华大学 TUNA 镜像源（`mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main`），同时更新 `chosen_mirrors`。
- **先全量升级防崩**：先执行非交互 `apt-get update && apt-get full-upgrade -y`，彻底规避全新 Termux 装包后常见的 `libcurl` / `OpenSSL` 符号不匹配报错。
- **代理自动探测**：自动扫描本机 `127.0.0.1` 常见代理端口（`7890` / `7897` / `10809` / `2080` / `10808` / `7891` 等）并校验 HTTP/SOCKS5 连通性，直连/TUN 模式零干扰。
- **官方原生 `android_arm64`**：通过官方 `antigravity.google/cli/install.sh`（及 `android_arm64.json` manifest + SHA-512 校验兜底）安装原生 Bionic 版 `agy`。
- **完整初始化**：幂等写入 `~/.bashrc`、部署手机专属配置、初始化 `~/brain` 脚手架、自动生成并打印 ED25519 SSH 公钥。

### 2. 移动端核心工具（安装到 `~/.local/bin`）

| 命令 | 别名 | 说明 |
| --- | --- | --- |
| `ai` | `brain` | 主入口：启动前 15s 限时 `git pull --rebase --autostash` → 顶部展示小闹表 → 窄屏 (<65 列) 自动 `AGY_CLI_HIDE_LOGO=1` → 自动套移动端 `tmux` (`mouse on`) + `termux-wake-lock` 防杀后台 → 退出自动提交推送 |
| `ai --web` | `brain --web` | 启动仅监听本机 **`127.0.0.1:7681`** 的 `ttyd` Web 终端（手机浏览器打开，彻底解决部分 Android 中文输入法候选词吞字/乱序问题） |
| `brain-remind` | `br` | 纯 Python 3 标准库实现的 `monthly` / `weekly` / `daily` / `once` 周期提醒引擎：超期红底高亮、打卡静音 (`done` / `undo` / `add` / `list` / `banner` / `remove`)、内置 Antigravity `SessionStart` Hook |
| `brain-sync` | `bs` | 双端 Git 同步工具：`pull` / `push` / `status` / `link`（15s 限时、离线安全保留提交、冲突自动回滚 rebase） |
| `q` | `brain-capture` | 1 秒灵感速记到 `~/brain/inbox/YYYY-MM-DD.md`（支持 `-t 标签`、`--todo`、管道输入、`-l` 查看今日速记、`--push` 立即推送） |
| `brain-proxy` | — | 本地代理管理：`auto` 自动探测、`set <url\|port>` 手动设置、`off` 关闭、`test` 测速 `antigravity.google` / `github.com` / 清华源 |
| `brain-doctor` | `bd` | 全链路健康自检（系统环境、工具链、`agy`、`settings.json`、`tmux.conf`、`termux.properties`、Hooks/Skill、SSH 密钥、网络通道） |

### 3. 周期提醒小闹表 (`brain-remind`) 与 AI 联动

```bash
# 添加 4 种周期提醒
brain-remind add "还信用卡账单" --schedule monthly --day 10 --lead 3 --notes "招行+建行"
brain-remind add "周报与 inbox 复盘" --schedule weekly --weekday fri --lead 1
brain-remind add "晚间拉伸 10 分钟" --schedule daily
brain-remind add "续费个人域名" --schedule once --date 2027-01-15 --lead 7

# 查看清单与顶部窄屏小闹表
brain-remind list
brain-remind banner

# 打卡静音当前周期 / 撤销误打卡
brain-remind done <id或序号>
brain-remind undo <id或序号>
```

配套已预置到 `~/brain/.agents/`：
- [`.agents/hooks.json`](templates/.agents/hooks.json)：Antigravity `SessionStart` Hook，开聊自动向模型注入超期/临期提醒（全部打卡后返回 `{}` 零打扰）。
- [`.agents/skills/personal-brain/SKILL.md`](templates/.agents/skills/personal-brain/SKILL.md)：教会 `agy` 整理 `inbox/`、操作 `brain-remind` 与安全同步。

### 4. 手机专属触屏优化配置

#### 双行触屏快捷栏 (`~/.termux/termux.properties`)

| 按键 | 点按 | 上滑手势（Popup Macro） | 用途 |
| --- | --- | --- | --- |
| `ESC` | Esc | `^C` (`Ctrl+C`) | 中断 Agent 当前输出 |
| `TAB` | Tab 补全 | `MODE` (`Shift+Tab`) | 一键切换执行模式 (`default` / `accept-edits` / `plan`) |
| `CTRL` | Ctrl 修饰 | `TOOL` (`Ctrl+O`) | 展开 / 折叠工具调用与思考详情 |
| `ALT` | Alt 修饰 | `REV` (`Ctrl+R`) | 打开产物审阅面板 |
| `ENTER` | 回车发送 | `NL` (`Ctrl+J`) | 输入框内换行不发送 |
| `KEYBOARD` | 收放键盘 | `^D` (`Ctrl+D`) | 退出 CLI 会话 |
| `PASTE` | 粘贴剪贴板 | `^L` (`Ctrl+L`) | 刷新清屏 |

#### 其他手机端优化
- **`~/.tmux.conf`**：开启 `mouse on` 触屏滑屏、50,000 行历史、`extended-keys on` 透传 `Shift+Tab`、10ms `escape-time`、移动端极简底栏。
- **`~/.gemini/antigravity-cli/settings.json`**：自动合并启用 `"usageIndicators": ["context", "quota"]`（实时显示上下文占用与模型配额），保留用户原有配置。
- **Termux:Widget (`~/.shortcuts/`)**：预置 `AI-Brain`、`AI-Web-Terminal`、`Quick-Capture`、`Brain-Remind`、`Brain-Sync` 5 个桌面一键快捷方式（配合 F-Droid 安装 `Termux:Widget` 使用）。

---

## 电脑端双端配套（共享同一份 `~/brain`）

### Windows (PowerShell)

```powershell
git clone https://github.com/princode/mobile-agy-kit.git
cd mobile-agy-kit

# 一次初始化（安装 brain-remind.cmd、写入 PATH、合并 AGY usageIndicators、写入 PowerShell 快捷命令）
.\pc\brain.ps1 -Install

# 日常使用
.\pc\brain.ps1                  # 自动拉取 -> 小闹表 -> 启动 agy -> 退出自动推送
.\pc\brain.ps1 -RemoteControl   # 开启 --remote-control（手机浏览器打开 antigravity.google.com 远程控制电脑）
.\pc\brain.ps1 -Capture "灵感"   # 1 秒速记到 inbox/YYYY-MM-DD.md 并推送
```

### macOS / Linux

```bash
git clone https://github.com/princode/mobile-agy-kit.git
cd mobile-agy-kit
./pc/setup-pc.sh

# 关联与手机相同的私有大脑仓库
brain-sync link git@github.com:<你的账号>/<私有大脑仓库>.git

# 日常使用
ai --no-tmux       # 电脑端直接启动
brain-rc           # 启动并开启 --remote-control 远程控制
q "突然想到的点子"  # 1 秒速记
```

---

## 仓库目录结构

```text
mobile-agy-kit/
├── setup-termux.sh                  # Android Termux 一键引导安装脚本
├── bin/
│   ├── ai                           # 主启动器（别名 brain）
│   ├── brain-remind                 # 纯 Python 标准库周期提醒引擎
│   ├── brain-sync                   # Git 双端同步 (pull/push/status/link)
│   ├── brain-capture                # 1 秒灵感速记（别名 q）
│   ├── brain-proxy                  # 本地代理探测/管理/测速
│   └── brain-doctor                 # 全链路环境自检
├── configs/
│   ├── termux.properties            # 双行触屏快捷键配置
│   ├── tmux.conf                    # 移动端 tmux 配置
│   ├── agy-settings.json            # AGY settings.json (usageIndicators)
│   └── bashrc.snippet               # ~/.bashrc 幂等配置段
├── templates/                       # ~/brain 私人大脑初始化模板
│   ├── AGENTS.md
│   ├── reminders.json
│   ├── .gitignore
│   └── .agents/
│       ├── hooks.json               # SessionStart Hook
│       └── skills/personal-brain/SKILL.md
├── shortcuts/                       # Termux:Widget 桌面快捷方式
├── pc/
│   ├── brain.ps1                    # Windows PowerShell 配套（支持 -RemoteControl）
│   └── setup-pc.sh                  # macOS / Linux 一键配套脚本
└── tests/                           # 单元测试与端到端集成测试
```

---

## 常见问题排查

1. **全新 Termux 出现 `libcurl` / `OpenSSL` 符号报错？**
   直接运行 `setup-termux.sh`（默认第一步先执行 `apt-get update && apt-get full-upgrade -y`）即可修复。
2. **手机输入中文时终端偶发吞字或光标错位？**
   运行 `ai --web`（或点击桌面 `AI-Web-Terminal` 快捷方式），在手机 Chrome/Edge 打开 `http://127.0.0.1:7681`，即可使用原生浏览器输入框完美输入中文，且仅绑定本机回环地址确保安全。
3. **国内安装 `agy` 超时？**
   打开 Clash / v2rayNG / NekoBox 后执行：
   ```bash
   eval "$(brain-proxy auto --export)"
   brain-proxy test
   curl -fsSL https://antigravity.google/cli/install.sh | bash
   ```
4. **验证整套环境是否健康？**
   随时运行 `brain-doctor` 查看逐项诊断结果。

---

## 运行自动化测试

```bash
./tests/run_tests.sh
```

## License

MIT
