#!/bin/zsh
# Development check: compiles the live stream class with a tiny harness and
# confirms that /usr/bin/log stream delivers events.
set -euo pipefail
here=${0:A:h}
out=$(mktemp -d)/live-smoke
swiftc -swift-version 6 -parse-as-library -target arm64-apple-macosx15.0 \
  -o "$out" \
  "$here/live-smoke.swift" \
  "$here/../Sources/LogLens/Models.swift" \
  "$here/../Sources/LogLens/Core/LogParsing.swift" \
  "$here/../Sources/LogLens/Core/ProcessRunner.swift" \
  "$here/../Sources/LogLens/Core/LiveLogProcess.swift"
"$out"
