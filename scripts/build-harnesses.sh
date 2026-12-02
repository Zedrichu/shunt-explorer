#!/bin/sh
# Writes the Copilot and Antigravity copies from the Claude Code files, with
# models from shunt.toml. Their manifests and hook files are hand-written.
# usage: scripts/build-harnesses.sh [ROOT]  (default: this repository)
set -eu
src=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$src}

default() { # HARNESS KEY -> shunt.toml's default for that harness
  SHUNT_CONFIG=/nonexistent SHUNT_HARNESS=$1 sh -c '. "$(dirname "$0")/config"; shunt_default "$1"' "$src/hooks/gate-claude.sh" "$2"
}

agent() { # NAME TARGET MODEL TOOLS
  mkdir -p "$(dirname "$2")"
  {
    printf -- '---\n# Written by scripts/build-harnesses.sh from agents/%s.md; edit that file instead.\n' "$1"
    grep -E '^(name|description):' "$src/agents/$1.md"
    printf 'tools: %s\nmodel: %s\n---\n' "$4" "$3"
    awk 'n >= 2; /^---$/ { n++ }' "$src/agents/$1.md" # the body, after the frontmatter
  } >"$2"
}

c=$out/.github/plugin/agents
agent reader "$c/reader.agent.md" "$(default copilot reader_model)" '[view, grep, glob]'
rm -f "$c/writer.agent.md" # remove the retired generated agent

a=$out/antigravity
agent reader "$a/agents/reader.md" "$(default antigravity reader_model)" '[view_file, grep_search, find_by_name, list_dir]'
rm -f "$a/agents/writer.md"
rm -f "$a/skills/shunt-reader/SKILL.md" # remove the old generated skill name
mkdir -p "$a/skills/shunt" "$a/hooks"
cp "$src/skills/shunt/SKILL.md" "$a/skills/shunt/SKILL.md"
cp "$src/hooks/gate-antigravity.sh" "$src/hooks/gate-core" "$src/hooks/config" "$a/hooks/"
cp "$src/shunt.toml" "$a/shunt.toml"
