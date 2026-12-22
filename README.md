# coder-handoff

Antigravity plugin that delegates code implementation to an external coding harness (`opencode`, `claude`, `codex`, or `custom`) in a visible Rex pane while Antigravity owns planning, diff review, and final verification.

## Why

Keep your Google/Antigravity account strictly inside the official `agy` CLI (for planning, diff review, and final verification) while offloading code edits to separate harnesses running on their own native accounts or free tiers. Zero OAuth bridges, zero credential sharing across harnesses, and no ToS or account-ban risk.

## Workflow

```mermaid
flowchart TD
  U["User request"] --> P["Antigravity (agy): Plan & write terse contract brief"]
  P --> D["dispatch.sh (Rex split pane or headless)"]
  D --> H["External Harness (opencode / claude / codex / custom): Edit code & run local checks"]
  H --> R["Return DIFF STAT + 15-line SUMMARY TAIL + CODER_SESSION"]
  R --> V["Antigravity (agy): Review git diff & run final verification"]
  V --> G{"Checks pass?"}
  G -- "Yes" --> W["Close runner pane & report verified diff"]
  G -- "No (up to 3 rounds)" --> F["Write focused fix brief"]
  F -- "Reuse CODER_SESSION" --> D
  G -- "No (limit hit / design question)" --> E["Escalate to user"]
```

1. **Plan** — Antigravity investigates read-only, aligns with you, and writes a terse contract brief (no pasted file contents or full issue bodies).
2. **Dispatch** — `dispatch.sh` opens a visible Rex split pane running your chosen harness (falls back to headless if Rex is unavailable) and returns `CODER_HARNESS`, `CODER_EXIT`, `CODER_BLOCK`, `CODER_SESSION`, `DIFF STAT`, and a 15-line `SUMMARY TAIL` (saving full logs to `/tmp/` only on failure).
3. **Verify** — Antigravity reviews `git diff` and runs the project's final verification command.
4. **Fix loop** — If checks fail or requirements are missed, Antigravity sends targeted fix briefs to the same harness session (up to 3 rounds).
5. **Wrap up** — Antigravity closes the temporary runner pane and reports the verified diff.

## Supported Harnesses

| Harness | Command | Session resume |
| --- | --- | --- |
| `opencode` (default) | `opencode run --auto` | `--session <id>` |
| `claude` | `claude -p --permission-mode acceptEdits` | `--resume <id>` |
| `codex` | `codex exec --full-auto` | `codex exec resume <id>` |
| `custom` | `bash -c "$cmd" _ "$brief_file"` | via `CODER_SESSION` env |

For `custom`, the command also receives `CODER_BRIEF_FILE`, `CODER_SESSION`, and `CODER_MODEL` in its environment.

## Configuration

Precedence (highest to lowest):

1. CLI flags: `--harness`, `--model`, `--cmd`
2. Environment: `CODER_HARNESS`, `CODER_MODEL`, `CODER_CMD`
3. Config file: `~/.config/coder-handoff/config.json` (respects `XDG_CONFIG_HOME`)
4. Default: `opencode`

Example `~/.config/coder-handoff/config.json`:

```json
{
  "harness": "claude",
  "model": "sonnet"
}
```

## Prerequisites

- At least one harness CLI installed (`opencode`, `claude`, `codex`, or custom command)
- `jq` installed
- `rex` installed and running (optional — falls back to headless execution if unavailable)

## Install

### With an Agent

Paste this into Antigravity:

```text
Install the Antigravity plugin from https://github.com/efrenospino/coder-handoff by running `agy plugin install https://github.com/efrenospino/coder-handoff` (or cloning it and symlinking it into `~/.gemini/config/plugins/coder-handoff`), then verify it is enabled with `agy plugin list`.
```

### Manual

From GitHub:

```sh
agy plugin install https://github.com/efrenospino/coder-handoff
```

Local development symlink:

```sh
ln -s /path/to/coder-handoff ~/.gemini/config/plugins/coder-handoff
```

Validate:

```sh
agy plugin validate ~/.gemini/config/plugins/coder-handoff --strict
```

## Toggle or Override

- Disable globally: `agy plugin disable coder-handoff`
- Enable globally: `agy plugin enable coder-handoff`
- Per-turn override: tell Antigravity `"use claude"`, `"use codex"`, `"code it in agy"`, or `"edit directly"`.

## License

[MIT](LICENSE)
