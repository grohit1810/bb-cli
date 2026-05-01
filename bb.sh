#!/usr/bin/env zsh
# bb — Bitbucket CLI (gh-compatible)
# Mirrors gh CLI conventions for Bitbucket Cloud.
#
# PULL REQUESTS
#   bb pr create [-t title] [-b base] [-d description] [-F body-file]
#   bb pr list [--json] [-L limit]    bb pr status
#   bb pr view <id> [--json] [-c] [-w]  bb pr diff <id>
#   bb pr edit <id> [-t title] [-d description]
#   bb pr comment <id> [-m message]
#   bb pr approve <id>                bb pr changes <id> [-m reason]
#   bb pr checkout <id>               bb pr checks <id> [--json]
#   bb pr merge <id> [--yes] [--squash|--rebase|--merge]
#   bb pr close <id> [--yes]          bb pr reopen <id>
#   bb pr activity <id> [-L limit]
#
# REPOS
#   bb repo list [--json] [-L limit]  bb repo view [slug] [--json] [-w]
#   bb repo clone <slug>
#
# BRANCHES
#   bb branch list [--json] [-L limit]
#
# SEARCH
#   bb search repos <query> [--json] [-L limit]
#   bb search prs <query> [--json] [-L limit]
#
# UTILS
#   bb api <method> <path> [body]     Raw API passthrough
#   bb browse [--web]                 Print current branch URL (or open with --web)
#   bb auth status
#   bb setup                          Interactive credential setup

# ── Ensure common binary paths are available ────────────────────────────────────
# Needed for non-interactive shells (CI, automation, AI agents) where ~/.zshrc
# hasn't run yet. Only adds paths that exist on this system.
for _bb_p in /opt/homebrew/bin /usr/local/bin /usr/bin; do
  [[ -d "$_bb_p" ]] && [[ ":$PATH:" != *":$_bb_p:"* ]] && PATH="$_bb_p:$PATH"
done
unset _bb_p
export PATH

# ── Dependency detection (lazy — resolved on first use) ─────────────────────────
_bb_resolve_deps() {
  [[ -n "$_BB_DEPS_RESOLVED" ]] && return 0
  _BB_CURL="${_BB_CURL:-$(command -v curl 2>/dev/null)}"
  _BB_JQ="${_BB_JQ:-$(command -v jq 2>/dev/null)}"
  _BB_PY="${_BB_PY:-$(command -v python3 2>/dev/null)}"
  if [[ -z "$_BB_CURL" ]]; then echo "bb: 'curl' not found." >&2; return 1; fi
  if [[ -z "$_BB_JQ" ]]; then echo "bb: 'jq' not found. Install with: brew install jq" >&2; return 1; fi
  if [[ -z "$_BB_PY" ]]; then echo "bb: 'python3' not found." >&2; return 1; fi
  _BB_DEPS_RESOLVED=1
}

# ── Credentials ─────────────────────────────────────────────────────────────────
_BB_CREDS="${BB_CREDENTIALS_FILE:-$HOME/.config/bb/credentials}"

_bb_load_creds() {
  _bb_resolve_deps || return 1
  if [[ ! -f "$_BB_CREDS" ]]; then
    echo "bb: credentials not found at $_BB_CREDS" >&2
    echo "    Run 'bb setup' to configure." >&2
    return 1
  fi
  source "$_BB_CREDS"
  if [[ -z "$BB_USER" || -z "$BB_TOKEN" ]]; then
    echo "bb: BB_USER or BB_TOKEN not set in $_BB_CREDS" >&2
    echo "    Run 'bb setup' to reconfigure." >&2
    return 1
  fi
}

# ── Core helpers ─────────────────────────────────────────────────────────────────
_bb_is_interactive() {
  [[ -t 0 ]]
}

_bb_api() {
  local method="$1" path="$2" body="$3"
  local url="https://api.bitbucket.org/2.0${path}"
  if [[ -n "$body" ]]; then
    "$_BB_CURL" -s -X "$method" -u "$BB_USER:$BB_TOKEN" \
      -H "Content-Type: application/json" -d "$body" "$url"
  else
    "$_BB_CURL" -s -X "$method" -u "$BB_USER:$BB_TOKEN" "$url"
  fi
}

_bb_repo_slug() {
  git remote get-url origin 2>/dev/null \
    | sed -E 's|\.git$||' \
    | sed -E 's|.*[:/]([^/]+/[^/]+)$|\1|' \
    | cut -d'/' -f2
}

_bb_current_branch() {
  git rev-parse --abbrev-ref HEAD 2>/dev/null
}

_bb_default_branch() {
  _bb_api GET "/repositories/$BB_WORKSPACE/$1" | "$_BB_JQ" -r '.mainbranch.name // "master"'
}

_bb_require_repo() {
  if [[ -n "$_BB_URL_SLUG" ]]; then
    _BB_SLUG="$_BB_URL_SLUG"
    BB_WORKSPACE="$_BB_URL_WORKSPACE"
    return 0
  fi
  _BB_SLUG=$(_bb_repo_slug)
  if [[ -z "$_BB_SLUG" ]]; then
    echo "bb: not inside a Bitbucket repository" >&2; return 1
  fi
}

