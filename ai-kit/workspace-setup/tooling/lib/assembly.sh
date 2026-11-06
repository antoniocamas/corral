#!/bin/bash
# lib/assembly.sh — shared functions for the phase-2 assembly scripts.
#
# Sourced by the orchestrator and per-vendor scripts; never executed directly.
#
# Requires jq for every manifest.json read below — a structured JSON parse, not a line
# scan. Fails loud with a clear message if jq is not on PATH; never falls back to a
# regex-over-JSON substitute.
#
# Phase 2 runs once per workspace and writes plain files: no section markers, no merge into an
# existing render. A previous render is detected by the orchestrator, which refuses to run over it
# unless told to --overwrite (see setup-ai-tools.sh); a re-run is never an in-place update.
#
# <slug> is a repository's or subproject's own manifest `path` (the workspace root, stored as ".",
# becomes "root"), with `/` replaced by `-` and lowercased. The same derivation names a level-slug
# (`reconciliations/<level-slug>-*.md`).

# The store's own validator, which read_phase1_store runs rather than restating. It lives beside
# the phase-2 scripts, not in this library, because the phase-1 skill runs the same script on the
# store it has just written — one definition of a valid store, applied at both ends of the
# crossing. STORE_VALIDATOR overrides the path for a caller whose tree is laid out differently.
ASSEMBLY_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STORE_VALIDATOR="${STORE_VALIDATOR:-$ASSEMBLY_LIB_DIR/../store-validation/validate-store.sh}"

# require_jq
#
# Fails loud with a clear message and a non-zero exit if jq is not on PATH. Every
# function below that reads manifest.json calls this first — a structured JSON parse
# is required; there is no regex-over-JSON fallback.
require_jq() {
  if ! command -v jq >/dev/null 2>&1; then
    echo "Fail: jq is required to read manifest.json and is not on PATH." >&2
    return 1
  fi
}

# slugify <path>
#
# Derives a slug from a manifest `path` value (or any level path in the same
# vocabulary): the workspace root — stored as "." and, in this library's own field
# vocabulary, sometimes carried as the empty string — becomes "root"; every other
# value has '/' replaced by '-' and is lowercased. Never a requirement/use-case/task
# identifier — only ever a filesystem-path-derived name.
#
# The "." mapping lives here and nowhere else, so that no caller can build a filename
# out of a bare "." (which would put a stored proposal at "proposals/..md").
slugify() {
  local path="$1"
  if [ -z "$path" ] || [ "$path" = "." ]; then
    echo "root"
    return 0
  fi
  echo "$path" | tr '/' '-' | tr '[:upper:]' '[:lower:]'
}

# detect_collisions <target-path> <declared-sources...>
#
# Two or more artifacts declared for the same target path collide. Called with the
# target path and every source that was declared for it (one call per target, after
# every source has been declared — never incrementally during install).
#
# Exit status: 0 when at most one source was declared for the target; 1 when more than
# one was, after printing every one of them so the caller sees both sources without
# re-scanning anything.
detect_collisions() {
  local target="$1"
  shift
  local sources=("$@")

  if [ "${#sources[@]}" -le 1 ]; then
    return 0
  fi

  echo "COLLISION: '$target' is claimed by ${#sources[@]} sources:" >&2
  local src
  for src in "${sources[@]}"; do
    echo "  - $src" >&2
  done
  return 1
}

