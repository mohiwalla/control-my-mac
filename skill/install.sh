#!/usr/bin/env bash
# Copies the skill to where agents look: ~/.agents/skills (Codex, Cursor and others)
# and ~/.claude/skills (Claude Code). A link there is someone's own copy, so it stays.
#   skill/install.sh [folder with a SKILL.md]
set -euo pipefail
dir="${1:-$(cd -- "$(dirname -- "$0")" && pwd)}"
name="$(sed -n 's/^name: //p' "$dir/SKILL.md")"
places=("$HOME/.agents/skills")
if [[ -d "$HOME/.claude" ]]; then places+=("$HOME/.claude/skills"); fi
for place in "${places[@]}"; do
  if [[ -L "$place/$name" ]]; then
    echo "Kept your own skill at $place/$name"
    continue
  fi
  mkdir -p "$place/$name"
  install -m 644 "$dir/SKILL.md" "$place/$name/SKILL.md"
  echo "Added the skill to $place/$name"
done