# ── bb setup ────────────────────────────────────────────────────────────────────
_bb_setup() {
  echo ""
  echo "┌──────────────────────────────────────────────────────────────────┐"
  echo "│              bb CLI — Credential Setup                           │"
  echo "└──────────────────────────────────────────────────────────────────┘"
  echo ""

  # Show existing config if present
  if [[ -f "$_BB_CREDS" ]]; then
    source "$_BB_CREDS" 2>/dev/null
    if [[ -n "$BB_USER" ]]; then
      echo "  Current config:"
      echo "    User:      $BB_USER"
      echo "    Workspace: ${BB_WORKSPACE:-<not set>}"
      echo "    Token:     ****${BB_TOKEN: -4}"
      echo ""
    fi
  fi

  echo "  You need a Bitbucket App Password with these scopes:"
  echo ""
  echo "  ┌─────────────────────────────────────────┬──────────────────────────────────────────────┐"
  echo "  │ Scope                                   │ Required by                                  │"
  echo "  ├─────────────────────────────────────────┼──────────────────────────────────────────────┤"
  echo "  │ read:pullrequest:bitbucket              │ pr list/view/diff/checks/status/activity     │"
  echo "  │ read:repository:bitbucket               │ repo list/view/clone, branch list, browse    │"
  echo "  │ read:workspace:bitbucket                │ repo list, search repos                      │"
  echo "  │ read:user:bitbucket                     │ pr status (find your PRs)                    │"
  echo "  │ read:me                                 │ auth status, pr status                       │"
  echo "  │ read:pipeline:bitbucket                 │ pr checks                                    │"
  echo "  │ write:pullrequest:bitbucket             │ pr create/edit/comment/approve/merge/close   │"
  echo "  │ write:repository:bitbucket              │ (reserved for future repo write operations)  │"
  echo "  │ write:pipeline:bitbucket                │ (reserved for future pipeline triggers)      │"
  echo "  └─────────────────────────────────────────┴──────────────────────────────────────────────┘"
  echo ""
  echo "  Create one at:"
  echo "  https://bitbucket.org/account/settings/app-passwords/"
  echo ""

  local user token workspace

  printf "  Bitbucket username (email): "
  read -r user
  [[ -z "$user" ]] && { echo "  Aborted." >&2; return 1; }

  printf "  App password: "
  read -rs token
  echo ""
  [[ -z "$token" ]] && { echo "  Aborted." >&2; return 1; }

  printf "  Default workspace slug (from your Bitbucket URLs): "
  read -r workspace
  [[ -z "$workspace" ]] && { echo "  Aborted." >&2; return 1; }

  # Verify credentials before saving
  echo ""
  printf "  Verifying..."
  local verify_result
  verify_result=$("$_BB_CURL" -s -u "$user:$token" "https://api.bitbucket.org/2.0/user")
  local display_name
  display_name=$(printf '%s\n' "$verify_result" | "$_BB_JQ" -r '.display_name // empty' 2>/dev/null)

  if [[ -z "$display_name" ]]; then
    echo " ✗ Authentication failed."
    echo "  Check your username and token, then try again." >&2
    return 1
  fi

  echo " ✓ Authenticated as: $display_name"

  # Save credentials
  mkdir -p "$(dirname "$_BB_CREDS")"
  cat > "$_BB_CREDS" <<CREDS
BB_USER="$user"
BB_TOKEN="$token"
BB_WORKSPACE="$workspace"
CREDS
  chmod 600 "$_BB_CREDS"

  echo ""
  echo "  ✓ Credentials saved to $_BB_CREDS"
  echo "  Run 'bb auth status' to verify anytime."
  echo "  Run 'bb setup' again to change credentials."
  echo ""

  # Reload
  source "$_BB_CREDS"
}

# ── bb auth status ───────────────────────────────────────────────────────────────
_bb_auth_status() {
  _bb_load_creds || return 1
  local name
  name=$(_bb_api GET "/user" | "$_BB_JQ" -r '.display_name // empty')
  if [[ -n "$name" ]]; then
    echo "✓ Authenticated as: $name ($BB_USER)"
  else
    echo "✗ Authentication failed. Check token in $_BB_CREDS" >&2; return 1
  fi
}

