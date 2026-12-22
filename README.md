# opencode-coder

Antigravity plugin that delegates code implementation to [OpenCode](https://opencode.ai) in a visible Rex pane while Antigravity owns planning, diff review, and final verification.

## Workflow

1. **Plan** — Antigravity investigates read-only, aligns with you, and writes a terse contract brief (no pasted file contents or full issue bodies).
2. **Dispatch** — `dispatch.sh` opens a visible Rex split pane running `opencode run --auto` (falls back to headless if Rex is unavailable) and returns `OPENCODE_EXIT`, `OPENCODE_BLOCK`, `OPENCODE_SESSION`, `DIFF STAT`, and a 15-line `SUMMARY TAIL` (saving full logs to `/tmp/` only on failure).
3. **Verify** — Antigravity reviews `git diff` and runs the project's final verification command.
4. **Fix loop** — If checks fail or requirements are missed, Antigravity sends targeted fix briefs to the same OpenCode session (up to 3 rounds).
5. **Wrap up** — Antigravity closes the temporary runner pane and reports the verified diff.

## Prerequisites

- `opencode` CLI installed and configured
- `jq` installed
- `rex` installed and running (optional — falls back to headless `opencode run --auto` if unavailable)

## Install

From GitHub:

```sh
agy plugin install https://github.com/efrenospino/opencode-coder
```

Local development symlink:

```sh
ln -s /path/to/opencode-coder ~/.gemini/config/plugins/opencode-coder
```

Validate:

```sh
agy plugin validate ~/.gemini/config/plugins/opencode-coder --strict
```

## Toggle or Override

- Disable globally: `agy plugin disable opencode-coder`
- Enable globally: `agy plugin enable opencode-coder`
- Per-turn override: tell Antigravity `"code it in agy"` or `"edit directly"`.

## License

[MIT](LICENSE)
