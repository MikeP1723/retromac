#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds RetromacCore and runs its tests in a Linux container. Needs Docker.
#   scripts/linux-test.sh [swift test arguments, e.g. --filter Importer]
set -euo pipefail
cd "$(dirname "$0")/.."
docker build -q -t retromac-linux scripts/linux >/dev/null
# The source is mounted read-write only because SwiftPM writes Package.resolved beside Package.swift.
exec docker run --rm -v "$PWD":/src -v retromac-linux-build-user:/build -w /src retromac-linux \
    bash -c 'mkdir -p "$HOME" && swift build --scratch-path /build --build-tests && swift test --scratch-path /build --skip-build "$@"' -- "$@"