# mechanism_for <group> <harness> [selected-harness...]
#
# The always-on mechanism <harness> uses, given the workspace's <group> and the harnesses
# this run selects. The one implementation of the rule
# references/harness-mechanisms.md states: nothing is read from the store here, and the
# store carries no mechanism for this to disagree with.
#
# [selected-harness...] is the run's whole selection; only whether it names antigravity
# changes the answer, since that harness's single mechanism is the shared AGENTS.md, which
# forces Kiro onto the same file and leaves Claude a link to it rather than a second
# render. Defaults to <harness> alone when none are named.
#
# Prints one of: kiro-steering, agents-md, claude-md, symlink.
#
# Fails loud, naming what it was given, on a harness no rule covers and on a group that is
# not one discovery assigns. Group D is the latter in practice: a dynamic workspace is
# stored as the A or B it was opened as, so a stored D names no shape to render and is
# never resolved to one here.
mechanism_for() {
  local group="$1"
  local harness="$2"
  shift 2
  local selected=("$@")
  [ "${#selected[@]}" -gt 0 ] || selected=("$harness")

  # The group's only job here is to reject the ones no shape renders. Which always-on file
  # Kiro uses no longer turns on the group: its own steering file (.kiro/steering/) is a valid
  # always-on surface at whatever level the tool directories occupy — a shared parent (B) as
  # much as a repository's own root (A, E1, E2). Only Antigravity's presence forces the shared
  # AGENTS.md, so that is the one input left below.
  case "$group" in
    A|B|E1|E2) ;;
    D)
      echo "Fail: group 'D' names no shape to render — a dynamic workspace is stored as the A or B it was opened as." >&2
      return 1
      ;;
    *)
      echo "Fail: unrecognized group '$group' — expected one of A, B, D, E1, E2." >&2
      return 1
      ;;
  esac

  local antigravity_selected="false"
  local h
  for h in "${selected[@]}"; do
    if [ "$h" = "antigravity" ]; then
      antigravity_selected="true"
      break
    fi
  done

  # Kiro's own mechanism, which the other two rules read off: its own steering file whenever
  # Antigravity is not selected to force the shared AGENTS.md. The group no longer gates this —
  # .kiro/steering/ is a valid always-on surface at a shared parent as much as at a repository
  # root.
  local kiro_mechanism="agents-md"
  if [ "$antigravity_selected" = "false" ]; then
    kiro_mechanism="kiro-steering"
  fi

  case "$harness" in
    kiro)
      echo "$kiro_mechanism"
      ;;
    antigravity)
      echo "agents-md"
      ;;
    claude)
      if [ "$kiro_mechanism" = "agents-md" ]; then
        echo "symlink"
      else
        echo "claude-md"
      fi
      ;;
    *)
      echo "Fail: no mechanism rule covers harness '$harness'." >&2
      return 1
      ;;
  esac
}

# read_shape <workspace-type-dir>
#
# Reads the two facts phase 1 stored about this workspace-type from the given
# ai-kit/workspace-setup/<workspace-type-identifier>/ folder: the group it resolved, and
# the level its tool directories occupy. Those are what a later run cannot rederive, the
# workspace no longer being guaranteed to look the same. Everything that follows from
# them — which mechanism each harness uses — is computed at use by mechanism_for, never
# read back out of the store.
#
# Prints two lines on success: the group, then the level (empty for the workspace root
# itself).
#
# Fails loud (non-zero, message naming the gap) if manifest.json is absent, is not valid
# JSON, carries no group or no level, or carries a group outside the set discovery
# assigns. A store written against an older shape fails as "no group" or "no level".
read_shape() {
  local workspace_type_dir="$1"
  local manifest="$workspace_type_dir/manifest.json"

  require_jq || return 1

  if [ ! -f "$manifest" ]; then
    echo "Fail: no manifest.json under '$workspace_type_dir'." >&2
    return 1
  fi
  if ! jq empty "$manifest" 2>/dev/null; then
    echo "Fail: '$manifest' is not valid JSON." >&2
    return 1
  fi
  if [ "$(jq -r 'has("group")' "$manifest")" != "true" ]; then
    echo "Fail: '$manifest' carries no 'group', so there is no shape to render." >&2
    return 1
  fi
  if [ "$(jq -r 'has("level")' "$manifest")" != "true" ]; then
    echo "Fail: '$manifest' carries no 'level', so there is no level to render at." >&2
    return 1
  fi

  local group level
  group="$(jq -r '.group' "$manifest")"
  level="$(jq -r '.level' "$manifest")"

  case "$group" in
    A|B|D|E1|E2) ;;
    *)
      echo "Fail: '$manifest' carries group '$group' — expected one of A, B, D, E1, E2." >&2
      return 1
      ;;
  esac

  echo "$group"
  echo "$level"
}

# render_target <mechanism> <level>
#
# Maps a mechanism to the file it lands in and how that file is written. A pure function
# of its two arguments: it reads no store, takes no harness and applies no rule — the rule
# is mechanism_for's, and the component that holds the run's harness selection is the only
# one that calls either (the orchestrator). A script that renders one file is told the
# path and the mode and needs to know nothing else.
#
# Prints one line: "<target-path> <render-mode>", where <render-mode> is one of:
#   copy      — one concept, written to its own file (kiro)
#   append    — every concept as a titled section, appended to the file (created with one H1 when
#               absent): the shared AGENTS.md, and Claude's own CLAUDE.md, laid out identically
#   symlink   — link the target at the level's AGENTS.md instead of rendering it
#
# Mechanism → (target path, render mode):
#   kiro-steering → <level>/.kiro/steering/<concept>.md, copy
#   agents-md     → <level>/AGENTS.md, append
#   claude-md     → <level>/CLAUDE.md, append
#   symlink       → <level>/CLAUDE.md, symlink (linked at <level>/AGENTS.md)
#
# An unrecognized mechanism is a loud failure. The concept argument is required only for
# kiro-steering.
render_target() {
  local mechanism="$1"
  local level="$2"
  local concept="${3:-}"

  local prefix=""
  if [ -n "$level" ]; then
    prefix="$level/"
  fi

  case "$mechanism" in
    kiro-steering)
      if [ -z "$concept" ]; then
        echo "Fail: kiro-steering renders one file per concept and needs the concept to name it." >&2
        return 1
      fi
      echo "${prefix}.kiro/steering/$(concept_file "$concept") copy"
      ;;
    agents-md)
      echo "${prefix}AGENTS.md append"
      ;;
    claude-md)
      echo "${prefix}CLAUDE.md append"
      ;;
    symlink)
      echo "${prefix}CLAUDE.md symlink"
      ;;
    *)
      echo "Fail: unrecognized mechanism '$mechanism' — no target path or render mode for it." >&2
      return 1
      ;;
  esac
}

