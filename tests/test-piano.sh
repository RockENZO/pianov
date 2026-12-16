#!/bin/bash
# Builds and runs the parser, keyboard-layout and playback regression checks on macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/pianov-tests.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT
swiftc -module-cache-path "$test_dir/module-cache" -o "$test_dir/piano-tests" \
  pianov/{MidiFile,KeyboardLayout,PianoViewModel}.swift tests/PianoTests.swift
"$test_dir/piano-tests"
