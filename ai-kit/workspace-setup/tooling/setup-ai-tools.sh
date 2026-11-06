#!/bin/bash
# setup-ai-tools.sh — the phase-2 orchestrator. Points at a committed
# ai-kit/workspace-setup/<workspace-type-identifier>/ folder and assembles the
# workspace from what phase 1 already decided there, non-interactively. Re-resolves no
# workspace shape: the group and the level are read from the named folder, and the mechanism
# each selected harness uses follows from that group and this run's selection by the rule
# references/harness-mechanisms.md states; a mismatch between what is stored and
# what is on disk is a loud failure, never a guess.
#
# Usage: ./setup-ai-tools.sh --workspace-root <dir> --workspace-type-dir <dir> \
#                             --routing-source <file> --harness <name> [--harness <name> ...] \
#                             [--overwrite]
#        ./setup-ai-tools.sh -w <dir> -s <dir> -r <file> -H <name> [-H <name> ...] [-o]
#
#   -w, --workspace-root <dir>       the directory every manifest path is relative to
#   -s, --workspace-type-dir <dir>   the ai-kit/workspace-setup/<id>/ folder to read
#   -r, --routing-source <file>      the fixed, shared routing-rule.md text
#   -H, --harness <name>             a selected harness; repeat for more than one —
#                                     kiro, claude, antigravity
#   -o, --overwrite                  replace a previous render instead of refusing to run
#   -h, --help                       show this usage and exit
#
# Runs once per workspace. Before writing anything it checks whether the files it would write
# were already rendered (see check_previous_render); if so it exits, naming them, unless
# --overwrite is given, in which case they are removed (or restored from git) and rendered fresh.
#
# Runs each step under run_step: applying every accepted AGENTS.md edit the store
# carries, then rendering, once per selected harness, the one routing file the stored
# level names — that file carries a distinguishable portion for every repository or
# subproject the level indexes, which is why it is one render and not one per stored
# path — then installing AI artifacts by calling each repository's own
# ai-kit/scripts/ai-artifacts-installer.sh once per selected harness.
#
# **This is the only component that holds the whole picture**, so it is where the rule is
# applied: it resolves each selected harness's mechanism from the stored group and the whole
# selection, maps it to a target path and a render mode, and hands those to
# render-routing-file.sh, which knows nothing of any harness. A harness no rule covers is a
# failed step, not a silent skip — it is a caller error, and the summary is where a caller
# error belongs. Every step's outcome is reported; the run continues through a failing step
# rather than aborting, and exits non-zero if any step failed.
set -uo pipefail

