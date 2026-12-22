#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="$(mktemp -d "${TMPDIR:-/tmp}/whats-next-test.XXXXXX")"
trap 'rm -rf "$BIN"' EXIT

swiftc -swift-version 6 -Onone WhatsNext/Model/*.swift Tests/calendar-test.swift -o "$BIN/calendar-test"
"$BIN/calendar-test"
