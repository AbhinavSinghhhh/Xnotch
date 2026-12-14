#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT_DIR/Scripts/package-app.sh"
open -n "$ROOT_DIR/.build/packaged/XNotch.app"