# ── bb pr create ─────────────────────────────────────────────────────────────────
_bb_pr_create() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local title="" base="" description="" body_file=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -t|--title)       title="$2";       shift 2 ;;
      -b|--base)        base="$2";        shift 2 ;;
      -d|--description) description="$2"; shift 2 ;;
      -F|--body-file)   body_file="$2";   shift 2 ;;
      *) shift ;;
    esac
  done

  if [[ -n "$body_file" ]]; then
    if [[ ! -f "$body_file" ]]; then
      echo "bb pr create: file not found: $body_file" >&2; return 1
    fi
    description=$(<"$body_file")
  fi

  local branch
  branch=$(_bb_current_branch)

  local existing_pr
  existing_pr=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests?state=OPEN&q=source.branch.name%3D%22${branch}%22&pagelen=1" \
    | "$_BB_JQ" -r '.values[0].id // empty' 2>/dev/null)
  if [[ -n "$existing_pr" ]]; then
    echo "✗ An open PR already exists for branch '$branch': PR #$existing_pr" >&2
    echo "  Use 'bb pr view $existing_pr' to see it, or 'bb pr edit $existing_pr' to update it." >&2
    return 1
  fi

  echo "Creating PR from branch: $branch"

  if [[ -z "$title" ]]; then
    if _bb_is_interactive; then
      printf "Title: "; read -r title
    else
      echo "bb pr create: --title is required in non-interactive mode" >&2; return 1
    fi
  fi
  if [[ -z "$base" ]]; then
    local default_branch
    default_branch=$(_bb_default_branch "$_BB_SLUG")
    if _bb_is_interactive; then
      printf "Target branch [${default_branch}]: "; read -r base
      base="${base:-$default_branch}"
    else
      base="$default_branch"
    fi
  fi
  if [[ -z "$description" ]]; then
    if _bb_is_interactive; then
      printf "Description (optional, enter to skip): "; read -r description
    fi
  fi

  local body result pr_id pr_url
  body=$("$_BB_JQ" -n \
    --arg title "$title" \
    --arg src "$branch" \
    --arg dst "$base" \
    --arg desc "$description" \
    '{title:$title, source:{branch:{name:$src}}, destination:{branch:{name:$dst}}, description:$desc, close_source_branch:true}')

  result=$(_bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests" "$body")
  pr_id=$(printf '%s\n' "$result"  | "$_BB_JQ" -r '.id // empty')
  pr_url=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.links.html.href // empty')

  if [[ -n "$pr_id" ]]; then
    echo "✓ PR #${pr_id} created: $pr_url"
  else
    echo "✗ Failed to create PR:" >&2
    printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1
  fi
}

# ── bb pr list ───────────────────────────────────────────────────────────────────
_bb_pr_list() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local json_mode=0 limit=25

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)     json_mode=1; shift ;;
      -L|--limit) limit="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests?state=OPEN&pagelen=${limit}")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.values'
    return 0
  fi

  local count
  count=$(printf '%s\n' "$result" | "$_BB_JQ" '.values | length')
  if [[ "$count" -eq 0 ]]; then echo "No open PRs."; return 0; fi
  printf "%-6s %-20s %-40s %s\n" "ID" "AUTHOR" "BRANCH" "TITLE"
  printf '%0.s-' {1..100}; echo
  printf '%s\n' "$result" | "$_BB_JQ" -r '.values[] | [(.id|tostring), .author.display_name, .source.branch.name, .title] | @tsv' \
    | while IFS=$'\t' read -r id author branch title; do
        printf "%-6s %-20s %-40s %s\n" "$id" "${author:0:18}" "${branch:0:38}" "${title:0:55}"
      done
}

# ── bb pr status ─────────────────────────────────────────────────────────────────
_bb_pr_status() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local me_id
  me_id=$(_bb_api GET "/user" | "$_BB_JQ" -r '.account_id')

  echo "\n=== PRs you created ==="
  _bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests?state=OPEN&q=author.account_id%3D%22${me_id}%22&pagelen=10" \
    | "$_BB_JQ" -r '.values[] | "  #\(.id) \(.title[:60])  [\(.source.branch.name)]"' \
    || echo "  none"

  echo "\n=== PRs awaiting your review ==="
  _bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests?state=OPEN&q=reviewers.account_id%3D%22${me_id}%22&pagelen=10" \
    | "$_BB_JQ" -r '.values[] | "  #\(.id) \(.title[:55])  by \(.author.display_name)"' \
    || echo "  none"
}

