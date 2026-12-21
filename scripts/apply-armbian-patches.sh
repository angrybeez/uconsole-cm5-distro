#!/usr/bin/env bash
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${1:-$HOME/armbian-build/userpatches}"
mkdir -p "$TARGET"
cp -a "$REPO_DIR/armbian/userpatches/." "$TARGET/"
echo "Applied userpatches to $TARGET"
