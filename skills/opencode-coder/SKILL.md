---
name: opencode-coder
description: >-
  Delegate code implementation to OpenCode in a visible Rex pane while
  Antigravity owns planning, diff review, and final verification. Use whenever
  implementation starts for any code change, unless the user explicitly asks
  to code directly in Antigravity.
---

# OpenCode Coder Handoff

Antigravity owns **planning, diff review, and final verification**. OpenCode owns **code edits**.

If the user explicitly says "code it in agy" or "edit directly", implement directly in Antigravity instead.

## Steps

1. **Plan in Antigravity**
   - Investigate read-only and resolve design ambiguities with the user first.
   - Write a terse **contract brief** to `<appDataDir>/brain/<conversation-id>/scratch/opencode-brief.md` (or `/tmp/opencode-brief-<slug>.md`):
     - Goal and acceptance criteria
     - Target file paths and symbols/interfaces to create or modify
     - Behavioral requirements, edge cases, and constraints
     - Let OpenCode read repo files itself; do not paste verbatim file contents or full issue bodies
     - Explicit instructions:
       - "Run `<verify command>` (the project's lint/build/test command) and fix any compile, lint, or test failures before finishing."
       - "Do not commit or push."
   - Done when every edit decision is unambiguous and written to the brief file.

2. **Dispatch to OpenCode**
   - Invoke [dispatch.sh](./scripts/dispatch.sh) using its resolved absolute path (e.g. `~/.gemini/config/plugins/opencode-coder/skills/opencode-coder/scripts/dispatch.sh`) from the repo root with `BypassSandbox: true`, `WaitMsBeforeAsync: 10000`, `NotificationTimeoutSeconds: 600`:
     ```sh
     ~/.gemini/config/plugins/opencode-coder/skills/opencode-coder/scripts/dispatch.sh \
       --brief <brief-path> \
       --title "<short-title>"
     ```
   - Record `OPENCODE_EXIT`, `OPENCODE_BLOCK`, `OPENCODE_SESSION` (and `OPENCODE_LOG` if non-zero) from stdout.
   - Wait for completion notification if backgrounded; do not poll.
   - Done when `dispatch.sh` exits and prints its summary markers (`DIFF STAT` + 15-line `SUMMARY TAIL`).

3. **Verify in Antigravity**
   - Review `git status` and `git diff` against every requirement in the brief and the repo's coding standards (only read full files when context outside the diff is needed). Check for unintended edits, missing edge cases, or out-of-scope changes.
   - Run the project's final verify/lint/build/test command (plus coverage or live UI/host checks when the task requires it).
   - Done when diff review and verification commands have run and all results are known.

4. **Auto-fix loop (max 3 rounds)**
   - If verification fails or the diff misses requirements, write a focused fix brief containing:
     - Exact command and error output
     - Affected `file:line` references
     - Concrete fix required
     - Explicit instruction: "Run `<verify command>` and fix failures before finishing. Do not commit or push."
   - Re-run with the same OpenCode session and replace the previous runner pane (`BypassSandbox: true`, `WaitMsBeforeAsync: 10000`, `NotificationTimeoutSeconds: 600`):
     ```sh
     ~/.gemini/config/plugins/opencode-coder/skills/opencode-coder/scripts/dispatch.sh \
       --brief <fix-brief-path> \
       --session "<OPENCODE_SESSION>" \
       --close-previous "<OPENCODE_BLOCK>" \
       --title "<short-title> fix <n>"
     ```
   - Repeat step 3 after each round.
   - Stop after 3 failed rounds — or immediately when a failure requires a new design decision — and escalate to the user with the exact error and diff summary.

5. **Wrap up in Antigravity**
   - Once verified green, close the temporary runner pane unless the user asked to keep it (`BypassSandbox: true`):
     ```sh
     rex block close "<OPENCODE_BLOCK>"
     ```
   - Report the verified diff summary, test/verify results, and any remaining manual checks.
