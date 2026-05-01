#!/usr/bin/env zsh
# test_bb.sh — Read-only test harness for the bb CLI
#
# Tests ONLY read-only commands. No write/update/delete operations.
# Safe to run anytime without affecting any PRs, repos, or shared systems.
#
# Usage:
#   zsh tests/test_bb.sh
#
# Prerequisites:
#   - Valid credentials (run 'bb setup' first)
#   - Must be run from inside a Bitbucket repo (or set TEST_REPO_DIR below)
#
# Excluded commands (all write/modify operations — NEVER tested here):
#   bb pr create, bb pr edit, bb pr comment, bb pr approve, bb pr changes,
#   bb pr merge, bb pr close, bb pr reopen, bb pr checkout,
#   bb repo clone, bb api POST/PUT/DELETE

# ── Configuration ───────────────────────────────────────────────────────────────
# Update these values for your workspace before running
TEST_REPO_DIR="${TEST_REPO_DIR:-}"              # Path to a cloned Bitbucket repo
TEST_PR_ID="${TEST_PR_ID:-}"                     # An existing open PR id
TEST_SEARCH_QUERY="${TEST_SEARCH_QUERY:-}"       # A repo name to search for
TEST_PR_SEARCH="${TEST_PR_SEARCH:-}"             # A PR title keyword to search for
TEST_EXPLICIT_SLUG="${TEST_EXPLICIT_SLUG:-}"     # A known repo slug

# ── Validation ──────────────────────────────────────────────────────────────────
if [[ -z "$TEST_REPO_DIR" || -z "$TEST_PR_ID" ]]; then
  echo ""
  echo "  test_bb.sh requires configuration. Set these environment variables:"
  echo ""
  echo "    export TEST_REPO_DIR=/path/to/a/bitbucket/repo"
  echo "    export TEST_PR_ID=123"
  echo "    export TEST_SEARCH_QUERY=myrepo"
  echo "    export TEST_PR_SEARCH=keyword"
  echo "    export TEST_EXPLICIT_SLUG=myrepo"
  echo ""
  echo "  Or edit the variables at the top of this file."
  exit 1
fi

# ── Setup ───────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${0}")" && pwd)"
source "$SCRIPT_DIR/../bb.sh"

PASS=0
FAIL=0

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
NC='\033[0m'

run_test() {
  local name="$1"
  local cmd="$2"
  local validate="$3"

  printf "${CYAN}TEST: %-55s${NC} " "$name"

  local output exit_code
  output=$(eval "$cmd" 2>&1) && exit_code=0 || exit_code=$?

  local passed=false

  case "$validate" in
    exit_ok)
      [[ $exit_code -eq 0 ]] && passed=true
      ;;
    nonzero_output)
      [[ $exit_code -eq 0 && -n "$output" ]] && passed=true
      ;;
    contains:*)
      local expected="${validate#contains:}"
      [[ $exit_code -eq 0 ]] && echo "$output" | grep -q "$expected" && passed=true
      ;;
    json)
      [[ $exit_code -eq 0 ]] && echo "$output" | jq . > /dev/null 2>&1 && passed=true
      ;;
    json_array)
      [[ $exit_code -eq 0 ]] && echo "$output" | head -c 1 | grep -q '\[' && passed=true
      ;;
    json_object)
      [[ $exit_code -eq 0 ]] && echo "$output" | head -c 1 | grep -q '{' && passed=true
      ;;
    url)
      [[ $exit_code -eq 0 ]] && echo "$output" | grep -qE '^https?://' && passed=true
      ;;
    expect_error)
      [[ $exit_code -ne 0 ]] && passed=true
      ;;
  esac

  if $passed; then
    printf "${GREEN}PASS${NC}\n"
    ((PASS++))
  else
    printf "${RED}FAIL${NC}  (exit=$exit_code, output=${output:0:100})\n"
    ((FAIL++))
  fi
}

# ── Enter test repo ─────────────────────────────────────────────────────────────
cd "$TEST_REPO_DIR" || { echo "Cannot cd to $TEST_REPO_DIR" >&2; exit 1; }

echo ""
echo "════════════════════════════════════════════════════════════════════════"
echo "  bb CLI — Read-Only Test Suite"
echo "  Repo: $TEST_REPO_DIR"
echo "  Test PR: #$TEST_PR_ID"
echo "════════════════════════════════════════════════════════════════════════"
echo ""

# ── Auth ────────────────────────────────────────────────────────────────────────
echo "${YELLOW}── Auth ──${NC}"
run_test "bb auth status" \
  "bb auth status" \
  "contains:Authenticated"

