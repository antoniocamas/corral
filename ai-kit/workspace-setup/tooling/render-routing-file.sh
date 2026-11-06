#!/bin/bash
# render-routing-file.sh — render one level's already-decided routing/behavioral file.
#
# Usage: ./render-routing-file.sh --workspace-root <dir> --workspace-type-dir <dir> --level <path> \
#                                  --routing-source <file> --target <path> --mode <mode>
#        ./render-routing-file.sh -w <dir> -s <dir> -l <path> -r <file> -t <path> -m <mode>
#
#   -w, --workspace-root <dir>      the directory every manifest path is relative to
#   -s, --workspace-type-dir <dir>  the ai-kit/workspace-setup/<id>/ folder to read
#   -l, --level <path>              the level whose content is assembled ("" for the workspace root)
#   -r, --routing-source <file>     the fixed, shared routing-rule.md text
#   -t, --target <path>             the file to render, relative to the workspace root
#   -m, --mode <mode>               copy | append | symlink
#   -h, --help                      show this usage and exit
#
# **Where the file goes and how it is written are decided upstream.** The caller holds the
# whole picture — which harnesses this run targets, and the shape the store recorded — and
# resolves both into the two arguments above (lib/assembly.sh's mechanism_for and
# render_target). This script therefore knows a path and a mode and nothing else: no harness
# selection, no rule of its own, and nothing about any harness it is not rendering for.
#
# The modes:
#   copy      one concept (--concept) written to its own file, titled by the concept (kiro)
#   append    every concept as a "## <title>" section appended to the target, created with one
#             "# Always-On Steering" H1 when absent (AGENTS.md, CLAUDE.md)
#   symlink   link the target at its own directory's AGENTS.md instead of rendering
#
# Writes once; a previous render is the orchestrator's to detect and clear (--overwrite).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/assembly.sh
source "$SCRIPT_DIR/lib/assembly.sh"

usage() {
  cat <<'EOF'
Usage: render-routing-file.sh --workspace-root <dir> --workspace-type-dir <dir> --level <path> \
                               --routing-source <file> --target <path> --mode <mode>
       render-routing-file.sh -w <dir> -s <dir> -l <path> -r <file> -t <path> -m <mode>

Renders one level's routing/behavioral file at a path and in a mode the caller has already
decided. Applies no rule: the caller resolves the target and the mode from the stored shape
and the harnesses it selected, and this script only assembles the level's body and writes it.

Options:
  -w, --workspace-root <dir>      Directory every manifest path is relative to. Required.
  -s, --workspace-type-dir <dir>  The ai-kit/workspace-setup/<id>/ folder to read. Required.
  -l, --level <path>              The level whose content is assembled; "" for the workspace
                                    root. Required.
  -r, --routing-source <file>     Path to the fixed, shared routing-rule.md text. Required.
  -t, --target <path>             File to render, relative to --workspace-root. Required.
  -m, --mode <mode>               copy, append or symlink. Required.
  -c, --concept <name>            The one concept copy mode writes (ROUTING, BEHAVIORAL, IDENTITY).
  -h, --help                      Show this help and exit.

Example:
  render-routing-file.sh -w . -s ai-kit/workspace-setup/standalone -l "" \
                          -r references/routing-rule.md -t AGENTS.md -m append
EOF
}

main() {
  local workspace_root="" workspace_type_dir="" level="" routing_source="" target="" mode=""
  local concept=""
  local level_set=0

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -w|--workspace-root)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        workspace_root="$2"; shift 2 ;;
      -s|--workspace-type-dir)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        workspace_type_dir="$2"; shift 2 ;;
      -l|--level)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        level="$2"; level_set=1; shift 2 ;;
      -r|--routing-source)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        routing_source="$2"; shift 2 ;;
      -t|--target)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        target="$2"; shift 2 ;;
      -m|--mode)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        mode="$2"; shift 2 ;;
      -c|--concept)
        [ "$#" -ge 2 ] || { echo "Error: $1 requires a value." >&2; usage >&2; exit 2; }
        concept="$2"; shift 2 ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        echo "Error: unrecognized argument '$1'." >&2; usage >&2; exit 2 ;;
    esac
  done

  if [ -z "$workspace_root" ] || [ -z "$workspace_type_dir" ] || [ "$level_set" -ne 1 ] \
     || [ -z "$routing_source" ] || [ -z "$target" ] || [ -z "$mode" ]; then
    echo "Error: --workspace-root, --workspace-type-dir, --level, --routing-source, --target and --mode are all required." >&2
    usage >&2
    exit 2
  fi
  if [ ! -f "$routing_source" ]; then
    echo "Fail: routing source '$routing_source' does not exist." >&2
    exit 1
  fi

  local target_path="$workspace_root/$target"

  # The symlink mode renders nothing: the file it links at carries the render already.
  if [ "$mode" = "symlink" ]; then
    render_symlink "$target_path" "$(dirname "$target_path")/AGENTS.md"
    return 0
  fi

  # CLAUDE.md is the one always-on file Claude loads, so it keeps the level's own identity.
  [ "$(basename "$target")" != "CLAUDE.md" ] || ASSEMBLY_SKIP_LEVEL_IDENTITY="false"

  local body
  case "$mode" in
    copy)
      if [ -z "$concept" ]; then
        echo "Fail: copy mode writes one concept and needs --concept." >&2
        exit 2
      fi
      body="$(assemble_concept "$workspace_root" "$workspace_type_dir" "$level" "$concept" "$routing_source")"
      mkdir -p "$(dirname "$target_path")"
      {
        echo "# $(_concept_title "$concept")"
        echo ""
        printf '%s\n' "$body" | shift_headings_to_base 2
      } > "$target_path"
      ;;
    append)
      body="$(assemble_routing_file "$workspace_root" "$workspace_type_dir" "$level" "$routing_source")"
      append_generated "$target_path" "$body"
      ;;
    *)
      echo "Fail: unrecognized render mode '$mode' — this renderer implements copy, append and symlink." >&2
      exit 1
      ;;
  esac

  echo "Generated: $target_path"
}

# Allow sourcing for tests without running main.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
fi
