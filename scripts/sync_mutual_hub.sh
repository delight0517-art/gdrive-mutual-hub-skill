#!/usr/bin/env bash
# Ultra-low-token bidirectional Google Drive sharing & shared-hub setup via `gdrive` CLI.
# Requires: gdrive CLI, jq
set -uo pipefail

ACCOUNT_A=""
ACCOUNT_B=""
MODE="setup-hub"
PREFIX="00_Shared_"
DELAY_SEC="0.3"
MAX_RETRIES=4
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --a) ACCOUNT_A="$2"; shift 2 ;;
    --b) ACCOUNT_B="$2"; shift 2 ;;
    --mode) MODE="$2"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    --delay) DELAY_SEC="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    *) echo "Unknown flag: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$ACCOUNT_A" && -n "$ACCOUNT_B" ]] || { echo "Usage: $0 --a A@gmail.com --b B@gmail.com [--mode setup-hub|share-all|verify] [--prefix 00_Shared_] [--dry-run]" >&2; exit 2; }
command -v gdrive >/dev/null || { echo "gdrive CLI not found" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq not found" >&2; exit 1; }

retry_gdrive() {
  local acct="$1"; shift
  local attempt out rc
  for ((attempt=1; attempt<=MAX_RETRIES; attempt++)); do
    out="$(AGY_ACCOUNT="$acct" gdrive "$@" 2>&1)"
    rc=$?
    if [[ $rc -eq 0 ]]; then printf '%s' "$out"; return 0; fi
    if [[ "$out" =~ rateLimitExceeded|Quota\ exceeded|RATE_LIMIT_EXCEEDED ]]; then
      sleep $((5 * attempt))
      continue
    fi
    printf '%s' "$out" >&2
    return $rc
  done
  echo "rate_limit_exhausted" >&2
  return 1
}

local_part() {
  local e="${1%%@*}"
  echo "${e//[^A-Za-z0-9._-]/_}"
}

ensure_share_writer() {
  local owner="$1" target="$2" fid="$3" perms role
  perms="$(retry_gdrive "$owner" readonly permissions "$fid" --json 2>/dev/null || echo '[]')"
  role="$(printf '%s' "$perms" | jq -r --arg e "$target" '.[] | select(.emailAddress==$e) | .role' | head -n1)"
  if [[ "$role" == "writer" || "$role" == "owner" ]]; then echo "skip"; return 0; fi
  if [[ $DRY_RUN -eq 1 ]]; then echo "would_share"; return 0; fi
  if retry_gdrive "$owner" mutate share "$fid" --email "$target" --role writer --notify=false >/dev/null; then
    echo "ok"
  else
    echo "fail"
  fi
}

ensure_hub() {
  local owner="$1" name="$2" root_json="$3" found out
  found="$(printf '%s' "$root_json" | jq -r --arg n "$name" '.[] | select(.mimeType=="application/vnd.google-apps.folder" and .name==$n) | .id' | head -n1)"
  if [[ -n "$found" ]]; then echo "$found"; return 0; fi
  if [[ $DRY_RUN -eq 1 ]]; then echo "DRYRUN_HUB_ID"; return 0; fi
  out="$(retry_gdrive "$owner" mutate mkdir "$name")" || return 1
  echo "$out" | sed -n 's/.*ID:[[:space:]]*\([A-Za-z0-9_-]*\).*/\1/p' | head -n1
}

HUB_NAME_A="${PREFIX}$(local_part "$ACCOUNT_A")"
HUB_NAME_B="${PREFIX}$(local_part "$ACCOUNT_B")"
ROOT_A="$(retry_gdrive "$ACCOUNT_A" readonly ls root --max 0 --json)"
ROOT_B="$(retry_gdrive "$ACCOUNT_B" readonly ls root --max 0 --json)"

if [[ "$MODE" == "verify" ]]; then
  HA="$(printf '%s' "$ROOT_A" | jq -r --arg n "$HUB_NAME_A" '.[] | select(.mimeType=="application/vnd.google-apps.folder" and .name==$n) | .id' | head -n1)"
  HB="$(printf '%s' "$ROOT_B" | jq -r --arg n "$HUB_NAME_B" '.[] | select(.mimeType=="application/vnd.google-apps.folder" and .name==$n) | .id' | head -n1)"
  echo "A($ACCOUNT_A): root=$(printf '%s' "$ROOT_A" | jq 'length') hub=${HA:-none}"
  echo "B($ACCOUNT_B): root=$(printf '%s' "$ROOT_B" | jq 'length') hub=${HB:-none}"
  exit 0
fi

if [[ "$MODE" == "share-all" ]]; then
  for pair in "A" "B"; do
    if [[ "$pair" == "A" ]]; then OWNER="$ACCOUNT_A"; TARGET="$ACCOUNT_B"; RJSON="$ROOT_A"; else OWNER="$ACCOUNT_B"; TARGET="$ACCOUNT_A"; RJSON="$ROOT_B"; fi
    OK=0; SKIP=0; FAIL=0; TOTAL=0
    while IFS= read -r fid; do
      [[ -z "$fid" ]] && continue
      TOTAL=$((TOTAL+1))
      res="$(ensure_share_writer "$OWNER" "$TARGET" "$fid")"
      case "$res" in ok|would_share) OK=$((OK+1));; skip) SKIP=$((SKIP+1));; *) FAIL=$((FAIL+1));; esac
      [[ $DRY_RUN -eq 0 ]] && sleep "$DELAY_SEC"
    done < <(printf '%s' "$RJSON" | jq -r '.[].id')
    echo "SHARE ${OWNER}->${TARGET}: total=$TOTAL shared=$OK skip=$SKIP fail=$FAIL dryRun=$DRY_RUN"
  done
  exit 0