# ── bb pr view ───────────────────────────────────────────────────────────────────
_bb_pr_view() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="" json_mode=0 web_flag=0 comments_flag=0 comments_limit=50

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)          json_mode=1; shift ;;
      -w|--web)        web_flag=1; shift ;;
      -c|--comments)   comments_flag=1; shift ;;
      -L|--limit)      comments_limit="$2"; shift 2 ;;
      *)
        if [[ -z "$id" ]]; then id="$1"; fi
        shift ;;
    esac
  done

  [[ -z "$id" ]] && { echo "bb pr view: missing PR id" >&2; return 1 }
  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id")

  if ! printf '%s\n' "$result" | "$_BB_JQ" -e '.id' > /dev/null 2>&1; then
    local err_msg
    err_msg=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.error.message // empty' 2>/dev/null)
    echo "✗ ${err_msg:-$result}" >&2; return 1
  fi

  if [[ "$web_flag" -eq 1 ]]; then
    local url
    url=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.links.html.href // empty')
    [[ -z "$url" ]] && { echo "✗ Could not get PR URL" >&2; return 1 }
    open "$url"
    return 0
  fi

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.'
    return 0
  fi

  echo
  printf '%s\n' "$result" | "$_BB_JQ" -r '"PR #\(.id)  [\(.state)]"'
  printf '%s\n' "$result" | "$_BB_JQ" -r '"Title  : \(.title)"'
  printf '%s\n' "$result" | "$_BB_JQ" -r '"Author : \(.author.display_name)"'
  printf '%s\n' "$result" | "$_BB_JQ" -r '"Branch : \(.source.branch.name) → \(.destination.branch.name)"'
  printf '%s\n' "$result" | "$_BB_JQ" -r '"URL    : \(.links.html.href)"'
  local desc
  desc=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.description // ""')
  [[ -n "$desc" ]] && printf "\nDescription:\n%s\n" "$desc"
  printf '%s\n' "$result" | "$_BB_JQ" -r 'if (.reviewers | length) > 0 then "\nReviewers: \([.reviewers[].display_name] | join(", "))" else "" end'
  printf '%s\n' "$result" | "$_BB_JQ" -r '[.participants[] | select(.approved)] | if length > 0 then "Approved by: \([.[].user.display_name] | join(", "))" else "" end'
  echo

  if [[ "$comments_flag" -eq 1 ]]; then
    local cresult ccount
    cresult=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/comments?pagelen=${comments_limit}")
    ccount=$(printf '%s\n' "$cresult" | "$_BB_JQ" '.values | length')
    if [[ "$ccount" -eq 0 ]]; then
      echo "No comments."
    else
      echo "── Comments ──"
      printf '%s\n' "$cresult" | "$_BB_JQ" -r '.values[] |
        if .inline then
          "[" + .created_on[0:10] + "] " + .user.display_name + " on " + .inline.path + ":" + (.inline.to // 0 | tostring)
        else
          "[" + .created_on[0:10] + "] " + .user.display_name
        end,
        (.content.raw // ""),
        ""'
    fi
  fi
}

# ── bb pr edit ───────────────────────────────────────────────────────────────────
_bb_pr_edit() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"; shift
  [[ -z "$id" ]] && { echo "bb pr edit: missing PR id" >&2; return 1 }

  local title="" description=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -t|--title)       title="$2";       shift 2 ;;
      -d|--description) description="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  if [[ -z "$title" && -z "$description" ]]; then
    if _bb_is_interactive; then
      printf "New title (enter to keep current): "; read -r title
      printf "New description (enter to keep current): "; read -r description
    else
      echo "bb pr edit: at least one of --title or --description is required in non-interactive mode" >&2; return 1
    fi
  fi

  local payload
  payload=$("$_BB_JQ" -n \
    --arg t "$title" --arg d "$description" \
    '{} | if $t != "" then .title = $t else . end | if $d != "" then .description = $d else . end')

  local result rid
  result=$(_bb_api PUT "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id" "$payload")
  rid=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.id // empty')
  [[ -n "$rid" ]] && echo "✓ PR #$id updated" || { echo "✗ Failed:" >&2; printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1 }
}

# ── bb pr checkout ───────────────────────────────────────────────────────────────
_bb_pr_checkout() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"
  [[ -z "$id" ]] && { echo "bb pr checkout: missing PR id" >&2; return 1 }
  local branch
  branch=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id" \
    | "$_BB_JQ" -r '.source.branch.name // empty')
  [[ -z "$branch" ]] && { echo "✗ Could not determine branch for PR #$id" >&2; return 1 }
  echo "Checking out branch: $branch"
  git fetch origin "$branch" && git checkout "$branch"
}

# ── bb pr diff ───────────────────────────────────────────────────────────────────
_bb_pr_diff() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"
  [[ -z "$id" ]] && { echo "bb pr diff: missing PR id" >&2; return 1 }
  "$_BB_CURL" -sL -u "$BB_USER:$BB_TOKEN" \
    "https://api.bitbucket.org/2.0/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/diff"
}

