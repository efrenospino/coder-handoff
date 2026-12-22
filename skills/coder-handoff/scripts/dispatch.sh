#!/usr/bin/env bash
set -euo pipefail

config_file="${XDG_CONFIG_HOME:-$HOME/.config}/coder-handoff/config.json"

usage() {
  cat <<'EOF'
Usage: dispatch.sh --brief <path> [options]

Dispatch an implementation or fix brief to an external coding harness.
Uses a visible Rex split pane when Rex is available, otherwise runs headless.

Options:
  --brief <path>            Path to brief file (required)
  --harness <name>          Harness: opencode | claude | codex | custom
                            (precedence: flag > CODER_HARNESS > config.json > opencode)
  --model <model>           Model override
                            (precedence: flag > CODER_MODEL > config.json)
  --cmd <shell-cmd>         Command template for --harness custom
                            (precedence: flag > CODER_CMD > config.json; receives brief path as $1
                            and CODER_BRIEF_FILE, CODER_SESSION, CODER_MODEL in env)
  --title <title>           Pane label suffix and session title (default: coder-handoff)
  --session <id>            Continue an existing harness session ID
  --timeout <duration>      Timeout for `rex wait --for` (default: 15m)
  --close-previous <id>     Close a previous Rex runner pane before splitting
  -h, --help                Show this help and exit
EOF
}

brief=""
harness=""
model=""
custom_cmd=""
title="coder-handoff"
session=""
timeout="15m"
close_previous=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --brief)
      brief="${2:-}"
      shift 2
      ;;
    --harness)
      harness="${2:-}"
      shift 2
      ;;
    --model)
      model="${2:-}"
      shift 2
      ;;
    --cmd)
      custom_cmd="${2:-}"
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

read_config_key() {
  local key="$1"
  if [[ -f "$config_file" ]] && command -v jq >/dev/null 2>&1; then
    jq -r --arg k "$key" '.[$k] // empty' "$config_file" 2>/dev/null || true
  fi
}

if [[ -z "$harness" ]]; then
  harness="${CODER_HARNESS:-$(read_config_key harness)}"
fi
harness="${harness:-opencode}"

if [[ -z "$model" ]]; then
  model="${CODER_MODEL:-$(read_config_key model)}"
fi

if [[ -z "$custom_cmd" ]]; then
  custom_cmd="${CODER_CMD:-$(read_config_key cmd)}"
fi

case "$harness" in
  opencode|claude|codex|custom)
    ;;
  *)
    echo "Error: unsupported harness '$harness'. Use: opencode, claude, codex, or custom." >&2
    exit 2
    ;;
esac

if [[ "$harness" == "custom" && -z "$custom_cmd" ]]; then
  echo "Error: --cmd <shell-cmd> (or CODER_CMD / config.json .cmd) is required for --harness custom." >&2
  exit 2
fi

brief_dir="$(cd "$(dirname "$brief")" && pwd)"
brief_abs="${brief_dir}/$(basename "$brief")"

runner_args=()
session_id="$session"

case "$harness" in
  opencode)
    runner_args=(opencode "$brief_abs" "$session" "$title" "$model")
    ;;
  claude)
    if [[ -z "$session_id" ]]; then
      if command -v uuidgen >/dev/null 2>&1; then
        session_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"
      fi
    fi
    runner_args=(claude "$brief_abs" "$session_id" "$session" "$model")
    ;;
  codex)
    if [[ -z "$session_id" ]]; then
      session_id="last"
    fi
    runner_args=(codex "$brief_abs" "$session" "$model")
    ;;
  custom)
    runner_args=(custom "$brief_abs" "$session" "$model" "$custom_cmd")
    ;;
esac

runner_script='
harness="$1"
brief_file="$2"
shift 2

prompt="$(cat "$brief_file")"