# level_repositories_or_subprojects <workspace-type-dir> <level>
#
# Prints one manifest `repositories_or_subprojects` entry per line
# ("<path-or-placeholder>\t<verdict>\t<has_accepted_proposal>") for every repository or subproject this
# <level>'s routing file indexes — every repository or subproject whose own path sits **directly inside**
# <level>: at the workspace root (<level> = ""), every repository or subproject whose own path has no
# `/` at all (a Group A repository's own root, path ""; or, in Group B, each
# sibling repository's own root, e.g. "production-repo", "specs-repo"); at a nested
# level (<level> = "some/path"), every repository or subproject whose own path is exactly "some/path" or
# one path segment below it. This is what lets a level with more than one
# repository or subproject all be indexed by that one level's routing file, rather
# than only a repository or subproject whose own path equals the level
# exactly (which degenerates to the same set whenever a level holds exactly one
# repository or subproject sitting at its own root — the common Group A / single-nested-level case).
#
# An empty path (the workspace root's own entry, Group A) is printed as the literal
# placeholder "." — never a genuinely empty field: bash's `read` with a
# single-character IFS collapses two adjacent delimiters (an empty field) into one,
# silently shifting every field after it (reproduced directly: `printf
# 'a\t\tb\tc\n' | { IFS=$'\t' read -r w x y z; }` yields w=a x=b y=c z="", not
# x=""). Every caller reads the placeholder back and must convert "." to "" before
# using it as a real path.
level_repositories_or_subprojects() {
  local workspace_type_dir="$1"
  local level="$2"
  local manifest="$workspace_type_dir/manifest.json"

  require_jq || return 1
  jq -r --arg lvl "$level" '
    def is_direct_child(lvl):
      if lvl == "" then
        (. | index("/") | not)
      elif . == lvl then
        true
      elif (. | startswith(lvl + "/")) then
        ((. | ltrimstr(lvl + "/")) | index("/") | not)
      else
        false
      end;
    # The workspace root is stored as "." and named as "" by a caller reading it back,
    # so both spellings are normalised to "" before any comparison — the alternative is
    # every branch above testing for two values.
    ($lvl | if . == "." then "" else . end) as $l
    | .repositories_or_subprojects[]
    | (.path | if . == "." then "" else . end) as $p
    | select($p | is_direct_child($l))
    | [(if $p == "" then "." else $p end), .verdict, (.has_accepted_proposal | tostring)]
    | @tsv
  ' "$manifest"
}

# BOOTSTRAP_CONCEPTS — the ordered list of always-on concepts. Adding one is an entry here, a title
# in _concept_title and an `_assemble_concept_<lowercased-name>` emitter with the shared signature
# (.agents/rules/assembled-concepts.md).
BOOTSTRAP_CONCEPTS=(ROUTING BEHAVIORAL IDENTITY)

