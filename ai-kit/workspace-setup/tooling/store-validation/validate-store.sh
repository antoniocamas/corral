#!/usr/bin/env bash
# validate-store.sh — the one check both ends of the phase crossing apply to a store.
#
# Usage: validate-store.sh <workspace-type-dir> <workspace-root>
#
# <workspace-type-dir> is one ai-kit/workspace-setup/<workspace-type-identifier>/ folder.
# <workspace-root> is the directory every stored path is relative to. **Both are required.** The
# root was optional once, and half the check went quietly missing whenever a caller left it out —
# which is the same thing as a check that did not run being read as a pass.
#
# Two questions, and the store is valid only if both hold:
#
#   Is the shape right — the keys the contract requires, no retired key, every value in its
#   set, every type as documented. store-schema.jq beside this file states those rules.
#
#   Does what it names exist — the stored level and every stored path resolve to a directory,
#   every flagged proposal and every reconciled track has its file, every stored AGENTS.md edit
#   belongs to a repository or subproject the manifest carries, and this shape has exactly one
#   home in the workspace.
#
# Exit 0 and one line on stdout when the store is clean; exit 1 after naming every violation on
# stderr when it is not — every check runs, so a caller correcting the store sees all of it at
# once rather than one gap per run. Exit 2 when the check itself could not be made (no jq, no
# store, no schema, no workspace root): a check that did not run is never a pass.
#
# **This script reaches nothing outside its own directory.** It has two homes — the phase-2
# tooling's, and the onboarding skill's, which holds a symlink to it and one to its schema — and
# the second has no lib/ beside it. So it sources nothing, and resolves its schema as its own
# sibling, which holds in both homes without it knowing which one it is in. The slug rule it
# needs is stated in that schema for the same reason.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCHEMA="$SCRIPT_DIR/store-schema.jq"

store="${1:-}"
workspace_root="${2:-}"

if [ -z "$store" ] || [ -z "$workspace_root" ]; then
  echo "Usage: validate-store.sh <workspace-type-dir> <workspace-root>" >&2
  echo "Both are required: without the workspace root, nothing the store names can be checked to exist." >&2
  exit 2
fi
if [ ! -d "$workspace_root" ]; then
  echo "Fail: the workspace root '$workspace_root' is not a directory." >&2
  exit 2
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "Fail: jq is required to read manifest.json and is not on PATH." >&2
  exit 2
fi
if [ ! -f "$SCHEMA" ]; then
  echo "Fail: the store schema is not beside this script (looked for '$SCHEMA')." >&2
  exit 2
fi

manifest="$store/manifest.json"
if [ ! -d "$store" ]; then
  echo "Fail: no store directory at '$store'." >&2
  exit 2
fi
if [ ! -f "$manifest" ]; then
  echo "Fail: no manifest.json under '$store'." >&2
  exit 1
fi
if ! jq empty "$manifest" 2>/dev/null; then
  echo "Fail: '$manifest' is not valid JSON." >&2
  exit 1
fi

if ! findings="$(jq -r -f "$SCHEMA" "$manifest")"; then
  echo "Fail: the store schema could not be applied to '$manifest'." >&2
  exit 2
fi

violations=()
slugs=()
type_id=""

while IFS=$'\t' read -r kind first second; do
  [ -n "$kind" ] || continue
  case "$kind" in
    V)
      violations+=("$first")
      ;;
    L)
      level="$first"
      [ "$level" != "." ] || level=""
      if [ ! -d "$workspace_root${level:+/$level}" ]; then
        violations+=("the stored level '$first' names no directory under '$workspace_root'")
      fi
      ;;
    D)
      path="$first"
      [ "$path" != "." ] || path=""
      if [ ! -d "$workspace_root${path:+/$path}" ]; then
        violations+=("stored path '$first' names no directory under '$workspace_root'")
      fi
      ;;
    F)
      [ -f "$store/$first" ] || violations+=("$second")
      ;;
    S)
      slugs+=("$first")
      ;;
    I)
      type_id="$first"
      ;;
  esac
done <<< "$findings"

# An accepted AGENTS.md creation or edit is stored per repository or subproject, named by its
# slug; one no stored path derives has nowhere to be applied.
if [ -d "$store/agents-md-edits" ]; then
  for edit in "$store"/agents-md-edits/*.md; do
    [ -f "$edit" ] || continue
    stem="$(basename "$edit" .md)"
    known="false"
    for s in ${slugs[@]+"${slugs[@]}"}; do
      if [ "$s" = "$stem" ]; then
        known="true"
        break
      fi
    done
    if [ "$known" != "true" ]; then
      violations+=("agents-md-edits/$stem.md names no repository or subproject the manifest carries")
    fi
  done
fi

# An accepted identity summary is stored per repository or subproject, named by its slug, for
# phase 2 to place in that repository's ai-kit; one no stored path derives has nowhere to go.
if [ -d "$store/identities" ]; then
  for identity in "$store"/identities/*.md; do
    [ -f "$identity" ] || continue
    stem="$(basename "$identity" .md)"
    known="false"
    for s in ${slugs[@]+"${slugs[@]}"}; do
      if [ "$s" = "$stem" ]; then
        known="true"
        break
      fi
    done
    if [ "$known" != "true" ]; then
      violations+=("identities/$stem.md names no repository or subproject the manifest carries")
    fi
  done
fi

# One shape, one home: the leading repository the Onboarder named holds this shape's store and
# no other repository does, so the shape's decisions cannot come to disagree between copies.
if [ -n "$type_id" ]; then
  homes="$(find "$workspace_root" -type d -path "*/ai-kit/workspace-setup/$type_id" 2>/dev/null | sort)"
  home_count="$(printf '%s' "$homes" | grep -c . || true)"
  if [ "$home_count" -gt 1 ]; then
    violations+=("the shape '$type_id' is stored in $home_count places, and a shape has one home: $(printf '%s' "$homes" | tr '\n' ' ')")
  fi
fi

if [ "${#violations[@]}" -gt 0 ]; then
  for violation in "${violations[@]}"; do
    echo "Fail: $violation" >&2
  done
  exit 1
fi

echo "Store validates: $store"