# ── bb pr checks ─────────────────────────────────────────────────────────────────
_bb_pr_checks() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="" json_mode=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json) json_mode=1; shift ;;
      *)
        if [[ -z "$id" ]]; then id="$1"; fi
        shift ;;
    esac
  done

  [[ -z "$id" ]] && { echo "bb pr checks: missing PR id" >&2; return 1 }
  local commit
  commit=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id" \
    | "$_BB_JQ" -r '.source.commit.hash // empty')
  [[ -z "$commit" ]] && { echo "✗ Could not determine commit for PR #$id" >&2; return 1 }

  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pipelines?target.commit.hash=${commit}&pagelen=5&sort=-created_on")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.'
    return 0
  fi

  printf '%s\n' "$result" | "$_BB_JQ" -r '
      if (.values | length) == 0 then "No pipeline runs found for this PR."
      else
        "STATE        RESULT       CREATED     PIPELINE",
        ("─" * 60),
        (.values[] |
          (if .state.result.name == "SUCCESSFUL" then "✓"
           elif .state.result.name == "FAILED" then "✗"
           else "⟳" end) + " " +
          (.state.name // "?" | .[0:11]) + "  " +
          ((.state.result.name // "-") | .[0:11]) + "  " +
          (.created_on[0:10]) + "  " +
          (.target.ref_name // .target.commit.hash[0:8] // "")
        )
      end'
}

# ── bb pr comment ────────────────────────────────────────────────────────────────
_bb_pr_comment() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"; shift
  [[ -z "$id" ]] && { echo "bb pr comment: missing PR id" >&2; return 1 }
  local message=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -m|--message) message="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  if [[ -z "$message" ]]; then
    if _bb_is_interactive; then
      printf "Comment: "; read -r message
    else
      echo "bb pr comment: --message is required in non-interactive mode" >&2; return 1
    fi
  fi

  local body result cid
  body=$("$_BB_JQ" -n --arg m "$message" '{content:{raw:$m}}')
  result=$(_bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/comments" "$body")
  cid=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.id // empty')
  [[ -n "$cid" ]] && echo "✓ Comment added (id: $cid)" || { echo "✗ Failed:" >&2; printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1 }
}

# ── bb pr approve ────────────────────────────────────────────────────────────────
_bb_pr_approve() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"
  [[ -z "$id" ]] && { echo "bb pr approve: missing PR id" >&2; return 1 }
  local result approved
  result=$(_bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/approve" "{}")
  approved=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.approved // empty')
  [[ "$approved" == "true" ]] && echo "✓ PR #$id approved" || { echo "✗ Failed:" >&2; printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1 }
}

# ── bb pr changes ────────────────────────────────────────────────────────────────
_bb_pr_changes() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"; shift
  [[ -z "$id" ]] && { echo "bb pr changes: missing PR id" >&2; return 1 }
  local message=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -m|--message) message="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  if [[ -z "$message" ]]; then
    if _bb_is_interactive; then
      printf "Reason for requesting changes: "; read -r message
    fi
  fi
  _bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/request-changes" "{}" > /dev/null
  if [[ -n "$message" ]]; then
    local body
    body=$("$_BB_JQ" -n --arg m "$message" '{content:{raw:$m}}')
    _bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/comments" "$body" > /dev/null
  fi
  echo "✓ Changes requested on PR #$id"
}

# ── bb pr close ──────────────────────────────────────────────────────────────────
_bb_pr_close() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="" yes_flag=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -y|--yes) yes_flag=1; shift ;;
      *)
        if [[ -z "$id" ]]; then id="$1"; fi
        shift ;;
    esac
  done

  [[ -z "$id" ]] && { echo "bb pr close: missing PR id" >&2; return 1 }

  if [[ "$yes_flag" -eq 0 ]]; then
    if _bb_is_interactive; then
      printf "⚠ Declining PR #$id is PERMANENT and cannot be undone. Continue? [y/N]: "; read -r confirm
      [[ "$confirm" != "y" && "$confirm" != "Y" ]] && { echo "Aborted."; return 0 }
    else
      echo "bb pr close: --yes flag is required in non-interactive mode (decline is permanent and cannot be undone)" >&2; return 1
    fi
  fi

  local result state
  result=$(_bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/decline" "{}")
  state=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.state // empty')
  [[ "$state" == "DECLINED" ]] && echo "✓ PR #$id closed (declined)" || { echo "✗ Failed:" >&2; printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1 }
}

# ── bb pr reopen ─────────────────────────────────────────────────────────────────
_bb_pr_reopen() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="$1"
  [[ -z "$id" ]] && { echo "bb pr reopen: missing PR id" >&2; return 1 }
  local result state
  result=$(_bb_api PUT "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id" '{"state":"OPEN"}')
  state=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.state // empty')
  [[ "$state" == "OPEN" ]] && echo "✓ PR #$id reopened" || { echo "✗ Failed:" >&2; printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1 }
}

# ── bb pr merge ──────────────────────────────────────────────────────────────────
_bb_pr_merge() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="" yes_flag=0 strategy="merge_commit"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -y|--yes)   yes_flag=1; shift ;;
      --squash)   strategy="squash"; shift ;;
      --rebase)   strategy="fast_forward"; shift ;;
      --merge)    strategy="merge_commit"; shift ;;
      *)
        if [[ -z "$id" ]]; then id="$1"; fi
        shift ;;
    esac
  done

  [[ -z "$id" ]] && { echo "bb pr merge: missing PR id" >&2; return 1 }

  if [[ "$yes_flag" -eq 0 ]]; then
    if _bb_is_interactive; then
      printf "Merge PR #$id? [y/N]: "; read -r confirm
      [[ "$confirm" != "y" && "$confirm" != "Y" ]] && { echo "Aborted."; return 0 }
    else
      echo "bb pr merge: --yes flag is required in non-interactive mode (merge is irreversible)" >&2; return 1
    fi
  fi

  local result state
  result=$(_bb_api POST "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/merge" \
    "$("$_BB_JQ" -n --arg s "$strategy" '{merge_strategy:$s, close_source_branch:true}')")
  state=$(printf '%s\n' "$result" | "$_BB_JQ" -r '.state // empty')
  [[ "$state" == "MERGED" ]] && echo "✓ PR #$id merged" || { echo "✗ Merge failed:" >&2; printf '%s\n' "$result" | "$_BB_JQ" . >&2; return 1 }
}

