#!/usr/bin/env bash
# PRT-01 THROWAWAY runner: isolated daemon (never the live Emacs).
# Usage: run.sh FILE.el   -- FILE.el's last form's value is printed.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
name="prt01-$$"
cleanup() { pkill -9 -f "daemon=$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
for _ in 1 2 3; do
  emacs -Q --daemon="$name" --eval "(load \"$here/prototype.el\")" >/dev/null 2>&1
  sleep 1
  [ "$(emacsclient -s "$name" --eval '(+ 1 1)' 2>/dev/null)" = "2" ] && ok=1 && break
done
[ -n "${ok:-}" ] || { echo "daemon failed" >&2; exit 1; }
emacsclient -s "$name" --eval "(progn (setq prt-log-file \"$here/log.txt\") (load \"$(realpath "$1")\") prt-result)"
