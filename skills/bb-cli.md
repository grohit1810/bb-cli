---
name: bb-cli
description: Bitbucket CLI (bb) — gh-compatible terminal tool for Bitbucket Cloud. Use when working with Bitbucket PRs, repos, branches, or CI pipelines from the command line.
---

# bb CLI — Bitbucket CLI Skill

`bb` is a shell CLI that mirrors GitHub's `gh` CLI but targets Bitbucket Cloud.
It uses the Bitbucket REST API v2.0 with App Password authentication.

## Command Reference

### Setup & Auth
```bash
bb setup                          # Interactive credential wizard (run anytime)
bb auth status                    # Verify authentication
```

### Pull Requests
```bash
bb pr list [--json] [-L limit]                    # List open PRs
bb pr status                                       # Your PRs + awaiting review
bb pr view <id> [--json] [-c] [-w]                # View PR details
bb pr diff <id>                                    # PR diff to stdout
bb pr checks <id> [--json]                         # Pipeline/CI status
bb pr activity <id> [-L limit]                     # Full activity log
bb pr checkout <id>                                # Fetch + checkout PR branch
bb pr create [-t title] [-b base] [-d desc] [-F file]  # Create PR
bb pr edit <id> [-t title] [-d desc]               # Update PR
bb pr comment <id> [-m message]                    # Add comment
bb pr approve <id>                                 # Approve PR
bb pr changes <id> [-m reason]                     # Request changes
bb pr merge <id> [--yes] [--squash|--rebase|--merge]   # Merge PR
bb pr close <id> [--yes]                           # Decline PR (PERMANENT)
bb pr reopen <id>                                  # Reopen declined PR
```

### Repositories
```bash
bb repo list [--json] [-L limit]     # List workspace repos
bb repo view [slug] [--json] [-w]    # View repo info
bb repo clone <slug>                  # Clone via SSH
```

### Branches
```bash
bb branch list [--json] [-L limit]   # List branches
```

### Search
```bash
bb search repos <query> [--json] [-L limit]   # Search repos by name
bb search prs <query> [--json] [-L limit]     # Search open PRs by title
```

### Utilities
```bash
bb browse [--web]                              # Current branch URL
bb api <GET|POST|PUT|DELETE> <path> [body]     # Raw API passthrough
```

## URL Parsing

`bb` can parse Bitbucket PR URLs directly:
```bash
bb pr view https://bitbucket.org/workspace/repo/pull-requests/123
```

## Safe vs Write Operations

### Always safe (read-only, no approval needed)
- `bb auth status`
- `bb pr list`, `bb pr view`, `bb pr diff`, `bb pr checks`, `bb pr status`, `bb pr activity`
- `bb repo list`, `bb repo view`, `bb repo clone`, `bb pr checkout`
- `bb branch list`
- `bb search repos`, `bb search prs`
- `bb browse`
- `bb api GET <path>`

### Write operations (REQUIRE explicit user approval before executing)
- `bb pr create` — creates a PR on Bitbucket
- `bb pr edit` — modifies PR title/description
- `bb pr comment` — posts a comment visible to others
- `bb pr approve` — registers your approval
- `bb pr changes` — requests changes on a PR
- `bb pr merge` — merges the PR (irreversible)
- `bb pr close` — declines the PR (PERMANENT in Bitbucket Cloud)
- `bb pr reopen` — reopens a declined PR
- `bb api POST|PUT|DELETE` — arbitrary write to Bitbucket API

**Rule: NEVER execute write operations without explicit user confirmation.**
Present what you intend to do and wait for approval. This applies to the main agent AND all sub-agents.

## Non-Interactive Mode

When running commands programmatically (e.g., from Claude Code):
- `bb pr create` requires `--title` flag (won't prompt)
- `bb pr merge` requires `--yes` flag
- `bb pr close` requires `--yes` flag
- `bb pr comment` requires `--message` flag
- `bb pr edit` requires at least `--title` or `--description`

## JSON Output

Most read commands support `--json` for machine-readable output:
```bash
bb pr list --json | jq '.[].title'
bb pr view 123 --json | jq '.state'
bb repo list --json | jq '.[].slug'
```

## Common Workflows

### Review a PR
```bash
bb pr view 123              # Summary
bb pr view 123 -c           # With comments
bb pr diff 123              # Full diff
bb pr checks 123            # CI status
bb pr checkout 123          # Work on it locally
```

### Create a PR
```bash
git push -u origin feature/my-branch
bb pr create -t "Add feature X" -b main -d "Description here"
```

### Search across workspace
```bash
bb search repos myservice         # Find a repo
bb search prs "bug fix"           # Find PRs by title
```

## Context Detection

`bb` automatically detects the current repository from the git remote URL.
Most commands work without specifying a repo slug when you're inside a cloned Bitbucket repo.

Commands that require being inside a repo: `pr *`, `branch list`, `search prs`, `browse`.
Commands that work anywhere: `repo list`, `repo view <slug>`, `repo clone`, `search repos`, `auth status`, `api`.

## Configuration

Credentials are stored at `~/.config/bb/credentials`:
```
BB_USER="email"
BB_TOKEN="app-password"
BB_WORKSPACE="workspace-slug"
```

Override the credentials file location with `BB_CREDENTIALS_FILE` env var.
Override binary paths with `_BB_CURL`, `_BB_JQ`, `_BB_PY` env vars.
