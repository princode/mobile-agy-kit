# Personal Brain Workspace (`~/brain`)

本仓库是跨手机（Android Termux）与电脑（Windows / macOS / Linux）双端同步的私人大脑工作区。

## 目录约定
- `inbox/YYYY-MM-DD.md`：通过 `q` / `brain-capture` 1 秒速记写入的每日灵感收件箱
- `notes/`：沉淀后的长期笔记（Markdown）
- `projects/`：进行中的项目资料与行动计划
- `reminders.json`：由 `brain-remind` 管理的周期/单次提醒与打卡状态（双端共享）

## 协作准则
1. 回复尽量精炼，兼容手机窄屏阅读，避免无意义的超长表格。
2. 操作提醒请优先调用 `brain-remind`（`list` / `add` / `done` / `undo` / `remove`），避免直接手改 `reminders.json`。
3. 如 `SessionStart` Hook 注入了超期或临近到期提醒，在首轮回复顶部简短提示用户。
4. 禁止在未经用户明确同意时执行破坏性 Git 操作（如 `reset --hard`、`push --force`）。