# ── bb pr activity ───────────────────────────────────────────────────────────────
_bb_pr_activity() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local id="" limit=50

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -L|--limit) limit="$2"; shift 2 ;;
      *)
        if [[ -z "$id" ]]; then id="$1"; fi
        shift ;;
    esac
  done

  [[ -z "$id" ]] && { echo "bb pr activity: missing PR id" >&2; return 1 }
  _bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests/$id/activity?pagelen=${limit}" \
    | "$_BB_JQ" -r '.values | reverse[] |
        if .comment then
          "[" + .comment.created_on[0:10] + "] 💬 " + .comment.user.display_name + ": " + (.comment.content.raw // "" | .[0:120]),
          ""
        elif .update then
          "[" + .update.date[0:10] + "] 🔄 " + .update.author.display_name + ": " + .update.state,
          ""
        elif .approval then
          "[" + .approval.date[0:10] + "] ✅ " + .approval.user.display_name + " approved",
          ""
        else empty end'
}

# ── bb repo list ─────────────────────────────────────────────────────────────────
_bb_repo_list() {
  _bb_load_creds || return 1
  local json_mode=0 limit=50

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)     json_mode=1; shift ;;
      -L|--limit) limit="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE?pagelen=${limit}&sort=-updated_on")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.values'
    return 0
  fi

  local count
  count=$(printf '%s\n' "$result" | "$_BB_JQ" '.values | length')
  [[ "$count" -eq 0 ]] && { echo "No repositories found."; return 0 }
  printf "%-45s %-15s %s\n" "REPO" "LANG" "UPDATED"
  printf '%0.s-' {1..80}; echo
  printf '%s\n' "$result" | "$_BB_JQ" -r '.values[] | [.slug, (if .language and .language != "" then .language else "-" end), .updated_on[0:10]] | @tsv' \
    | while IFS=$'\t' read -r slug lang updated; do
        printf "%-45s %-15s %s\n" "${slug:0:43}" "${lang:0:13}" "$updated"
      done
}

# ── bb repo view ─────────────────────────────────────────────────────────────────
_bb_repo_view() {
  _bb_load_creds || return 1
  local slug="" json_mode=0 web_flag=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)   json_mode=1; shift ;;
      -w|--web) web_flag=1; shift ;;
      *)
        if [[ -z "$slug" ]]; then slug="$1"; fi
        shift ;;
    esac
  done

  if [[ -z "$slug" ]]; then _bb_require_repo || return 1; slug="$_BB_SLUG"; fi

  if [[ "$web_flag" -eq 1 ]]; then
    open "https://bitbucket.org/$BB_WORKSPACE/$slug"
    return 0
  fi

  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE/$slug")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.'
    return 0
  fi

  printf '%s\n' "$result" | "$_BB_JQ" -r '
    if .type == "error" then "✗ " + .error.message
    else
      "\nRepo    : \(.full_name)",
      "Language: \(.language // "-")",
      "Private : \(.is_private)",
      "Created : \(.created_on[0:10])",
      "Updated : \(.updated_on[0:10])",
      "Clone   : \(.links.clone[] | select(.name=="ssh") | .href)",
      "URL     : \(.links.html.href)",
      if .description and .description != "" then "\nDescription: \(.description)" else "" end,
      ""
    end'
}

# ── bb repo clone ────────────────────────────────────────────────────────────────
_bb_repo_clone() {
  _bb_load_creds || return 1
  local input="$1"
  [[ -z "$input" ]] && { printf "bb repo clone: missing repo slug\nUsage: bb repo clone [workspace/]<slug>\n" >&2; return 1 }
  local workspace="$BB_WORKSPACE" slug="$input"
  if [[ "$input" == */* ]]; then
    workspace="${input%%/*}"
    slug="${input#*/}"
  fi
  local ssh_url
  ssh_url=$(_bb_api GET "/repositories/$workspace/$slug" \
    | "$_BB_JQ" -r '.links.clone[] | select(.name=="ssh") | .href // empty')
  [[ -z "$ssh_url" ]] && { echo "✗ Repo '$slug' not found in workspace $workspace" >&2; return 1 }
  echo "Cloning $ssh_url"
  git clone "$ssh_url"
}

# ── bb branch list ───────────────────────────────────────────────────────────────
_bb_branch_list() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local json_mode=0 limit=50

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)     json_mode=1; shift ;;
      -L|--limit) limit="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/refs/branches?pagelen=${limit}&sort=-target.date")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.values'
    return 0
  fi

  printf '%s\n' "$result" | "$_BB_JQ" -r '.values[] | [.target.date[0:10], .name, (.target.author.user.display_name // "")] | @tsv' \
    | while IFS=$'\t' read -r date name author; do
        printf "%s  %-50s  %s\n" "$date" "$name" "$author"
      done
}

