---
name: gdrive-mutual-hub
description: Make two Google Drive accounts mutually read/write shared (existing + future items) in 1 command with near-zero LLM tokens. Uses gdrive CLI + scripts/sync_mutual_hub.ps1 (Windows) or .sh (macOS/Linux).
---
# gdrive-mutual-hub (Ultra-Low-Token Two-Account Sync)

Google Drive cannot share `My Drive` (`root`) itself. Instead, create one hub folder per account (`00_Shared_<name>`), share each as `writer`, move root items inside (IDs & direct perms preserved), and place a cross-account shortcut in each root. New files inside either hub auto-inherit `writer` forever.

## Rules (token savers)
1. **Never** loop `gdrive` calls one-by-one from the LLM. Run the script once.
2. **Never** dump full JSON listings into context; the script emits a compact summary only.
3. Always pass `--notify=false` on share calls and retry `RATE_LIMIT_EXCEEDED` with backoff (built into the script).
4. Run `-DryRun` (or `--dry-run`) first when auditing an unfamiliar account pair.

## Commands
Windows (PowerShell):
```powershell
$s = "$env:USERPROFILE\.gemini\config\skills\gdrive-mutual-hub\scripts\sync_mutual_hub.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "a@gmail.com" -AccountB "b@gmail.com" -Mode SetupHub   # Share + move into hubs + cross shortcuts
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "a@gmail.com" -AccountB "b@gmail.com" -Mode ShareAll   # Share root items in-place only (no moves)
powershell -NoProfile -ExecutionPolicy Bypass -File $s -AccountA "a@gmail.com" -AccountB "b@gmail.com" -Mode Verify     # Compact root & hub count check
```
Add `-DryRun` to preview without mutating. Add `-Prefix "00_Shared_"` to customize hub folder names.

macOS / Linux (Bash, requires `jq`):
```bash
S="$HOME/.gemini/config/skills/gdrive-mutual-hub/scripts/sync_mutual_hub.sh"
"$S" --a "a@gmail.com" --b "b@gmail.com" --mode setup-hub   # or share-all | verify | add --dry-run
```