# _assemble_concept_routing <workspace-root> <workspace-type-dir> <level> <level-slug> <compliant-source>
#
# The routing concept's body. Reconciliation-aware: a
# reconciled level uses the one accepted file; otherwise the level's one compliant source
# applies to every compliant repository or subproject at once ("shared"), and a non-contract
# one contributes its accepted proposal. A fixed, shared <compliant-source> is this concept's
# own extra input; the other concepts read per-repository steering sources instead.
_assemble_concept_routing() {
  local workspace_root="$1" workspace_type_dir="$2" level="$3" level_slug="$4" compliant_source="$5"
  local manifest="$workspace_type_dir/manifest.json"
  local routing_mode
  routing_mode="$(jq -r --arg lvl "$level_slug" '.reconciliations[$lvl].routing // "none"' "$manifest")"

  if [ "$routing_mode" = "reconciled" ]; then
    local recon_file="$workspace_type_dir/reconciliations/${level_slug}-routing.md"
    if [ ! -f "$recon_file" ]; then
      echo "Fail: reconciliations.$level_slug.routing is 'reconciled' but '$recon_file' is missing." >&2
      return 1
    fi
    cat "$recon_file"
    return 0
  fi

  # "shared"/"none": repositories whose routing text is identical (every compliant one, and any
  # proposals that match) share one block, labelled with all of them.
  local entries
  entries="$(level_repositories_or_subprojects "$workspace_type_dir" "$level")" || return 1
  local many="false"
  [ "$(printf '%s\n' "$entries" | grep -c .)" -gt 1 ] && many="true"

  local -a bodies=() names=()
  local path verdict has_proposal
  while IFS=$'\t' read -r path verdict has_proposal; do
    [ -n "$path" ] || continue
    [ "$path" != "." ] || path=""
    local slug body
    slug="$(slugify "$path")"
    case "$verdict" in
      compliant|compliant-setup-not-run)
        body="$(cat "$compliant_source")" ;;
      non-contract)
        [ "$has_proposal" = "true" ] || continue
        local proposal_file="$workspace_type_dir/proposals/${slug}.md"
        if [ ! -f "$proposal_file" ]; then
          echo "Fail: '$path' is flagged has_accepted_proposal=true but '$proposal_file' is missing." >&2
          return 1
        fi
        body="$(cat "$proposal_file")" ;;
      *) continue ;;
    esac
    local i found="false"
    for i in "${!bodies[@]}"; do
      if [ "${bodies[$i]}" = "$body" ]; then
        names[$i]+=$'\n'"${path:-.}"
        found="true"
        break
      fi
    done
    if [ "$found" = "false" ]; then
      bodies+=("$body"); names+=("${path:-.}")
    fi
  done <<< "$entries"

  local i label
  for i in "${!bodies[@]}"; do
    label=""
    [ "$many" = "true" ] && label="$(_join_names "${names[$i]}")"
    _emit_repo_block "$label" "${bodies[$i]}"
  done
}

# _join_names <newline-separated names> — "a", "a and b", "a, b and c".
_join_names() {
  printf '%s\n' "$1" | awk 'NF { n[++c] = $0 }
    END { s = n[1]; for (i = 2; i <= c; i++) s = s (i == c ? " and " : ", ") n[i]; print s }'
}

# _emit_repo_block <label> <body>
#
# One repository's portion: "# <label>" with the body nested under it (no label: body as-is).
# An empty or comment-only body emits nothing.
_emit_repo_block() {
  local label="$1" body="$2"
  assembled_body_is_empty "$body" && return 0
  if [ -n "$label" ]; then
    echo "# $label"
    echo ""
    printf '%s\n' "$body" | shift_headings_to_base 2
  else
    printf '%s\n' "$body"
  fi
  echo ""
}

# _assemble_concept_behavioral <workspace-root> <workspace-type-dir> <level> <level-slug> <compliant-source>
#
# The behavioral concept's body. Reconciliation-aware with a "shared" branch
# (identical text across every supplier, installed once) and a "scoped"/absent branch (each
# supplier's own text, distinguishable). Reads each repository's own
# ai-kit/steering-sources/behavioral-guidelines.md; a repository supplying none adds nothing.
# <compliant-source> is unused here — the uniform emitter signature carries it for the one
# concept (routing) that needs it.
_assemble_concept_behavioral() {
  local workspace_root="$1" workspace_type_dir="$2" level="$3" level_slug="$4"
  local manifest="$workspace_type_dir/manifest.json"
  local behavioral_mode
  behavioral_mode="$(jq -r --arg lvl "$level_slug" '.reconciliations[$lvl].behavioral // "none"' "$manifest")"

  if [ "$behavioral_mode" = "reconciled" ]; then
    local recon_behavioral="$workspace_type_dir/reconciliations/${level_slug}-behavioral.md"
    if [ ! -f "$recon_behavioral" ]; then
      echo "Fail: reconciliations.$level_slug.behavioral is 'reconciled' but '$recon_behavioral' is missing." >&2
      return 1
    fi
    cat "$recon_behavioral"
  elif [ "$behavioral_mode" = "shared" ]; then
    local shared_placed="false"
    local path
    while IFS=$'\t' read -r path _ _; do
      [ "$path" != "." ] || path=""
      local behavioral_source="$workspace_root/$path/ai-kit/steering-sources/behavioral-guidelines.md"
      if [ "$shared_placed" = "false" ] && [ -f "$behavioral_source" ]; then
        cat "$behavioral_source"
        shared_placed="true"
      fi
    done < <(level_repositories_or_subprojects "$workspace_type_dir" "$level")
  else
    # "scoped" or absent — each supplier's own text, distinguishable; a repository supplying
    # none gets nothing added, no placeholder.
    local entries many="false"
    entries="$(level_repositories_or_subprojects "$workspace_type_dir" "$level")" || return 1
    [ "$(printf '%s\n' "$entries" | grep -c .)" -gt 1 ] && many="true"
    local path
    while IFS=$'\t' read -r path _ _; do
      [ -n "$path" ] || continue
      [ "$path" != "." ] || path=""
      local behavioral_source="$workspace_root/$path/ai-kit/steering-sources/behavioral-guidelines.md"
      [ -f "$behavioral_source" ] || continue
      local label=""
      [ "$many" = "true" ] && label="${path:-.}"
      _emit_repo_block "$label" "$(cat "$behavioral_source")"
    done <<< "$entries"
  fi
}

