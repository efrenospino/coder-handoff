---
name: coder-handoff
description: >-
  Delegate medium/large code implementation (> 3 files or > ~150 LOC) to an
  external coding harness (OpenCode, Claude Code, Codex, or custom) in a visible
  Rex pane via a thin cache-preserving subagent while Antigravity owns planning,
  diff review, and final verification. Edit small, well-scoped changes directly.
---

# Coder Handoff

Antigravity owns **planning, diff review, and final verification**. The external coding harness owns **code edits**.

Default harness is `opencode`. Pass `--harness <name>` (`opencode`, `claude`, `codex`, or `custom`) when the user requests a specific harness. Config precedence: `--harness` > `CODER_HARNESS` > `~/.config/coder-handoff/config.json` > `opencode`.

### When to hand off vs. edit directly

- **Edit directly in Antigravity** when the user explicitly asks ("code it in agy", "edit directly") **or** when the change is small (`<= 3` files and `<= ~150` LOC). Small diffs save too few output tokens to offset prompt-cache eviction during multi-minute harness waits.
- **Hand off** for larger changes (`> 3` files or `> ~150` LOC) or when the user explicitly requests a harness.

## Steps

1. **Plan in Antigravity**
   - Investigate read-only and resolve design ambiguities with the user first. When planning needs >3 repo files, delegate file discovery and interface summaries to a `research` subagent so main stays lean before dispatch.
   - Write a terse **contract brief** to `<appDataDir>/brain/<conversation-id>/scratch/coder-brief.md` (or `/tmp/coder-brief-<slug>.md`):
     - Goal and acceptance criteria
     - Target file paths and symbols/interfaces to create or modify
     - Behavioral requirements, edge cases, and constraints
     - Let the harness read repo files itself; do not paste verbatim file contents or full issue bodies
     - Explicit instructions:
       - "Run `<verify command>` (the project's lint/build/test command) and fix any compile, lint, or test failures before finishing."
       - "Do not commit or push."
   - Done when every edit decision is unambiguous and written to the brief file.

2. **Dispatch to Harness**
   - **Default — invoke the `coder-runner` subagent** (`invoke_subagent` with `TypeName: "coder-runner"`), passing `brief_path`, `repo_root`, `title`, the full `verify_cmd` (including coverage if required, so verification runs once), and any `--harness` / `--model` / `--cmd` flags (plus `keep_pane` if requested). `coder-runner` executes Steps 2–5 in a fresh `~15k` context and returns a compact summary (`diff --stat`, verify results, blockers). **End the turn immediately with zero other tool calls** after invoking `coder-runner` — do not run `git diff` or `verify_cmd` until `coder-runner` replies.
   - **Fallback (only when subagent delegation is unavailable):** run Steps 2–5 directly below. Invoke [dispatch.sh](./scripts/dispatch.sh) using its resolved absolute path (e.g. `~/.gemini/config/plugins/coder-handoff/skills/coder-handoff/scripts/dispatch.sh`) from the repo root with `BypassSandbox: true`, `WaitMsBeforeAsync: 10000`, `NotificationTimeoutSeconds: 600`:
     ```sh
     ~/.gemini/config/plugins/coder-handoff/skills/coder-handoff/scripts/dispatch.sh \
       --brief <brief-path> \
       --title "<short-title>"
     ```
   - Optional flags: `--harness <opencode|claude|codex|custom>`, `--model <model>`, `--cmd <shell-cmd>` (for `custom`).
   - Record `CODER_HARNESS`, `CODER_EXIT`, `CODER_BLOCK`, `CODER_SESSION` (and `CODER_LOG` if non-zero) from stdout.
   - Wait for completion notification if backgrounded; do not poll.
   - Done when `dispatch.sh` exits and prints its summary markers (`DIFF STAT` + 15-line `SUMMARY TAIL`).

3. **Verify in Antigravity**
   - Review `git status` and `git diff` against every requirement in the brief and the repo's coding standards (only read full files when context outside the diff is needed). Check for unintended edits, missing edge cases, or out-of-scope changes.
   - Run the project's final verify/lint/build/test command (plus coverage or live UI/host checks when the task requires it). When `coder-runner` already passed the full `verify_cmd`, do **not** re-run it unless main makes edits or needs an extra check not included in `verify_cmd`.
   - Done when diff review and verification commands have run and all results are known.

4. **Auto-fix loop (max 3 rounds)**
   - If verification fails or the diff misses requirements, write a focused fix brief containing:
     - Exact command and error output
     - Affected `file:line` references
     - Concrete fix required
     - Explicit instruction: "Run `<verify command>` and fix failures before finishing. Do not commit or push."
   - Re-run with the same harness session and replace the previous runner pane (`BypassSandbox: true`, `WaitMsBeforeAsync: 10000`, `NotificationTimeoutSeconds: 600`):
     ```sh
     ~/.gemini/config/plugins/coder-handoff/skills/coder-handoff/scripts/dispatch.sh \
       --brief <fix-brief-path> \
       --harness "<CODER_HARNESS>" \
       --session "<CODER_SESSION>" \
       --close-previous "<CODER_BLOCK>" \
       --title "<short-title> fix <n>"
     ```
   - Repeat step 3 after each round.
   - Stop after 3 failed rounds — or immediately when a failure requires a new design decision — and escalate to the user with the exact error and diff summary.

5. **Wrap up in Antigravity**
   - Once verified green, close the temporary runner pane unless the user asked to keep it (`BypassSandbox: true`):
     ```sh
     rex block close "<CODER_BLOCK>"
     ```
   - Report the verified diff summary, test/verify results, and any remaining manual checks.