# ── Help ────────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Help ──${NC}"
run_test "bb help" \
  "bb help" \
  "contains:PULL REQUESTS"

# ── PR List ─────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── PR List ──${NC}"
run_test "bb pr list (default)" \
  "bb pr list" \
  "exit_ok"

run_test "bb pr list --json" \
  "bb pr list --json" \
  "json_array"

run_test "bb pr list -L 2" \
  "bb pr list --json -L 2 | jq 'length <= 2'" \
  "contains:true"

# ── PR Status ───────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── PR Status ──${NC}"
run_test "bb pr status" \
  "bb pr status" \
  "contains:PRs you created"

# ── PR View ─────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── PR View ──${NC}"
run_test "bb pr view $TEST_PR_ID (default)" \
  "bb pr view $TEST_PR_ID" \
  "contains:PR #$TEST_PR_ID"

run_test "bb pr view $TEST_PR_ID --json" \
  "bb pr view $TEST_PR_ID --json" \
  "json_object"

run_test "bb pr view $TEST_PR_ID -c (comments)" \
  "bb pr view $TEST_PR_ID -c" \
  "exit_ok"

# ── PR Diff ─────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── PR Diff ──${NC}"
run_test "bb pr diff $TEST_PR_ID" \
  "bb pr diff $TEST_PR_ID | head -5" \
  "nonzero_output"

# ── PR Checks ───────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── PR Checks ──${NC}"
run_test "bb pr checks $TEST_PR_ID (default)" \
  "bb pr checks $TEST_PR_ID" \
  "nonzero_output"

run_test "bb pr checks $TEST_PR_ID --json" \
  "bb pr checks $TEST_PR_ID --json" \
  "json"

# ── PR Activity ─────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── PR Activity ──${NC}"
run_test "bb pr activity $TEST_PR_ID" \
  "bb pr activity $TEST_PR_ID" \
  "exit_ok"

# ── Repo List ───────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Repo List ──${NC}"
run_test "bb repo list -L 3" \
  "bb repo list -L 3" \
  "contains:REPO"

run_test "bb repo list --json" \
  "bb repo list --json -L 3" \
  "json_array"

# ── Repo View ───────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Repo View ──${NC}"
run_test "bb repo view (current)" \
  "bb repo view" \
  "contains:Repo"

run_test "bb repo view --json" \
  "bb repo view --json" \
  "json_object"

if [[ -n "$TEST_EXPLICIT_SLUG" ]]; then
  run_test "bb repo view <slug>" \
    "bb repo view $TEST_EXPLICIT_SLUG" \
    "contains:Repo"
fi

# ── Branch List ─────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Branch List ──${NC}"
run_test "bb branch list -L 3" \
  "bb branch list -L 3" \
  "nonzero_output"

run_test "bb branch list --json" \
  "bb branch list --json -L 3" \
  "json_array"

# ── Search ──────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Search ──${NC}"
if [[ -n "$TEST_SEARCH_QUERY" ]]; then
  run_test "bb search repos '$TEST_SEARCH_QUERY'" \
    "bb search repos $TEST_SEARCH_QUERY" \
    "contains:REPO"

  run_test "bb search repos --json" \
    "bb search repos $TEST_SEARCH_QUERY --json" \
    "json_array"
fi

if [[ -n "$TEST_PR_SEARCH" ]]; then
  run_test "bb search prs '$TEST_PR_SEARCH'" \
    "bb search prs $TEST_PR_SEARCH" \
    "exit_ok"
fi

# ── Browse ──────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Browse ──${NC}"
run_test "bb browse (prints URL)" \
  "bb browse" \
  "url"

# ── API GET ─────────────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── API GET ──${NC}"
run_test "bb api GET /user" \
  "bb api GET /user" \
  "contains:display_name"

# ── Error Handling ──────────────────────────────────────────────────────────────
echo ""
echo "${YELLOW}── Error Handling ──${NC}"
run_test "bb pr view (no id)" \
  "bb pr view" \
  "expect_error"

run_test "bb pr diff (no id)" \
  "bb pr diff" \
  "expect_error"

run_test "bb unknown-command" \
  "bb nope" \
  "expect_error"

# ── Results ─────────────────────────────────────────────────────────────────────
echo ""
echo "════════════════════════════════════════════════════════════════════════"
printf "  Results: ${GREEN}%d passed${NC}, ${RED}%d failed${NC}\n" $PASS $FAIL
echo "════════════════════════════════════════════════════════════════════════"
echo ""

[[ $FAIL -eq 0 ]] && exit 0 || exit 1
