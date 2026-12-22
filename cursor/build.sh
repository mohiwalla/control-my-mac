#!/usr/bin/env bash
set -euo pipefail
dir="$(cd -- "$(dirname -- "$0")" && pwd)"
out="${1:-$HOME/.local/bin/cmm-cursor}"
mkdir -p "$(dirname -- "$out")"
swiftc -O -parse-as-library \
  "$dir/CursorMotion.swift" \
  "$dir/AgentPointer.swift" \
  "$dir/RaiseWatch.swift" \
  "$dir/CursorOverlay.swift" \
  -framework AppKit -framework QuartzCore -framework CoreGraphics \
  -o "$out"
echo "Built $out"
