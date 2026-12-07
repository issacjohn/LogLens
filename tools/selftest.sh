#!/bin/zsh
# Runs the in-app self-test. Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/app.loglens.mac.savedState
~/Applications/LogLens.app/Contents/MacOS/LogLens --selftest
