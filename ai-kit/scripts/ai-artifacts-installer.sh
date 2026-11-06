#!/bin/bash
# ai-artifacts-installer.sh — installs this repository's AI artifacts (skills, today) into one
# harness's directory. Called by setup-ai-tools.sh once per selected harness.
#
# THIS FILE IS YOURS. Everything below this header is only the DEFAULT: it symlinks every skill
# under ai-kit/skills/. To use a custom installer, OVERWRITE THE BODY and keep ONLY this interface:
#   --target <dir>   install into <dir>, a harness's skill directory; idempotent; non-zero on failure
# Setup relies on nothing else, and the script must not assume which harness <dir> belongs to.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ai-artifacts-installer.sh --target <dir>

Installs this repository's AI artifacts into <dir>, one harness's skill directory. The default
body symlinks every ai-kit/skills/ skill (skipping one that carries its own setup.sh) relative into
<dir>, idempotently: a link already pointing at the same source is left alone; a link pointing
elsewhere, or a real file or directory, is refused without being replaced. Exits non-zero on
failure. Knows nothing of which harness <dir> belongs to.

Options:
  --target <dir>   Install into <dir>, a harness's skill directory. Required.
  -h, --help       Show this help and exit.
EOF
}

# This script lives at <repository>/ai-kit/scripts/ai-artifacts-installer.sh, so its repository is
# two levels above the directory holding it. Resolve a symlinked invocation to the real file first.
_src="${BASH_SOURCE[0]}"
while [ -h "$_src" ]; do
  _dir="$(cd "$(dirname "$_src")" && pwd)"
  _src="$(readlink "$_src")"
  [[ "$_src" != /* ]] && _src="$_dir/$_src"
done
SCRIPT_DIR="$(cd "$(dirname "$_src")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SKILLS_DIR="$REPO_DIR/ai-kit/skills"
unset _src _dir

# relative_path <from-dir> <to-dir>
#
# Prints the relative path from <from-dir> to <to-dir>, both resolved to absolute paths first
# (<from-dir> is created if absent; <to-dir> must exist). Self-contained — this script is copied
# into adopting repositories and sources nothing.
relative_path() {
  local from_abs to_abs
  if ! from_abs="$(cd "$1" 2>/dev/null && pwd)"; then
    mkdir -p "$1"
    from_abs="$(cd "$1" && pwd)"
  fi
  to_abs="$(cd "$2" && pwd)"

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

# link_skill <target-dir> <skill-name> <source-dir>
#
# Links <source-dir> into <target-dir>/<skill-name>, relative. Idempotent and never destructive:
# an existing link already pointing at the same source is left alone; a link pointing elsewhere, or
# a real file or directory, is refused (both sources named) without being replaced. Returns non-zero
# on a refusal so the caller can record it; every other skill still installs.
#
# Never runs rm on a path it did not create: a wrong link or a real path is reported, not removed.
link_skill() {
  local target="$1" name="$2" source_dir="$3"
  local link_path="$target/$name"
  local rel_source
  rel_source="$(relative_path "$target" "$source_dir")"

  if [ -L "$link_path" ]; then
    # A symlink already there: leave it only if it resolves to the same source, else refuse it.
    local existing existing_abs source_abs
    existing="$(readlink "$link_path")"
    existing_abs="$(cd "$(dirname "$link_path")" && cd "$existing" 2>/dev/null && pwd)" || existing_abs=""
    source_abs="$(cd "$source_dir" && pwd)"
    if [ -n "$existing_abs" ] && [ "$existing_abs" = "$source_abs" ]; then
      echo "Unchanged: $link_path -> $rel_source"
      return 0
    fi
    echo "Refused: $link_path already links to '$existing', not '$rel_source' (source $source_abs); left in place." >&2
    return 1
  fi

  if [ -e "$link_path" ]; then
    # A real file or directory occupies the name: refuse it, never remove it.
    echo "Refused: $link_path is a real path, not a link; '$source_dir' not installed there; left in place." >&2
    return 1
  fi

  ln -s "$rel_source" "$link_path"
  echo "Installed: $link_path -> $rel_source"
}

# install_artifacts <target-dir>
#
# Links every directory directly under this repository's ai-kit/skills/ that holds a SKILL.md and
# does not carry its own setup.sh (a templated skill installs itself) into <target-dir>. A refusal
# on one name does not stop the others; the function returns non-zero if any name was refused.
install_artifacts() {
  local target="$1"
  [ -d "$SKILLS_DIR" ] || { echo "Nothing to install: $SKILLS_DIR does not exist."; return 0; }

  mkdir -p "$target"

  local status=0
  local skill_md
  while IFS= read -r -d '' skill_md; do
    local skill_dir name
    skill_dir="$(dirname "$skill_md")"
    name="$(basename "$skill_dir")"
    if [ -f "$skill_dir/setup.sh" ]; then
      echo "Skipped: $name ($skill_dir) — carries its own setup.sh, installs itself" >&2
      continue
    fi
    link_skill "$target" "$name" "$skill_dir" || status=1
  done < <(find "$SKILLS_DIR" -mindepth 2 -maxdepth 2 -name SKILL.md -print0 | sort -z)

  return $status
}

main() {
  local target=""

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --target)
        [ "$#" -ge 2 ] || { echo "Error: --target requires a value." >&2; usage >&2; exit 2; }
        target="$2"; shift 2 ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        echo "Error: unrecognized argument '$1'." >&2; usage >&2; exit 2 ;;
    esac
  done

  [ -n "$target" ] || { echo "Error: --target is required." >&2; usage >&2; exit 2; }

  install_artifacts "$target"
}

# Allow sourcing for tests without running main.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
fi