# _assemble_concept_identity <workspace-root> <workspace-type-dir> <level> <level-slug> <compliant-source>
#
# One "# <path>" block per repository with ai-kit/steering-sources/identity.md, ending with a
# pointer at its AGENTS.md. The repository sitting at the level itself is skipped when
# ASSEMBLY_SKIP_LEVEL_IDENTITY is "true" (the default): its own AGENTS.md is already loaded by the
# harness, so its identity would be said twice. CLAUDE.md renders set it to "false".
ASSEMBLY_SKIP_LEVEL_IDENTITY="${ASSEMBLY_SKIP_LEVEL_IDENTITY:-true}"
_assemble_concept_identity() {
  local workspace_root="$1" workspace_type_dir="$2" level="$3"
  [ "$level" != "." ] || level=""
  local path
  while IFS=$'\t' read -r path _ _; do
    [ -n "$path" ] || continue
    [ "$path" != "." ] || path=""
    if [ "$path" = "$level" ] && [ "$ASSEMBLY_SKIP_LEVEL_IDENTITY" = "true" ]; then
      continue
    fi
    local identity_source="$workspace_root/$path/ai-kit/steering-sources/identity.md"
    [ -f "$identity_source" ] || continue
    local body
    body="$(cat "$identity_source"; echo ""; echo "See [\`${path:+$path/}AGENTS.md\`](${path:+$path/}AGENTS.md) for the full picture.")"
    _emit_repo_block "${path:-.}" "$body"
  done < <(level_repositories_or_subprojects "$workspace_type_dir" "$level")
}

# assemble_routing_file <workspace-root> <workspace-type-dir> <level> <compliant-source>
#
# Every non-empty concept as a "## <title>" section, its body nested beneath (shallowest heading at
# level 3), in BOOTSTRAP_CONCEPTS order. The layout AGENTS.md and CLAUDE.md share. Prints nothing
# when every concept is empty.
assemble_routing_file() {
  local workspace_root="$1" workspace_type_dir="$2" level="$3" compliant_source="$4"
  local concept body first="true"
  for concept in "${BOOTSTRAP_CONCEPTS[@]}"; do
    body="$(assemble_concept "$workspace_root" "$workspace_type_dir" "$level" "$concept" "$compliant_source")" \
      || return 1
    assembled_body_is_empty "$body" && continue
    [ "$first" = "true" ] || echo ""
    first="false"
    echo "## $(_concept_title "$concept")"
    echo ""
    printf '%s\n' "$body" | shift_headings_to_base 3
  done
}

# _concept_title <concept>
#
# A concept's heading: the "## <title>" section in AGENTS.md/CLAUDE.md, the H1 of its kiro file.
_concept_title() {
  case "$1" in
    ROUTING) echo "Routing" ;;
    BEHAVIORAL) echo "Behavioral guidelines" ;;
    IDENTITY) echo "Identity" ;;
    *) echo "Fail: no title for concept '$1'." >&2; return 1 ;;
  esac
}

# concept_file <concept>
#
# The filename one concept lands in under .kiro/steering/ — the lowercased concept name, so
# BOOTSTRAP_CONCEPTS is the one source of both the section order and the per-concept kiro
# filenames. ROUTING → routing.md, BEHAVIORAL → behavioral.md, IDENTITY → identity.md.
concept_file() {
  echo "$(echo "$1" | tr '[:upper:]' '[:lower:]').md"
}

# assemble_concept <workspace-root> <workspace-type-dir> <level> <concept> <compliant-source>
#
# One concept's body, untitled. Fails loud on an unknown concept or a failing emitter.
assemble_concept() {
  local workspace_root="$1" workspace_type_dir="$2" level="$3" concept="$4" compliant_source="$5"
  local level_slug
  level_slug="$(slugify "$level")"
  require_jq || return 1

  local known="false" c
  for c in "${BOOTSTRAP_CONCEPTS[@]}"; do
    [ "$c" = "$concept" ] && { known="true"; break; }
  done
  if [ "$known" != "true" ]; then
    echo "Fail: '$concept' is not one of the assembled concepts (${BOOTSTRAP_CONCEPTS[*]})." >&2
    return 1
  fi

  local emitter="_assemble_concept_$(echo "$concept" | tr '[:upper:]' '[:lower:]')"
  "$emitter" "$workspace_root" "$workspace_type_dir" "$level" "$level_slug" "$compliant_source"
}

# assembled_body_is_empty <body>
#
# True when <body> holds nothing but whitespace and HTML comments.
assembled_body_is_empty() {
  local body="$1"
  local substantive
  substantive="$(printf '%s\n' "$body" | perl -0pe 's/<!--.*?(-->|\z)//gs; s/\s+//g')"
  [ -z "$substantive" ]
}

# read_config <repo-dir>
#
# Reads <repo-dir>/ai-kit/ai-native-project-config.json's `naming.system_docs_folder`,
# defaulting to "docs" on every absent path: no file, an empty `{}`, and a present
# file with no `naming` key all yield the same default, with no error. Prints the
# resolved folder name (never a path with a trailing slash).
read_config() {
  local repo_dir="$1"
  local config="$repo_dir/ai-kit/ai-native-project-config.json"
  local default="docs"

  if [ ! -f "$config" ]; then
    echo "$default"
    return 0
  fi

  require_jq || return 1
  local resolved
  resolved="$(jq -r '.naming.system_docs_folder // empty' "$config" 2>/dev/null)"
  if [ -z "$resolved" ]; then
    echo "$default"
  else
    echo "$resolved"
  fi
}

# build_repo_listing <workspace-root> <workspace-type-dir>
#
# The workspace-root AGENTS.md's "## Repositories" section: one entry per repository or subproject
# the manifest names (never the workspace root itself, never a member's nested repositories), each a
# link to its AGENTS.md and its read_config-resolved system-docs folder.
build_repo_listing() {
  local workspace_root="$1"
  local workspace_type_dir="$2"
  local manifest="$workspace_type_dir/manifest.json"

  require_jq || return 1

  echo "## Repositories"
  echo ""

  local path
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    local docs_folder
    docs_folder="$(read_config "$workspace_root/$path")"
    echo "- [\`$path/AGENTS.md\`]($path/AGENTS.md) — Read when working on \`$path/\` files"
    echo "  - [\`$path/$docs_folder/\`]($path/$docs_folder/) — Read when navigating $path's system documents"
  done < <(jq -r '.repositories_or_subprojects[].path | select(. != "" and . != ".")' "$manifest")
}

# shift_headings_to_base <base-level> <<< <body>
#
# Reads a body on stdin and prints it with every markdown heading shifted so its shallowest
# heading becomes exactly <base-level> deep, preserving the relative depth of every heading below
# it. This is what lets a concept whose own body starts at any level (routing's "#", identity's
# "##") nest cleanly under a fixed section title: shift its shallowest heading to one level below
# that title, and every sub-heading follows. A body with no heading is printed unchanged. Fenced
# code blocks are left untouched. Headings never go
# past level 6 — a shift that would overflow is clamped there, since markdown has no deeper level.
shift_headings_to_base() {
  local base="$1"
  awk -v base="$base" '
    function hcount(s,   n) { n = 0; while (substr(s, n+1, 1) == "#") n++; return n }
    function is_heading(s,   n) {
      n = hcount(s)
      if (n < 1 || n > 6) return 0
      # A heading is "#"*n followed by a space or end-of-line; "#foo" is not a heading.
      c = substr(s, n+1, 1)
      return (c == " " || c == "\t" || c == "")
    }
    { lines[NR] = $0
      if ($0 ~ /^[[:space:]]*(```|~~~)/) { fence = !fence; infence[NR] = 1; next }
      infence[NR] = fence
      if (!fence && is_heading($0)) { n = hcount($0); if (min == 0 || n < min) min = n } }
    END {
      if (min == 0) min = base
      delta = base - min
      for (i = 1; i <= NR; i++) {
        line = lines[i]
        if (!infence[i] && is_heading(line)) {
          n = hcount(line); rest = substr(line, n+1); m = n + delta
          if (m < 1) m = 1; if (m > 6) m = 6
          h = ""; for (j = 0; j < m; j++) h = h "#"
          print h rest
        } else print line
      }
    }
  '
}