case "$harness" in
  opencode)
    session="$1"
    title="$2"
    model="$3"
    args=(run --auto)
    if [[ -n "$session" ]]; then
      args+=(--session "$session")
    else
      args+=(--title "$title")
    fi
    if [[ -n "$model" ]]; then
      args+=(--model "$model")
    fi
    exec opencode "${args[@]}" "$prompt"
    ;;
  claude)
    session_id="$1"
    resume_id="$2"
    model="$3"
    args=(-p --permission-mode acceptEdits)
    if [[ -n "$resume_id" ]]; then
      args+=(--resume "$resume_id")
    elif [[ -n "$session_id" ]]; then
      args+=(--session-id "$session_id")
    fi
    if [[ -n "$model" ]]; then
      args+=(--model "$model")
    fi
    exec claude "${args[@]}" "$prompt"
    ;;
  codex)
    resume_id="$1"
    model="$2"
    if [[ -n "$resume_id" ]]; then
      args=(exec resume "$resume_id")
    else
      args=(exec --full-auto)
    fi
    if [[ -n "$model" ]]; then
      args+=(--model "$model")
    fi
    exec codex "${args[@]}" "$prompt"
    ;;
  custom)
    export CODER_BRIEF_FILE="$brief_file"
    export CODER_SESSION="$1"
    export CODER_MODEL="$2"
    custom_cmd="$3"
    exec bash -c "$custom_cmd" _ "$brief_file"
    ;;
esac
'

resolve_session_id() {
  if [[ "$harness" == "opencode" && -z "$session" ]]; then
    if command -v jq >/dev/null 2>&1; then
      opencode session list -n 1 --format json 2>/dev/null | jq -r '.[0].id // empty' || true
      return
    fi
  fi
  printf '%s' "$session_id"
}

report_result() {
  local exit_code="$1"
  local block_id="$2"
  local resolved_session="$3"
  local full_output="$4"

  local log_path=""
  if [[ "$exit_code" -ne 0 ]]; then
    log_path="/tmp/coder-handoff-$(date +%Y%m%d-%H%M%S).log"
    printf '%s\n' "$full_output" > "$log_path"
  fi

  local summary_tail
  summary_tail="$(printf '%s\n' "$full_output" | awk 'NF' | tail -n 15)"

  echo "CODER_HARNESS=${harness}"
  echo "CODER_EXIT=${exit_code}"
  echo "CODER_BLOCK=${block_id}"
  echo "CODER_SESSION=${resolved_session}"
  if [[ -n "$log_path" ]]; then
    echo "CODER_LOG=${log_path}"
  fi
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "--- DIFF STAT ---"
    git status --short
    git diff --stat
  fi
  echo "--- SUMMARY TAIL ---"
  printf '%s\n' "$summary_tail"
}

anchor_block="${REX_BLOCK:-}"
if [[ -z "$anchor_block" ]] && command -v rex >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  anchor_block="$(rex whoami --json 2>/dev/null | jq -r '.block_id // empty' || true)"
fi

if [[ -n "$anchor_block" ]] && command -v rex >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  if [[ -n "$close_previous" ]]; then
    rex block close "$close_previous" >/dev/null 2>&1 || true
  fi

  created="$(rex split \
    -b "$anchor_block" \
    --split=right \
    --label "${harness}: ${title}" \
    --focus=false \
    --keep-open \
    -c "$PWD" \
    --json \
    -- \
    bash -c "$runner_script" _ "${runner_args[@]}")"
  block_id="$(printf '%s' "$created" | jq -er '.block_ids[0]')"

  set +e
  rex wait --for "$timeout" "$block_id" --json >/dev/null
  exit_code=$?
  set -e

  full_output="$(rex capture -b "$block_id" --trim --unwrap 2>/dev/null || true)"
  resolved_session="$(resolve_session_id)"

  report_result "$exit_code" "$block_id" "$resolved_session" "$full_output"
  exit "$exit_code"
else
  set +e
  full_output="$(bash -c "$runner_script" _ "${runner_args[@]}" 2>&1)"
  exit_code=$?
  set -e

  resolved_session="$(resolve_session_id)"

  report_result "$exit_code" "none" "$resolved_session" "$full_output"
  exit "$exit_code"
fi
