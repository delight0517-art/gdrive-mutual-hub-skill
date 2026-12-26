# gdrive-mutual-hub

**Ultra-low-token AI agent skill** to make two Google Drive accounts mutually read/write shared — both existing items and all future files — in **one command**.

Designed for **Atlas**, **Antigravity**, and **Claude Code** using the `gdrive` CLI.

---

## Why This Exists (Token Savings)

Sharing 200+ root items and reorganizing two Drives via interactive LLM turns normally burns:
- 40+ LLM turns & 200+ tool calls
- Huge JSON dumps inside context windows
- Repeated `RATE_LIMIT_EXCEEDED` retries

This skill moves all looping, auditing, exponential backoff, folder moves, and verification into a **single deterministic script** that prints **1–2 compact summary lines** (~250 tokens for `SKILL.md` + ~40 tokens of script output).

## How It Works

Google Drive does **not** allow sharing `My Drive` (`root`) itself. Instead, `SetupHub`:
1. Creates one shared hub folder per account (`00_Shared_<account>`).
2. Shares each hub folder with the other account as `writer` (`--notify=false`).
3. Moves every non-hub, non-shortcut root item into its account's hub folder (preserving Drive IDs and existing direct permissions).
4. Places a cross-account shortcut in each account's root.

Any new file or folder placed inside either `00_Shared_*` folder automatically inherits read/write permission for both accounts forever — no cron jobs needed.

## Usage

### Windows (PowerShell)
```powershell
$s = "$env:USERPROFILE\.gemini\config\skills\gdrive-mutual-hub\scripts\sync_mutual_hub.ps1"

# Preview without mutating
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "account-a@gmail.com" -AccountB "account-b@gmail.com" -Mode SetupHub -DryRun

# Full setup (create hubs, share writer, move root items, add cross shortcuts)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "account-a@gmail.com" -AccountB "account-b@gmail.com" -Mode SetupHub

# Share root items in-place only (no moves)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "account-a@gmail.com" -AccountB "account-b@gmail.com" -Mode ShareAll

# Compact status check
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "account-a@gmail.com" -AccountB "account-b@gmail.com" -Mode Verify
```

### macOS / Linux (Bash, requires `jq`)
```bash
S="$HOME/.gemini/config/skills/gdrive-mutual-hub/scripts/sync_mutual_hub.sh"
chmod +x "$S"

"$S" --a "account-a@gmail.com" --b "account-b@gmail.com" --mode setup-hub --dry-run
"$S" --a "account-a@gmail.com" --b "account-b@gmail.com" --mode setup-hub
"$S" --a "account-a@gmail.com" --b "account-b@gmail.com" --mode share-all
"$S" --a "account-a@gmail.com" --b "account-b@gmail.com" --mode verify
```

## Notes & Safety
- All share calls use `--notify=false` to avoid email spam.
- Moving items from `My Drive` (root) into a shared hub folder preserves each file's Drive ID and direct sharing permissions.
- Third-party apps (e.g., AI Studio or backup tools) that create new folders directly at `root` later can be moved into `00_Shared_*` (or re-run `-Mode SetupHub`, which is idempotent).
- **Security:** Be aware that sharing everything includes any sensitive folders at root (e.g., password manager backups). Use `-DryRun` first.

## License
MIT
