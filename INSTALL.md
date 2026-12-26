# Install

## Prerequisites
- `gdrive` CLI authenticated for both Google Drive accounts (`AGY_ACCOUNT` env var switching, e.g., Antigravity `gdrive` plugin).
- Windows PowerShell 5.1+ (for `.ps1`) or Bash + `jq` (for `.sh`).

## Antigravity / Atlas
Copy this folder into your skills directory:

**Windows (PowerShell):**
```powershell
git clone https://github.com/delight0517-art/gdrive-mutual-hub-skill.git "$env:USERPROFILE\.gemini\config\skills\gdrive-mutual-hub"
```

**macOS / Linux:**
```bash
git clone https://github.com/delight0517-art/gdrive-mutual-hub-skill.git "$HOME/.gemini/config/skills/gdrive-mutual-hub"
chmod +x "$HOME/.gemini/config/skills/gdrive-mutual-hub/scripts/sync_mutual_hub.sh"
```

## Claude Code
```bash
git clone https://github.com/delight0517-art/gdrive-mutual-hub-skill.git "$HOME/.claude/skills/gdrive-mutual-hub"
```
