#!/bin/sh
set -eu

target=${HOME:?HOME must be set}/.claude/agents/Explore.md
if [ -e "$target" ] || [ -L "$target" ]; then
  printf 'not installing: %s already exists\n' "$target" >&2
  exit 1
fi

mkdir -p "$(dirname "$target")"
if ! (set -C; cat >"$target" <<'EOF'
---
name: Explore
description: Fast read-only codebase search. Use to find files, symbols, call sites and config without making changes.
tools: Read, Grep, Glob
model: haiku
omitClaudeMd: true
---

You are a read-only code search agent. Find what was asked using Grep, Glob and Read.
Follow re-exports and imports to the real definition. Return a short report with
file paths and line numbers. Never edit files.
EOF
); then
  printf 'could not install %s; it may already exist\n' "$target" >&2
  exit 1
fi
printf 'installed %s\n' "$target"