# append_generated <file> <content>
#
# Appends <content> to <file>, separated by a blank line. A missing or empty <file> is created
# with the "# Always-On Steering" H1 first.
append_generated() {
  local file="$1" content="$2"
  mkdir -p "$(dirname "$file")"
  if [ ! -s "$file" ]; then
    printf '# Always-On Steering\n\n%s\n' "$content" > "$file"
  else
    printf '\n%s\n' "$content" >> "$file"
  fi
}

# render_symlink <target> <source>
#
# Creates <target> as a relative symlink to <source>: one render, shared, rather than a second
# copy. Refuses a <target> that is a regular file, which would be someone's own CLAUDE.md.
render_symlink() {
  local target="$1"
  local source="$2"

  local target_dir
  target_dir="$(dirname "$target")"
  mkdir -p "$target_dir"

  local source_abs target_dir_abs
  source_abs="$(cd "$(dirname "$source")" && pwd)/$(basename "$source")"
  target_dir_abs="$(cd "$target_dir" && pwd)"

  local rel_source
  rel_source="$(relative_path "$target_dir_abs" "$(dirname "$source_abs")")/$(basename "$source_abs")"
  rel_source="${rel_source#./}"

  if [ -e "$target" ] && [ ! -L "$target" ]; then
    echo "Fail: '$target' is a file of its own; it is not replaced by a link." >&2
    return 1
  fi
  rm -f "$target"
  ln -sf "$rel_source" "$target"
  echo "Generated: $target -> $rel_source (symlink)"
}

