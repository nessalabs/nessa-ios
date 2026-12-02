#!/usr/bin/env bash
# Regression for the source verifiers (architecture, design system): they must refuse to pass when it cannot search, and
# still find a real violation when it can.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERIFIER="$HERE/verify_architecture.sh"
BASH_BIN="$(command -v bash)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

fixture() {
  local root="$work/$1"
  mkdir -p "$root/Sources/NessaFeatures/Domain" "$root/Sources/NessaFeatures/Application" \
    "$root/Sources/NessaFeatures/Presentation"
  printf 'import Foundation\n' >"$root/Sources/NessaFeatures/Domain/Clean.swift"
  printf 'import Foundation\n' >"$root/Sources/NessaFeatures/Application/Clean.swift"
  printf 'import SwiftUI\n' >"$root/Sources/NessaFeatures/Presentation/View.swift"
  echo "$root"
}

# A PATH holding only what the verifier needs besides the search tool.
tools="$work/tools"
mkdir -p "$tools"
for tool in dirname basename; do ln -s "$(command -v "$tool")" "$tools/$tool"; done

expect() {
  local name="$1" want="$2"
  shift 2
  local status=0
  "$@" >"$work/out" 2>&1 || status=$?
  if [[ "$status" -ne "$want" ]]; then
    echo "FAIL $name: exit $status, expected $want" >&2
    sed 's/^/  /' "$work/out" >&2
    failures=$((failures + 1))
  else
    echo "ok   $name"
  fi
}

clean="$(fixture clean)"
forbidden="$(fixture forbidden)"
printf 'import SwiftUI\n' >"$forbidden/Sources/NessaFeatures/Domain/Leak.swift"

expect "no ripgrep on PATH refuses to run" 2 \
  env PATH="$tools" NESSA_ARCHITECTURE_ROOT="$forbidden" "$BASH_BIN" "$VERIFIER"

expect "the design-system verifier also refuses without ripgrep" 2 \
  env PATH="$tools" "$BASH_BIN" "$HERE/verify_design_system.sh"

broken="$work/broken"
mkdir -p "$broken"
printf '#!/bin/sh\nexit 2\n' >"$broken/rg"
chmod +x "$broken/rg"
expect "a failing search is not a pass" 2 \
  env PATH="$broken:$tools" NESSA_ARCHITECTURE_ROOT="$clean" "$BASH_BIN" "$VERIFIER"

if command -v rg >/dev/null 2>&1; then
  expect "a forbidden Domain import is found" 1 \
    env NESSA_ARCHITECTURE_ROOT="$forbidden" "$BASH_BIN" "$VERIFIER"
  expect "a clean tree passes" 0 env NESSA_ARCHITECTURE_ROOT="$clean" "$BASH_BIN" "$VERIFIER"
else
  echo "FAIL ripgrep is needed to check a real violation" >&2
  failures=$((failures + 1))
fi

[[ "$failures" -eq 0 ]]