# Resolve a symlinked invocation to the real file's directory.
_src="${BASH_SOURCE[0]}"
while [ -h "$_src" ]; do
  _dir="$(cd "$(dirname "$_src")" && pwd)"
  _src="$(readlink "$_src")"
  [[ "$_src" != /* ]] && _src="$_dir/$_src"
done
SCRIPT_DIR="$(cd "$(dirname "$_src")" && pwd)"
unset _src _dir
# shellcheck source=lib/assembly.sh
source "$SCRIPT_DIR/lib/assembly.sh"

RENDERER="$SCRIPT_DIR/render-routing-file.sh"

FAILED_STEPS=()

usage() {
  cat <<'EOF'
Usage: setup-ai-tools.sh --workspace-root <dir> --workspace-type-dir <dir> \
                          --routing-source <file> --harness <name> [--harness <name> ...] \
                          [--overwrite]
       setup-ai-tools.sh -w <dir> -s <dir> -r <file> -H <name> [-H <name> ...] [-o]

Assembles the workspace named by --workspace-type-dir non-interactively: applies every
accepted AGENTS.md edit the store carries, then, for each selected --harness, resolves the
mechanism the stored group and this run's selection imply and has render-routing-file.sh
write the one routing/behavioral file the stored level names, then installs every
repository's AI artifacts into each selected harness's own target by calling that
repository's ai-kit/scripts/ai-artifacts-installer.sh. Reads only what phase 1 already
committed; re-resolves no workspace shape.

Options:
  -w, --workspace-root <dir>      Directory every manifest path is relative to. Required.
  -s, --workspace-type-dir <dir>  The ai-kit/workspace-setup/<id>/ folder to read. Required.
  -r, --routing-source <file>     Path to the fixed, shared routing-rule.md text. Required.
  -H, --harness <name>            A selected harness (kiro, claude, antigravity). Repeatable;
                                    at least one is required.
  -o, --overwrite                 Replace a previous render. Without it, a run that finds one
                                    exits before writing anything.
  -h, --help                      Show this help and exit.

Example:
  setup-ai-tools.sh -w . -s ai-kit/workspace-setup/standalone -r references/routing-rule.md \
                     -H kiro -H claude
EOF
}

# run_step <name> <cmd...>
#
# Runs <cmd...>, printing a running marker, then success or failed. On failure,
# appends <name> to FAILED_STEPS rather than aborting — every remaining step still
# runs. Returns the wrapped command's own exit status (informational only; the
# caller's control flow never branches on it, by design — every step runs regardless).
run_step() {
  local name="$1"
  shift
  echo "-> running: $name"
  if "$@"; then
    echo "OK success: $name"
    return 0
  else
    echo "FAILED: $name"
    FAILED_STEPS+=("$name")
    return 1
  fi
}

harness_skill_target() {
  case "$1" in
    kiro) echo ".kiro/skills" ;;
    claude) echo ".claude/skills" ;;
    antigravity) echo ".agents/skills" ;;
    *) return 1 ;;
  esac
}

# install_artifacts <workspace-root> <harness>...
#
# Installs every repository's AI artifacts for each selected harness. Scans <workspace-root> in
# sorted path order for both the installer script and any SKILL.md, so a repository is seen whether
# it carries a script, skills, or both, and derives each repository from the match (the directory
# holding ai-kit/). Per repository:
#   - script present and executable -> print its path, run it once per harness with
#     --target <workspace-root>/<harness skill dir>; a non-zero exit records "<repo> <harness>";
#   - skills present but no script  -> fail, naming the repository;
#   - script present but not executable -> fail, naming the repository;
#   - neither                       -> nothing to install for that repository.
# Returns non-zero if any failure was recorded; it never aborts partway, so every other repository
# and harness still installs.
install_artifacts() {
  local workspace_root="$1"
  shift
  local harnesses=("$@")

  # Map each repository to what it carries: "script" and/or "skills". Sorted path order makes the
  # first repository to reach a shared harness target the one that links there, so a second
  # repository's same-named skill is refused by its own installer.
  local -A has_script=() has_skills=()
  local repos_order=()
  local match repo
  while IFS= read -r -d '' match; do
    case "$match" in
      */ai-kit/scripts/ai-artifacts-installer.sh)
        repo="${match%/ai-kit/scripts/ai-artifacts-installer.sh}"
        [ -n "${has_script[$repo]+x}" ] || [ -n "${has_skills[$repo]+x}" ] || repos_order+=("$repo")
        has_script[$repo]="$match"
        ;;
      */ai-kit/skills/*/SKILL.md)
        repo="${match%/ai-kit/skills/*}"
        [ -n "${has_script[$repo]+x}" ] || [ -n "${has_skills[$repo]+x}" ] || repos_order+=("$repo")
        has_skills[$repo]="yes"
        ;;
    esac
  done < <(find "$workspace_root" \
             \( -path '*/ai-kit/scripts/ai-artifacts-installer.sh' -o -path '*/ai-kit/skills/*/SKILL.md' \) \
             -print0 | sort -z)

  if [ "${#repos_order[@]}" -eq 0 ]; then
    echo "Nothing to install: no repository under '$workspace_root' carries an artifacts installer or skills."
    return 0
  fi

  local failures=()
  for repo in "${repos_order[@]}"; do
    local script="${has_script[$repo]:-}"
    if [ -n "$script" ]; then
      if [ ! -x "$script" ]; then
        echo "FAILED: $repo — $script is not executable" >&2
        failures+=("$repo: installer not executable")
        continue
      fi
      echo "Installing AI artifacts for $repo via $script"
      local harness
      for harness in "${harnesses[@]}"; do
        local skill_dir
        skill_dir="$(harness_skill_target "$harness")" || continue
        if ! "$script" --target "$workspace_root/$skill_dir"; then
          echo "FAILED: $repo installer exited non-zero for harness '$harness'" >&2
          failures+=("$repo $harness")
        fi
      done
    elif [ -n "${has_skills[$repo]+x}" ]; then
      echo "FAILED: $repo — ai-kit/skills/ holds a skill but ai-kit/scripts/ai-artifacts-installer.sh is missing" >&2
      failures+=("$repo: installer script missing")
    fi
  done

  if [ "${#failures[@]}" -gt 0 ]; then
    return 1
  fi
  return 0
}

# append_repo_listing <workspace-root> <workspace-type-dir>
#
# Appends the "## Repositories" section to the workspace-root AGENTS.md.
append_repo_listing() {
  append_generated "$1/AGENTS.md" "$(build_repo_listing "$1" "$2")"
}

# planned_targets <workspace-root> <group> <level> <listing> <harness>...
#
# Every file this run may write, one per line, relative to <workspace-root>, deduplicated.
planned_targets() {
  local workspace_root="$1" group="$2" level="$3" listing="$4"
  shift 4
  local prefix="${level:+$level/}" harness mechanism concept
  {
    for harness in "$@"; do
      mechanism="$(mechanism_for "$group" "$harness" "$@" 2>/dev/null)" || continue
      case "$mechanism" in
        kiro-steering)
          for concept in "${BOOTSTRAP_CONCEPTS[@]}"; do
            echo "${prefix}.kiro/steering/$(concept_file "$concept")"
          done ;;
        agents-md) echo "${prefix}AGENTS.md" ;;
        claude-md|symlink) echo "${prefix}CLAUDE.md" ;;
      esac
    done
    [ "$listing" = "true" ] && echo "AGENTS.md"
  } | awk '!seen[$0]++'
}

# _git_state <file> — "tracked-clean", "tracked-dirty", "untracked" (in a work tree) or "no-git".
_git_state() {
  local dir base
  dir="$(dirname "$1")"; base="$(basename "$1")"
  if ! command -v git >/dev/null 2>&1 || ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "no-git"
  elif [ -z "$(git -C "$dir" ls-files -- "$base")" ]; then
    echo "untracked"
  elif git -C "$dir" diff --quiet HEAD -- "$base" 2>/dev/null; then
    echo "tracked-clean"
  else
    echo "tracked-dirty"
  fi
}

# previous_render_of <abs-path>
#
# Exit 0 when <abs-path> holds a previous render. A kiro steering file that exists is one. An
# AGENTS.md or CLAUDE.md is one when it differs from its committed version, or is untracked; a
# committed, unmodified one is the repository's own authored file. Outside git, a file at a
# repository's root cannot be told apart from an authored one and is not counted.
previous_render_of() {
  local f="$1"
  [ -e "$f" ] || [ -L "$f" ] || return 1
  case "$f" in
    */.kiro/steering/*) return 0 ;;
  esac
  case "$(_git_state "$f")" in
    tracked-dirty|untracked) return 0 ;;
    tracked-clean) return 1 ;;
    no-git) [ "$(dirname "$f")" = "$LEVEL_ABS" ] && [ "$LEVEL_IS_REPO" = "true" ] && return 1; return 0 ;;
  esac
}

# clear_previous_render <abs-path> — a committed file is restored from HEAD, anything else removed.
clear_previous_render() {
  local f="$1"
  if [ "$(_git_state "$f")" = "tracked-dirty" ]; then
    git -C "$(dirname "$f")" checkout -q HEAD -- "$(basename "$f")"
    echo "Restored from git: $f"
  else
    rm -f "$f"
    echo "Removed: $f"
  fi
}

main() {
  local workspace_root="" workspace_type_dir="" routing_source=""
  local harnesses=() overwrite="false"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -w|--workspace-root)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        workspace_root="$2"; shift 2 ;;
      -s|--workspace-type-dir)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        workspace_type_dir="$2"; shift 2 ;;
      -r|--routing-source)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        routing_source="$2"; shift 2 ;;
      -H|--harness)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        harnesses+=("$2"); shift 2 ;;
      -o|--overwrite)
        overwrite="true"; shift ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        echo "Error: unrecognized argument '$1'." >&2; usage >&2; exit 2 ;;
    esac
  done

  if [ -z "$workspace_root" ] || [ -z "$workspace_type_dir" ] || [ -z "$routing_source" ] || [ "${#harnesses[@]}" -eq 0 ]; then
    echo "Error: --workspace-root, --workspace-type-dir, --routing-source and at least one --harness are all required." >&2
    usage >&2
    exit 2
  fi

  # The store is the input to everything below, so its validation is a gate rather than one more
  # step the run continues past: applying an accepted edit or rendering from a store already
  # known to break the contract writes content derived from a file nobody should be reading.
  local store_valid="true"
  run_step "validate phase-1 store" read_phase1_store "$workspace_type_dir" "$workspace_root" \
    || store_valid="false"

  # One shape, read once: the group the rule needs and the level every render lands at. The
  # stored paths are not levels — rendering once per path would write that one repository's
  # portion into the same file each time, keeping only the last.
  local shape group="" level="" level_read="true"
  local skip_reason="the store names no shape to render"
  if [ "$store_valid" != "true" ]; then
    level_read="false"
    skip_reason="the store does not satisfy the committed-file contract"
  elif ! shape="$(read_shape "$workspace_type_dir")"; then
    FAILED_STEPS+=("read the stored shape")
    echo "FAILED: read the stored shape"
    level_read="false"
  else
    # The level is empty for the workspace root, and command substitution strips that
    # trailing empty line, so the second read is allowed to reach end-of-input.
    { read -r group; read -r level || true; } <<< "$shape"
  fi

  local stored_paths_found
  stored_paths_found="$(stored_paths "$workspace_type_dir")" || true

  local multi_repo="false" agents_md_selected="false" h
  if [ "$(echo "$stored_paths_found" | grep -c .)" -gt 1 ]; then
    multi_repo="true"
  fi
  if [ "$level_read" = "true" ]; then
    for h in "${harnesses[@]}"; do
      [ "$(mechanism_for "$group" "$h" "${harnesses[@]}" 2>/dev/null)" = "agents-md" ] \
        && agents_md_selected="true"
    done
  fi
  # The repository listing lives in AGENTS.md, so it is built only when a selected harness reads it.
  local listing="false"
  [ "$multi_repo" = "true" ] && [ "$agents_md_selected" = "true" ] && listing="true"

  # Pre-flight: a previous render is refused, or cleared with --overwrite, before anything is
  # written — including the accepted AGENTS.md edits, which land in the same file.
  if [ "$level_read" = "true" ]; then
    LEVEL_ABS="$workspace_root${level:+/$level}"
    LEVEL_IS_REPO="false"
    jq -e --arg l "$level" '.repositories_or_subprojects[]
        | select((.path | if . == "." then "" else . end) == $l)' \
      "$workspace_type_dir/manifest.json" >/dev/null 2>&1 && LEVEL_IS_REPO="true"
    local found=() t
    while IFS= read -r t; do
      [ -n "$t" ] || continue
      previous_render_of "$workspace_root/$t" && found+=("$workspace_root/$t")
    done < <(planned_targets "$workspace_root" "$group" "$level" "$listing" "${harnesses[@]}")
    if [ "${#found[@]}" -gt 0 ]; then
      if [ "$overwrite" != "true" ]; then
        echo "Refused: this workspace was already rendered. Found:" >&2
        printf '  - %s\n' "${found[@]}" >&2
        echo "Re-run with --overwrite to replace them: generated files are removed, and a committed AGENTS.md or CLAUDE.md is restored from git, discarding its uncommitted changes." >&2
        exit 1
      fi
      for t in "${found[@]}"; do clear_previous_render "$t"; done
    fi
  fi

  if [ "$store_valid" = "true" ]; then
    run_step "apply accepted AGENTS.md edits" apply_agents_md_edits \
      "$workspace_root" "$workspace_type_dir" || true
    run_step "apply accepted identity sources" apply_identity_sources \
      "$workspace_root" "$workspace_type_dir" || true
  else
    echo "SKIPPED: apply accepted AGENTS.md edits (the store does not satisfy the committed-file contract)"
    echo "SKIPPED: apply accepted identity sources (the store does not satisfy the committed-file contract)"
  fi

  if [ "$level_read" = "false" ]; then
    echo "SKIPPED: every render ($skip_reason)"
  elif [ ! -x "$RENDERER" ]; then
    FAILED_STEPS+=("locate the renderer")
    echo "FAILED: locate the renderer ($RENDERER is not executable)"
  else
    # This is the only component that holds both of the rule's inputs — the group from the
    # store and the harnesses this run selected — so it is where the mechanism is resolved.
    # The renderer is told a target and a mode and knows nothing of any harness.
    local harness rendered_targets=""
    for harness in "${harnesses[@]}"; do
      local mechanism
      if ! mechanism="$(mechanism_for "$group" "$harness" "${harnesses[@]}")"; then
        FAILED_STEPS+=("resolve the mechanism for $harness")
        echo "FAILED: resolve the mechanism for $harness"
        continue
      fi

      if [ "$mechanism" = "kiro-steering" ]; then
        # kiro writes one file per concept under .kiro/steering/. Each concept is assembled and
        # gated on its own: an empty concept (a routing with nothing to route to, an identity no
        # repository supplied) writes no file. The file opens with the concept title as its H1.
        local concept
        for concept in "${BOOTSTRAP_CONCEPTS[@]}"; do
          local c_placement c_target c_mode
          if ! c_placement="$(render_target "$mechanism" "$level" "$concept")"; then
            FAILED_STEPS+=("resolve the render target for $harness/$concept")
            echo "FAILED: resolve the render target for $harness/$concept"
            continue
          fi
          read -r c_target c_mode <<< "$c_placement"
          local c_body
          if c_body="$(assemble_concept "$workspace_root" "$workspace_type_dir" "$level" "$concept" "$routing_source")" \
             && assembled_body_is_empty "$c_body"; then
            echo "SKIPPED: render $harness concept '$concept' at level '$level' ($c_target) — nothing to assemble; empty file not created"
            continue
          fi
          run_step "render $harness concept '$concept' at level '$level' ($c_mode into $c_target)" \
            "$RENDERER" --workspace-root "$workspace_root" --workspace-type-dir "$workspace_type_dir" \
            --level "$level" --routing-source "$routing_source" --target "$c_target" --mode "$c_mode" \
            --concept "$concept" || true
        done
        continue
      fi

      local placement target mode
      if ! placement="$(render_target "$mechanism" "$level")"; then
        FAILED_STEPS+=("resolve the render target for $harness")
        echo "FAILED: resolve the render target for $harness"
        continue
      fi
      read -r target mode <<< "$placement"
      # Two harnesses can share one file (kiro and antigravity on AGENTS.md): it is rendered once.
      case " $rendered_targets " in *" $target "*) continue ;; esac
      rendered_targets+=" $target"
      # A file whose body is empty is not created; the AGENTS.md listing, if any, still is below.
      if [ "$mode" != "symlink" ]; then
        local probe_body skip_level="true"
        [ "$(basename "$target")" != "CLAUDE.md" ] || skip_level="false"
        if probe_body="$(ASSEMBLY_SKIP_LEVEL_IDENTITY="$skip_level" assemble_routing_file \
              "$workspace_root" "$workspace_type_dir" "$level" "$routing_source")" \
           && assembled_body_is_empty "$probe_body"; then
          echo "SKIPPED: render $harness at level '$level' ($target) — nothing to assemble; empty file not created"
          continue
        fi
      fi
      run_step "render $harness at level '$level' ($mode into $target)" \
        "$RENDERER" --workspace-root "$workspace_root" --workspace-type-dir "$workspace_type_dir" \
        --level "$level" --routing-source "$routing_source" --target "$target" --mode "$mode" || true
    done
  fi

  if [ "$listing" = "true" ] && [ "$store_valid" = "true" ]; then
    run_step "build workspace-root repository listing" append_repo_listing \
      "$workspace_root" "$workspace_type_dir" || true
  fi

  # Install each repository's AI artifacts by calling its own ai-artifacts-installer.sh once per
  # selected harness. Independent of phase 1: it scans the workspace root directly, not the store.
  run_step "install AI artifacts" install_artifacts "$workspace_root" "${harnesses[@]}" || true

  # corral-specific: install the lint dependencies into the repo-local .lint-deps/ when the
  # repository ships scripts/lint-bootstrap.el. Idempotent; needs emacs and network.
  if [ -f "$workspace_root/scripts/lint-bootstrap.el" ]; then
    run_step "bootstrap lint dependencies" \
      bash -c 'cd "$1" && emacs -Q --batch -l scripts/lint-bootstrap.el' _ "$workspace_root" || true
  fi

  echo ""
  echo "== Summary =="
  if [ "${#FAILED_STEPS[@]}" -eq 0 ]; then
    echo "All steps succeeded."
    return 0
  else
    echo "Failed steps:"
    local f
    for f in "${FAILED_STEPS[@]}"; do
      echo "  - $f"
    done
    return 1
  fi
}

# Allow sourcing for tests without running main.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
  exit $?
fi
