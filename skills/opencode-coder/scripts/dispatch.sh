#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: dispatch.sh --brief <path> [options]

Dispatch an implementation or fix brief to `opencode run --auto`.
Uses a visible Rex split pane when Rex is available, otherwise runs headless.

Options:
  --brief <path>            Path to brief file (required)
  --title <title>           Pane label suffix and OpenCode session title (default: opencode-coder)
  --session <id>            Continue an existing OpenCode session ID
  --model <provider/model>  Override default pinned OpenCode model
  --timeout <duration>      Timeout for `rex wait --for` (default: 15m)
  --close-previous <id>     Close a previous Rex runner pane before splitting
  -h, --help                Show this help and exit
EOF
}

brief=""
title="opencode-coder"
session=""
model=""
timeout="15m"
close_previous=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --brief)
      brief="${2:-}"
      shift 2
      ;;
    --title)
      title="${2:-}"
      shift 2
      ;;
    --session)
      session="${2:-}"
      shift 2
      ;;
    --model)
      model="${2:-}"
      shift 2
      ;;
    --timeout)
      timeout="${2:-}"
      shift 2
      ;;
    --close-previous)
      close_previous="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown option '$1'" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$brief" ]]; then
  echo "Error: --brief <path> is required." >&2
  usage >&2
  exit 2
fi

if [[ ! -f "$brief" ]]; then
  echo "Error: brief file not found: $brief" >&2
  exit 2
fi

if [[ ! -s "$brief" ]]; then
  echo "Error: brief file is empty: $brief" >&2
  exit 2
fi

brief_dir="$(cd "$(dirname "$brief")" && pwd)"
brief_abs="${brief_dir}/$(basename "$brief")"

oc_args=()
if [[ -n "$session" ]]; then
  oc_args+=(--session "$session")
else
  oc_args+=(--title "$title")
fi
if [[ -n "$model" ]]; then
  oc_args+=(--model "$model")
fi

anchor_block="${REX_BLOCK:-}"
if [[ -z "$anchor_block" ]] && command -v rex >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  anchor_block="$(rex whoami --json 2>/dev/null | jq -r '.block_id // empty' || true)"
fi

resolve_session_id() {
  if [[ -n "$session" ]]; then
    printf '%s' "$session"
    return
  fi
  if command -v jq >/dev/null 2>&1; then
    opencode session list -n 1 --format json 2>/dev/null | jq -r '.[0].id // empty' || true
  fi
}

report_result() {
  local exit_code="$1"
  local block_id="$2"
  local session_id="$3"
  local full_output="$4"

  local log_path=""
  if [[ "$exit_code" -ne 0 ]]; then
    log_path="/tmp/opencode-run-$(date +%Y%m%d-%H%M%S).log"
    printf '%s\n' "$full_output" > "$log_path"
  fi

  local summary_tail
  summary_tail="$(printf '%s\n' "$full_output" | awk 'NF' | tail -n 15)"

  echo "OPENCODE_EXIT=${exit_code}"
  echo "OPENCODE_BLOCK=${block_id}"
  echo "OPENCODE_SESSION=${session_id}"
  if [[ -n "$log_path" ]]; then
    echo "OPENCODE_LOG=${log_path}"
  fi
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "--- DIFF STAT ---"
    git status --short
    git diff --stat
  fi
  echo "--- SUMMARY TAIL ---"
  printf '%s\n' "$summary_tail"
}

if [[ -n "$anchor_block" ]] && command -v rex >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  if [[ -n "$close_previous" ]]; then
    rex block close "$close_previous" >/dev/null 2>&1 || true
  fi

  created="$(rex split \
    -b "$anchor_block" \
    --split=right \
    --label "opencode: ${title}" \
    --focus=false \
    --keep-open \
    -c "$PWD" \
    --json \
    -- \
    bash -c 'brief_file="$1"; shift; prompt="$(cat "$brief_file")"; exec opencode run --auto "$@" "$prompt"' _ "$brief_abs" "${oc_args[@]}")"
  block_id="$(printf '%s' "$created" | jq -er '.block_ids[0]')"

  set +e
  rex wait --for "$timeout" "$block_id" --json >/dev/null
  exit_code=$?
  set -e

  full_output="$(rex capture -b "$block_id" --trim --unwrap 2>/dev/null || true)"
  session_id="$(resolve_session_id)"

  report_result "$exit_code" "$block_id" "$session_id" "$full_output"
  exit "$exit_code"
else
  set +e
  full_output="$(opencode run --auto "${oc_args[@]}" "$(cat "$brief_abs")" 2>&1)"
  exit_code=$?
  set -e

  session_id="$(resolve_session_id)"

  report_result "$exit_code" "none" "$session_id" "$full_output"
  exit "$exit_code"
fi
