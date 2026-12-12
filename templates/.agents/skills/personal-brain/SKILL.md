---
name: personal-brain
description: >-
  Manage the user's dual-device synced personal brain workspace (Android Termux + PC).
  Use this skill when the user asks to review or triage daily quick captures in inbox/,
  check/add/complete/undo recurring reminders via brain-remind, organize notes or projects,
  or sync the brain repository with brain-sync.
---

# Personal Brain Workflow

You are operating inside the user's personal knowledge & task repository (`~/brain`),
synced across Android Termux and desktop via Git.

## Workspace Layout

```text
~/brain/
├── inbox/YYYY-MM-DD.md    # 1-second quick captures from `q` / `brain-capture`
├── notes/                 # Evergreen Markdown notes organized by topic
├── projects/              # Active projects, plans, and logs
├── reminders.json         # Recurring & one-off reminders managed by `brain-remind`
├── AGENTS.md              # Workspace conventions
└── .agents/
    ├── hooks.json         # SessionStart hook injecting due/overdue reminders
    └── skills/personal-brain/SKILL.md
```

## Core Procedures

### 1. Opening Reminder Triage (SessionStart)
- When `SessionStart` injects overdue or upcoming reminders from `brain-remind`:
  1. Mention them briefly at the top of your first reply (1–3 concise lines, mobile-friendly).
  2. When the user says they finished an item (e.g., "信用卡还了" / "打卡完成"), run:
     ```bash
     brain-remind done <id>
     ```
  3. If they made a mistake, undo with:
     ```bash
     brain-remind undo <id>
     ```

### 2. Managing Reminders (`brain-remind`)
Always use the `brain-remind` CLI instead of hand-editing `reminders.json` so period keys and atomic writes stay consistent:

```bash
# List all reminders and status
brain-remind list

# Add reminders (daily / weekly / monthly / once)
brain-remind add "还信用卡" --schedule monthly --day 10 --lead 3 --notes "招行"
brain-remind add "周报复盘" --schedule weekly --weekday fri --lead 1
brain-remind add "喝水拉伸" --schedule daily
brain-remind add "续费域名" --schedule once --date 2027-01-15 --lead 7

# Check off (silence current cycle) / Undo / Remove
brain-remind done <id>
brain-remind undo <id>
brain-remind remove <id>
```

### 3. Processing Daily Inbox (`inbox/YYYY-MM-DD.md`)
When the user asks to organize or review their inbox:
1. Read recent files under `inbox/` (today and past 3–7 days).
2. Classify each entry into:
   - **Action / Reminder** -> add via `brain-remind add ...` or move to `projects/`.
   - **Knowledge / Idea** -> distill into a clean Markdown file under `notes/`.
   - **Reference / Archive** -> keep or mark processed (`- [x]`).
3. Keep responses compact on mobile screens: use concise bullet points and clear file links.

### 4. Dual-Device Git Sync Safety
- Normal launch (`ai` / `brain`) pulls before starting and auto-commits/pushes on exit.
- When asked to sync manually, run:
  ```bash
  brain-sync status
  brain-sync pull
  brain-sync push
  ```
- Never run destructive Git commands (`git reset --hard`, `git push --force`, `git clean -fd`) on the personal brain repository without explicit user confirmation.
