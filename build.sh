#!/usr/bin/env bash
# Package module/ into release/PianoMax-<version>.zip via build.mjs.
set -euo pipefail
cd "$(dirname "$0")"
node build.mjs