# ── bb search repos ──────────────────────────────────────────────────────────────
_bb_search_repos() {
  _bb_load_creds || return 1
  local json_mode=0 limit=25 query_args=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)     json_mode=1; shift ;;
      -L|--limit) limit="$2"; shift 2 ;;
      *) query_args+=("$1"); shift ;;
    esac
  done

  local query="${query_args[*]}"
  [[ -z "$query" ]] && { echo "bb search repos: missing query" >&2; return 1 }
  local encoded
  encoded=$("$_BB_PY" -c "import urllib.parse,sys; print(urllib.parse.quote('name~\"'+sys.argv[1]+'\"'))" "$query")
  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE?q=${encoded}&pagelen=${limit}&sort=-updated_on")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.values'
    return 0
  fi

  printf "%-45s %-15s %s\n" "REPO" "LANG" "UPDATED"
  printf '%0.s-' {1..80}; echo
  printf '%s\n' "$result" | "$_BB_JQ" -r '.values[] | [.slug, (if .language and .language != "" then .language else "-" end), .updated_on[0:10]] | @tsv' \
    | while IFS=$'\t' read -r slug lang updated; do
        printf "%-45s %-15s %s\n" "${slug:0:43}" "${lang:0:13}" "$updated"
      done
}

# ── bb search prs ────────────────────────────────────────────────────────────────
_bb_search_prs() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local json_mode=0 limit=25 query_args=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json)     json_mode=1; shift ;;
      -L|--limit) limit="$2"; shift 2 ;;
      *) query_args+=("$1"); shift ;;
    esac
  done

  local query="${query_args[*]}"
  [[ -z "$query" ]] && { echo "bb search prs: missing query" >&2; return 1 }
  local encoded
  encoded=$("$_BB_PY" -c "import urllib.parse,sys; print(urllib.parse.quote('title~\"'+sys.argv[1]+'\" AND state=\"OPEN\"'))" "$query")
  local result
  result=$(_bb_api GET "/repositories/$BB_WORKSPACE/$_BB_SLUG/pullrequests?q=${encoded}&pagelen=${limit}")

  if [[ "$json_mode" -eq 1 ]]; then
    printf '%s\n' "$result" | "$_BB_JQ" '.values'
    return 0
  fi

  printf "%-6s %-20s %-35s %s\n" "ID" "AUTHOR" "BRANCH" "TITLE"
  printf '%0.s-' {1..95}; echo
  printf '%s\n' "$result" | "$_BB_JQ" -r '.values[] | [(.id|tostring), .author.display_name, .source.branch.name, .title] | @tsv' \
    | while IFS=$'\t' read -r id author branch title; do
        printf "%-6s %-20s %-35s %s\n" "$id" "${author:0:18}" "${branch:0:33}" "${title:0:50}"
      done
}

# ── bb browse ────────────────────────────────────────────────────────────────────
_bb_browse() {
  _bb_load_creds || return 1
  _bb_require_repo || return 1
  local web_flag=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --web) web_flag=1; shift ;;
      *) shift ;;
    esac
  done

  local branch url
  branch=$(_bb_current_branch)
  if [[ -n "$branch" && "$branch" != "HEAD" ]]; then
    url="https://bitbucket.org/$BB_WORKSPACE/$_BB_SLUG/branch/$branch"
  else
    url="https://bitbucket.org/$BB_WORKSPACE/$_BB_SLUG"
  fi

  if [[ "$web_flag" -eq 1 ]]; then
    open "$url"
  else
    echo "$url"
  fi
}

