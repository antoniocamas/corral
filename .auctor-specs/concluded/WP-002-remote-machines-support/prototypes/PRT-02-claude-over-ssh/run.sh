#!/usr/bin/env bash
# PRT-02 THROWAWAY runner: isolated daemon (never the live Emacs).
# Usage: run.sh FILE.el   -- log goes to log-FILE.txt beside it.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
name="prt02-$$"
log="$here/log-$(basename "$1" .el).txt"
: > "$log"
cleanup() { emacsclient -s "$name" --eval '(kill-emacs)' >/dev/null 2>&1; pkill -9 -f "daemon=$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
for _ in 1 2 3; do
  emacs -Q --daemon="$name" --eval "(load \"$here/prototype.el\")" >/dev/null 2>&1
  sleep 1
  [ "$(emacsclient -s "$name" --eval '(+ 1 1)' 2>/dev/null)" = "2" ] && ok=1 && break
done
[ -n "${ok:-}" ] || { echo "daemon failed" >&2; exit 1; }
emacsclient -s "$name" --eval "(progn (setq prt-log-file \"$log\" prt-t0 (float-time)) (load \"$(realpath "$1")\") 'done)"
cat "$log"
