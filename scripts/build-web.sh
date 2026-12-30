#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
moon build cmd/web --target js --release --deny-warn
cp _build/js/release/build/cmd/web/web.js web/engine.js