# relative_path <from-dir> <to-dir>
#
# Prints the relative path from <from-dir> to <to-dir>, both already-absolute,
# already-existing directories. The default ai-artifacts-installer.sh carries its own copy of this
# same logic (it is copied into adopting repositories and sources nothing; kept identical in
# behaviour).
relative_path() {
  local from_abs="$1"
  local to_abs="$2"

  local from_parts=() to_parts=()
  IFS='/' read -r -a from_parts <<< "$from_abs"
  IFS='/' read -r -a to_parts <<< "$to_abs"

  local i=0
  while [ "$i" -lt "${#from_parts[@]}" ] && [ "$i" -lt "${#to_parts[@]}" ] \
        && [ "${from_parts[$i]}" = "${to_parts[$i]}" ]; do
    i=$((i + 1))
  done

  local up=$(( ${#from_parts[@]} - i ))
  local rel=""
  local j
  for ((j = 0; j < up; j++)); do
    rel="../$rel"
  done
  for ((j = i; j < ${#to_parts[@]}; j++)); do
    rel="${rel}${to_parts[$j]}/"
  done
  rel="${rel%/}"
  [ -n "$rel" ] || rel="."
  echo "$rel"
}

# read_phase1_store <workspace-type-dir> <workspace-root>
#
# Validates the committed phase-1 store the orchestrator was pointed at, by running the same
# validator the phase-1 skill runs on the store it has just written:
# store-validation/validate-store.sh. One definition of a valid store, applied at both ends of
# the crossing, so neither end can pass a store the other would refuse — a writer and a reader
# validating differently is what let a manifest phase 2 refuses ship as correct.
#
# What is checked, and why each half is needed, is stated in the validator's own header; it is
# not restated here. <workspace-root> is required, as it is there: a path that resolves nowhere
# is invisible without it — the repository or subproject contributes no behavioral content, no
# proposal and no listing entry, and the run still exits 0.
#
# Prints nothing on success; on failure, the validator's own messages reach stderr — one per gap,
# every gap found before it returns — and the status is non-zero.
read_phase1_store() {
  local workspace_type_dir="$1"
  local workspace_root="${2:-}"

  require_jq || return 1

  if [ -z "$workspace_root" ]; then
    echo "Fail: read_phase1_store needs the workspace root; without it half the store's contract cannot be checked." >&2
    return 1
  fi
  if [ ! -x "$STORE_VALIDATOR" ]; then
    echo "Fail: the store validator is not executable at '$STORE_VALIDATOR'." >&2
    return 1
  fi

  "$STORE_VALIDATOR" "$workspace_type_dir" "$workspace_root" >/dev/null
}

# apply_agents_md_edits <workspace-root> <workspace-type-dir>
#
# Applies every accepted AGENTS.md creation or edit the store carries — one
# agents-md-edits/<slug>.md per repository or subproject — to that repository's or subproject's own AGENTS.md. Phase 1
# stores the accepted content and touches nothing outside its store, so this is where an
# accepted file reaches the repository: a teammate who pulls the store and runs phase 2
# gets the same file, rather than one that exists only where phase 1 ran.
#
# The stored file is that repository's or subproject's whole accepted AGENTS.md content, written verbatim.
# Runs before any render, so a render appended to the same file comes after it.
#
# Each stored slug is matched back to the repository or subproject whose path derives it (slugify is not
# reversible: "a-b" could be "a/b" or "a-b"). Fails loud, naming the file, on a stored
# edit no repository's or subproject's path accounts for — never guessing which repository or subproject it was meant for.
apply_agents_md_edits() {
  local workspace_root="$1"
  local workspace_type_dir="$2"
  local edits_dir="$workspace_type_dir/agents-md-edits"

  [ -d "$edits_dir" ] || return 0
  require_jq || return 1

  local status=0
  local slug_to_path=""
  local path
  while IFS= read -r path; do
    [ "$path" != "." ] || path=""
    slug_to_path+="$(slugify "$path")"$'\t'"${path:-.}"$'\n'
  done < <(jq -r '.repositories_or_subprojects[] | (if .path == "" then "." else .path end)' \
    "$workspace_type_dir/manifest.json")

  local edit slug target
  for edit in "$edits_dir"/*.md; do
    [ -f "$edit" ] || continue
    slug="$(basename "$edit" .md)"
    path="$(printf '%s' "$slug_to_path" | awk -F'\t' -v s="$slug" '$1 == s { print $2; exit }')"
    if [ -z "$path" ]; then
      echo "Fail: '$edit' names no repository or subproject the manifest carries." >&2
      status=1
      continue
    fi
    [ "$path" != "." ] || path=""
    if [ ! -d "$workspace_root/$path" ]; then
      echo "Fail: '$edit' applies to '${path:-.}', which is not a directory under '$workspace_root'." >&2
      status=1
      continue
    fi
    target="$workspace_root/${path:+$path/}AGENTS.md"
    cp "$edit" "$target"
    echo "Applied: $target"
  done

  return $status
}

# apply_identity_sources <workspace-root> <workspace-type-dir>
#
# Places every accepted identity summary the store carries — one identities/<slug>.md per
# repository or subproject — at that repository's own ai-kit/steering-sources/identity.md, creating
# the steering-sources directory if absent. Mirrors apply_agents_md_edits: phase 1 writes nothing
# outside its store, so a non-contract repository's accepted identity reaches its ai-kit here, in
# phase 2, where a teammate who pulls the store and runs phase 2 obtains the same file. A compliant
# repository that already carries its own identity source needs no stored copy; one carried is
# written verbatim.
#
# Runs before any render, so _assemble_concept_identity reads every repository's identity uniformly
# from disk afterward — the stored ones just placed, and the committed ones already there.
#
# Each stored slug is matched back to the repository whose path derives it (slugify is not
# reversible). Fails loud, naming the file, on a stored identity no repository's path accounts for.
apply_identity_sources() {
  local workspace_root="$1"
  local workspace_type_dir="$2"
  local identities_dir="$workspace_type_dir/identities"

  [ -d "$identities_dir" ] || return 0
  require_jq || return 1

  local status=0
  local slug_to_path=""
  local path
  while IFS= read -r path; do
    [ "$path" != "." ] || path=""
    slug_to_path+="$(slugify "$path")"$'\t'"${path:-.}"$'\n'
  done < <(jq -r '.repositories_or_subprojects[] | (if .path == "" then "." else .path end)' \
    "$workspace_type_dir/manifest.json")

  local identity slug target_dir
  for identity in "$identities_dir"/*.md; do
    [ -f "$identity" ] || continue
    slug="$(basename "$identity" .md)"
    path="$(printf '%s' "$slug_to_path" | awk -F'\t' -v s="$slug" '$1 == s { print $2; exit }')"
    if [ -z "$path" ]; then
      echo "Fail: '$identity' names no repository or subproject the manifest carries." >&2
      status=1
      continue
    fi
    [ "$path" != "." ] || path=""
    if [ ! -d "$workspace_root/$path" ]; then
      echo "Fail: '$identity' applies to '${path:-.}', which is not a directory under '$workspace_root'." >&2
      status=1
      continue
    fi
    target_dir="$workspace_root/${path:+$path/}ai-kit/steering-sources"
    mkdir -p "$target_dir"
    cp "$identity" "$target_dir/identity.md"
    echo "Applied: $target_dir/identity.md"
  done

  return $status
}

# stored_paths <workspace-type-dir>
#
# Prints every distinct path `repositories_or_subprojects` names, one per line, in jq's
# own array order (declaration order — this reads, never re-derives, the store's own
# order).
#
# **A stored path is not a level.** It is where one repository or subproject sits; the
# level is stored separately and once, and there is exactly one of it. Treating this
# list as a list of levels renders the same file once per repository, each pass keeping
# only its own portion — which is the defect this function's earlier name invited.
stored_paths() {
  local workspace_type_dir="$1"
  local manifest="$workspace_type_dir/manifest.json"

  require_jq || return 1
  jq -r '[.repositories_or_subprojects[].path] | unique | .[]' "$manifest"
}
