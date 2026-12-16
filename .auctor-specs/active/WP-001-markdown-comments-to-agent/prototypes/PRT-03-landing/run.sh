#!/bin/sh
# Throwaway GUI Emacs; never your live one.
cd "$(dirname "$0")" && emacs -Q -g 110x32 -l prototype.el
