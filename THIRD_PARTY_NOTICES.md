# Third-party notices

LogLens is MIT-licensed. It bundles one third-party executable and uses one
sample file for its self-test.

## evtx_dump 0.16.1

- Project: https://github.com/omerbenamram/evtx
- License: Apache License 2.0
- Bundled at: `Vendor/bin/evtx_dump`, copied to `LogLens.app/Contents/Resources/evtx_dump`
- Purpose: parses Windows `.evtx` files locally and prints JSON lines.

The full license text is in [`Vendor/evtx_dump-LICENSE.txt`](Vendor/evtx_dump-LICENSE.txt).
The binary is built and published by the evtx project for macOS arm64.

Copyright and license notices for the evtx project remain with its authors.
LogLens does not modify the binary.

## sample-security.evtx

- Source: the evtx project's test corpus (`samples/security.evtx`, distributed with the evtx crate under MIT/Apache-2.0).
- Bundled at: `fixtures/sample-security.evtx`, copied into the app for the self-test only.
- Purpose: proves that the real `.evtx` parser path works in the installed app.
- Contents: a small, benign Windows Security log from 2016.

## Apple frameworks

LogLens imports SwiftUI, AppKit, Foundation, UniformTypeIdentifiers, and IOKit.
Those frameworks are provided by macOS and are not redistributed with the app.
SF Symbols are used through the system API.