fi

HUB_ID_A="$(ensure_hub "$ACCOUNT_A" "$HUB_NAME_A" "$ROOT_A")"
HUB_ID_B="$(ensure_hub "$ACCOUNT_B" "$HUB_NAME_B" "$ROOT_B")"
SHARE_A="$([[ $DRY_RUN -eq 1 && "$HUB_ID_A" == "DRYRUN_HUB_ID" ]] && echo would_share || ensure_share_writer "$ACCOUNT_A" "$ACCOUNT_B" "$HUB_ID_A")"
SHARE_B="$([[ $DRY_RUN -eq 1 && "$HUB_ID_B" == "DRYRUN_HUB_ID" ]] && echo would_share || ensure_share_writer "$ACCOUNT_B" "$ACCOUNT_A" "$HUB_ID_B")"

for pair in "A" "B"; do
  if [[ "$pair" == "A" ]]; then
    OWNER="$ACCOUNT_A"; HNAME="$HUB_NAME_A"; HID="$HUB_ID_A"; OHID="$HUB_ID_B"; RJSON="$ROOT_A"; HSHARE="$SHARE_A"
  else
    OWNER="$ACCOUNT_B"; HNAME="$HUB_NAME_B"; HID="$HUB_ID_B"; OHID="$HUB_ID_A"; RJSON="$ROOT_B"; HSHARE="$SHARE_B"
  fi
  MOVED=0; FAIL=0; TOTAL=0
  while IFS= read -r fid; do
    [[ -z "$fid" ]] && continue
    TOTAL=$((TOTAL+1))
    if [[ $DRY_RUN -eq 1 ]]; then MOVED=$((MOVED+1)); continue; fi
    if retry_gdrive "$OWNER" mutate mv "$fid" "$HID" >/dev/null; then MOVED=$((MOVED+1)); else FAIL=$((FAIL+1)); fi
    sleep "$DELAY_SEC"
  done < <(printf '%s' "$RJSON" | jq -r --arg hid "$HID" --arg ohid "$OHID" '.[] | select(.id != $hid) | select((.mimeType=="application/vnd.google-apps.shortcut" and .shortcutDetails.targetId==$ohid) | not) | .id')
  SC_EXISTS="$(printf '%s' "$RJSON" | jq -r --arg ohid "$OHID" '.[] | select(.mimeType=="application/vnd.google-apps.shortcut" and .shortcutDetails.targetId==$ohid) | .id' | head -n1)"
  if [[ -n "$SC_EXISTS" ]]; then SC="skip"
  elif [[ $DRY_RUN -eq 1 ]]; then SC="would_shortcut"
  elif retry_gdrive "$OWNER" mutate create-shortcut "$OHID" root >/dev/null; then SC="ok"
  else SC="fail"; fi
  echo "HUB ${OWNER}: hub=${HNAME}(${HID}) share=${HSHARE} moved=${MOVED}/${TOTAL} fail=${FAIL} shortcut=${SC} dryRun=$DRY_RUN"
done
