#!/bin/sh
# Writes the Copilot and Antigravity copies of shunt from the Claude Code
# files, which are the source of truth:
#   .github/plugin/agents/*.agent.md   the agents, with Copilot's model and tool names
#   antigravity/                       Antigravity's plugin folder: agents with its
#                                      model tier and tool names, and copies of the
#                                      skill, its gate and shunt.toml
# The models come from shunt.toml's [env.copilot] and [env.antigravity]. Run
# this after changing agents/, skills/, the hooks Antigravity uses
# (gate-antigravity.sh, gate-core, config) or shunt.toml; tests/hooks/run fails while the copies are out of date. The
# manifests and hook files next to the copies are written by hand.
#
# usage: scripts/build-harnesses.sh [ROOT]   (default: this repository)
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
