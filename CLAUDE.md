# bb-cli

A `gh`-compatible CLI for Bitbucket Cloud, implemented as a single zsh script.

## Project Structure

```
bb-cli/
├── bb.sh                  # Main CLI script (source this in your shell)
├── bb.plugin.zsh          # One-liner for zsh plugin managers (zinit, sheldon, etc.)
├── install.sh             # Automated installer
├── uninstall.sh           # Clean removal
├── credentials.example    # Template for credentials file
├── tests/
│   └── test_bb.sh        # Read-only test harness
├── skills/
│   └── bb-cli.md         # Claude Code skill file (install to ~/.claude/skills/)
├── CLAUDE.md             # This file
├── README.md             # User-facing documentation
└── LICENSE               # MIT
```

## Architecture

- Single-file shell script (`bb.sh`) — no compilation, no dependencies beyond curl/jq/python3/git
- Loaded as a shell function via `source` — stays in memory, instant invocation
- Credentials stored separately at `~/.config/bb/credentials` (never committed)
- Auto-detects binary paths (`jq`, `python3`, `curl`) via `command -v`

## Development Guidelines

- **Shell**: zsh (not POSIX sh, not bash)
- **Style**: Functions prefixed with `_bb_` (private) or `bb` (dispatcher)
- **Error handling**: Always check return codes; print `✗` on failure, `✓` on success
- **Non-interactive mode**: All write commands must work with flags only (no prompts)
- **Testing**: Only test read-only commands in the test harness. Never test writes against real repos.

## Write Operation Safety

Write operations that affect shared Bitbucket state:
- `bb pr create`, `bb pr edit`, `bb pr comment`, `bb pr approve`
- `bb pr changes`, `bb pr merge`, `bb pr close`, `bb pr reopen`
- `bb api POST|PUT|DELETE`

**AI agents must NEVER execute these without explicit user approval.**

## Adding New Commands

1. Add the function (e.g., `_bb_pr_newcmd`)
2. Add the dispatcher case in `bb()`
3. Add to `_bb_help()` output
4. Add to `skills/bb-cli.md` reference
5. If read-only, add a test in `tests/test_bb.sh`
6. Update README.md

## Running Tests

```bash
export TEST_REPO_DIR=/path/to/bitbucket/repo
export TEST_PR_ID=123
export TEST_SEARCH_QUERY=reponame
export TEST_PR_SEARCH=keyword
export TEST_EXPLICIT_SLUG=reponame
zsh tests/test_bb.sh
```
