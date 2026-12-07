#!/bin/zsh
# Development check: runs a real log show through HistoryLoader and prints
# the event count and duration.
set -euo pipefail
here=${0:A:h}
out=$(mktemp -d)/history-smoke
swiftc -swift-version 6 -parse-as-library -target arm64-apple-macosx15.0 \
  -o "$out" \
  "$here/history-smoke.swift" \
  "$here/../Sources/LogLens/Models.swift" \
  "$here/../Sources/LogLens/Core/LogParsing.swift" \
  "$here/../Sources/LogLens/Core/ProcessRunner.swift" \
  "$here/../Sources/LogLens/Core/HistoryLoader.swift"
"$out"