# ── bb api ───────────────────────────────────────────────────────────────────────
_bb_api_passthrough() {
  _bb_load_creds || return 1
  local method="${(U)1}"
  local path="$2"
  local body="$3"
  [[ -z "$path" ]] && { echo "Usage: bb api <GET|POST|PUT|DELETE> <path> [json_body]" >&2; return 1 }
  [[ "$path" != /* ]] && path="/$path"
  local response
  response=$(_bb_api "$method" "$path" "$body")
  echo "$response" | "$_BB_JQ" . 2>/dev/null || echo "$response"
}

# ── bb help ──────────────────────────────────────────────────────────────────────
_bb_help() {
  cat <<'EOF'
bb — Bitbucket CLI (gh-compatible)

USAGE
  bb <command> <subcommand> [flags]

GLOBAL FLAGS
  --json              Output raw JSON (supported by list/view/checks/search commands)
  -L, --limit <n>     Limit number of results (supported by list/search/comments/activity)

SETUP
  bb setup                            Interactive credential setup (run anytime to reconfigure)
  bb auth status                      Verify token and show logged-in user

PULL REQUESTS
  bb pr create [-t title] [-b base] [-d description] [-F body-file]
                                      Create PR from current branch
                                      -t/--title required in non-interactive mode
                                      -b/--base defaults to repo default branch
                                      -F/--body-file reads description from file
  bb pr list [--json] [-L limit]      List open PRs in current repo
  bb pr status                        PRs you created + awaiting your review
  bb pr view <id> [--json] [-c] [-w]  View PR details
                                      -c/--comments show PR comments
                                      -w/--web open PR in browser
                                      -L/--limit with -c to limit comments
  bb pr edit <id> [-t title] [-d desc]  Update PR title or description
  bb pr diff <id>                     View PR diff (outputs to stdout)
  bb pr checkout <id>                 Fetch and checkout PR branch locally
  bb pr checks <id> [--json]          Show pipeline/CI status for a PR
  bb pr comment <id> [-m message]     Add a comment (-m required non-interactively)
  bb pr approve <id>                  Approve a PR
  bb pr changes <id> [-m reason]      Request changes (comment optional)
  bb pr merge <id> [--yes] [--squash|--rebase|--merge]
                                      Merge a PR
                                      --yes/-y skip confirmation
                                      --squash use squash strategy
                                      --rebase use fast-forward/rebase strategy
                                      --merge  use merge commit (default)
                                      Non-interactive mode REQUIRES --yes
  bb pr close <id> [--yes]            Decline/close a PR (PERMANENT — requires --yes non-interactively)
  bb pr reopen <id>                   Reopen a declined PR
  bb pr activity <id> [-L limit]      Full activity log (comments, approvals, updates)

REPOS
  bb repo list [--json] [-L limit]    List all repos in workspace
  bb repo view [slug] [--json] [-w]   View repo details (current repo if no slug)
                                      -w/--web open repo in browser
  bb repo clone <slug>                Clone a repo from the workspace

BRANCHES
  bb branch list [--json] [-L limit]  List branches in current repo

SEARCH
  bb search repos <query> [--json] [-L limit]
                                      Search repos by name
  bb search prs <query> [--json] [-L limit]
                                      Search open PRs by title

UTILS
  bb browse [--web]                   Print current branch URL (--web opens browser)
  bb api <GET|POST|PUT|DELETE> <path>  Raw API passthrough (pretty-prints JSON)

EOF
}

# ── Dispatcher ───────────────────────────────────────────────────────────────────
bb() {
  local cmd="$1"; shift
  case "$cmd" in
    setup) _bb_setup ;;
    auth)
      case "$1" in
        status) _bb_auth_status ;;
        *) echo "bb auth: unknown subcommand '$1'" >&2; return 1 ;;
      esac ;;
    pr)
      local sub="$1"; shift
      if [[ $# -gt 0 && "$1" =~ ^https?://bitbucket\.org/([^/]+)/([^/]+)/pull-requests/([0-9]+) ]]; then
        _BB_URL_WORKSPACE="${match[1]}"
        _BB_URL_SLUG="${match[2]}"
        set -- "${match[3]}" "${@:2}"
      else
        _BB_URL_WORKSPACE=""
        _BB_URL_SLUG=""
      fi
      case "$sub" in
        create)   _bb_pr_create   "$@" ;;
        list)     _bb_pr_list     "$@" ;;
        status)   _bb_pr_status   "$@" ;;
        view)     _bb_pr_view     "$@" ;;
        edit)     _bb_pr_edit     "$@" ;;
        diff)     _bb_pr_diff     "$@" ;;
        checkout) _bb_pr_checkout "$@" ;;
        checks)   _bb_pr_checks   "$@" ;;
        comment)  _bb_pr_comment  "$@" ;;
        approve)  _bb_pr_approve  "$@" ;;
        changes)  _bb_pr_changes  "$@" ;;
        merge)    _bb_pr_merge    "$@" ;;
        close)    _bb_pr_close    "$@" ;;
        reopen)   _bb_pr_reopen   "$@" ;;
        activity) _bb_pr_activity "$@" ;;
        *) echo "bb pr: unknown subcommand '$sub'" >&2; return 1 ;;
      esac ;;
    repo)
      local sub="$1"; shift
      case "$sub" in
        list)   _bb_repo_list   "$@" ;;
        view)   _bb_repo_view   "$@" ;;
        clone)  _bb_repo_clone  "$@" ;;
        *) echo "bb repo: unknown subcommand '$sub'" >&2; return 1 ;;
      esac ;;
    branch)
      case "$1" in
        list) shift; _bb_branch_list "$@" ;;
        *) echo "bb branch: unknown subcommand '$1'" >&2; return 1 ;;
      esac ;;
    search)
      local sub="$1"; shift
      case "$sub" in
        repos) _bb_search_repos "$@" ;;
        prs)   _bb_search_prs   "$@" ;;
        *) echo "bb search: unknown subcommand '$sub'" >&2; return 1 ;;
      esac ;;
    browse) _bb_browse   "$@" ;;
    api)    _bb_api_passthrough "$@" ;;
    help|--help|-h|"") _bb_help ;;
    *) echo "bb: unknown command '$cmd'. Run 'bb help' for usage." >&2; return 1 ;;
  esac
}
