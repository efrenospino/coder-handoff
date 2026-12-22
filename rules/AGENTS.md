## Implementation handoff

Planning, diff review, and final verification stay in Antigravity; medium/large code implementations (`> 3` files or `> ~150` LOC) delegate to an external coding harness (default: OpenCode; supports Claude Code, Codex, or custom) in a Rex pane. For small, well-scoped edits (`<= 3` files and `<= ~150` LOC) or when the user asks to code directly in Antigravity, edit directly instead of handing off. When handing off, read and follow the `coder-handoff` skill.
