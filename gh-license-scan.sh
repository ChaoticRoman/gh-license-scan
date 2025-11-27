#!/usr/bin/env bash
# gh-license-scan.sh
# Requires: gh (GitHub CLI), jq, base64
# Lists all repos for a given user and reports any files whose basename matches "license*"
# (case-insensitive). Optionally, adds a LICENSE file with provided content to repos that
# have no license* file.
#
# Usage:
#   gh-license-scan.sh USERNAME [--add /path/to/LICENSE] [--limit N] [--skip-forks] [--include-archived]
#
# Examples:
#   gh-license-scan.sh octocat
#   gh-license-scan.sh my-username --add ./LICENSE
#   gh-license-scan.sh orgname --limit 200 --skip-forks
#
# Notes:
# - You must be authenticated with gh and have push access to repos to add a license.
# - The --add option creates a file named "LICENSE" at the repository root on the default branch.

set -euo pipefail

usage() {
  echo "Usage: $(basename "$0") USERNAME [--add /path/to/LICENSE] [--limit N] [--skip-forks] [--include-archived]"
  exit 1
}

command -v gh >/dev/null 2>&1 || { echo "Error: gh not found in PATH."; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "Error: jq not found in PATH."; exit 1; }
command -v base64 >/dev/null 2>&1 || { echo "Error: base64 not found in PATH."; exit 1; }

if [[ $# -lt 1 ]]; then usage; fi

OWNER=""
ADD_FILE=""
ADD_B64=""
LIMIT="1000"
SKIP_FORKS=0
INCLUDE_ARCHIVED=0

OWNER="$1"; shift || true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --add)
      [[ $# -ge 2 ]] || { echo "Error: --add requires a file path."; exit 1; }
      ADD_FILE="$2"
      shift 2
      ;;
    --limit|-L)
      [[ $# -ge 2 ]] || { echo "Error: --limit requires a number."; exit 1; }
      LIMIT="$2"
      shift 2
      ;;
    --skip-forks)
      SKIP_FORKS=1
      shift
      ;;
    --include-archived)
      INCLUDE_ARCHIVED=1
      shift
      ;;
    -h|--help)
      usage
      ;;
    *)
      echo "Unknown argument: $1"
      usage
      ;;
  esac
done

if [[ -n "$ADD_FILE" ]]; then
  [[ -r "$ADD_FILE" ]] || { echo "Error: Cannot read license file: $ADD_FILE"; exit 1; }
  if base64 --help 2>&1 | grep -q '\-w'; then
    ADD_B64="$(base64 -w 0 "$ADD_FILE")"
  else
    # macOS/BSD base64 lacks -w
    ADD_B64="$(base64 < "$ADD_FILE" | tr -d '\n')"
  fi
fi

# Fetch repositories
# Fields: nameWithOwner, defaultBranchRef.name, archived, fork
REPOS_JSON="$(gh repo list "$OWNER" --limit "$LIMIT" --json nameWithOwner,defaultBranchRef,isArchived,isFork 2>/dev/null)" || {
  echo "Error: Failed to list repos for user: $OWNER"
  exit 1
}

echo "Scanning up to $LIMIT repositories for user: $OWNER"
echo

# Iterate through repos
echo "$REPOS_JSON" | jq -c '.[]' | while read -r repo; do
  NWO="$(echo "$repo" | jq -r '.nameWithOwner')"
  BRANCH="$(echo "$repo" | jq -r '.defaultBranchRef.name // empty')"
  ARCHIVED="$(echo "$repo" | jq -r '.isArchived')"
  FORK="$(echo "$repo" | jq -r '.isFork')"

  if [[ "$ARCHIVED" == "true" && "$INCLUDE_ARCHIVED" -ne 1 ]]; then
    echo "$NWO: archived (skipped)"
    continue
  fi
  if [[ "$FORK" == "true" && "$SKIP_FORKS" -eq 1 ]]; then
    echo "$NWO: fork (skipped)"
    continue
  fi
  if [[ -z "$BRANCH" || "$BRANCH" == "null" ]]; then
    echo "$NWO: no default branch (skipped)"
    continue
  fi

  # Get full tree of default branch
  TREE_JSON="$(gh api -H "Accept: application/vnd.github+json" "repos/$NWO/git/trees/$BRANCH?recursive=1" 2>/dev/null || true)"
  if [[ -z "$TREE_JSON" ]] || [[ "$(echo "$TREE_JSON" | jq -r '.tree | type' 2>/dev/null)" != "array" ]]; then
    echo "$NWO: failed to fetch tree for $BRANCH"
    continue
  fi

  # Find files whose basename matches case-insensitive /^license.*/
  LICENSE_PATHS="$(echo "$TREE_JSON" \
    | jq -r '.tree[]? | select(.type=="blob") | .path | select(test("(^|/)(license[^/]*$)"; "i"))')"

  if [[ -n "$LICENSE_PATHS" ]]; then
    echo "$NWO:"
    # Print full repository paths to license files
    while IFS= read -r p; do
      [[ -n "$p" ]] && echo "  $p"
    done <<< "$LICENSE_PATHS"
  else
    echo "$NWO: NO LICENSE FILES FOUND"
    if [[ -n "$ADD_B64" ]]; then
      # Attempt to add a LICENSE file at repo root on default branch
      ADD_OUTPUT="$(gh api -X PUT \
        -H "Accept: application/vnd.github+json" \
        "repos/$NWO/contents/LICENSE.md" \
        -f message="Add license" \
        -f content="$ADD_B64" \
        -f branch="$BRANCH" 2>&1 || true)"
      if echo "$ADD_OUTPUT" | grep -qi '"content"'; then
        echo "  Added LICENSE.md on branch $BRANCH"
      else
        echo "  Failed to add LICENSE: $(echo "$ADD_OUTPUT" | tr '\n' ' ' | sed 's/  */ /g')"
      fi
    fi
  fi
done

exit 0
