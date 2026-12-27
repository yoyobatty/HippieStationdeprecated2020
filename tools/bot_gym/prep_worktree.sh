#!/bin/bash
# Gets a fresh git worktree ready for bot work. Git ignores our DLLs, the SS13App engine and the bot skill, and the gym
# runs badly or not at all without them.
# Usage: tools/bot_gym/prep_worktree.sh [worktree, default the one you're in]
# Everything is copied, no junctions, so deleting the worktree later can't reach into the main checkout.
set -eu
WT="$(cd "${1:-.}" && git rev-parse --show-toplevel)"
MAIN="$(cd "$WT" && git worktree list --porcelain | sed -n '1s/^worktree //p')"
if [ "$(cd "$WT" && pwd -P)" = "$(cd "$MAIN" && pwd -P)" ]; then echo "$WT is the main checkout, nothing to do"; exit 1; fi
cp -p "$MAIN"/*.dll "$WT"/
mkdir -p "$WT/data/ss13app" "$WT/.claude/skills"
for f in ss13_server.exe x64 fast_forward.patch; do
	if [ -e "$MAIN/data/ss13app/$f" ]; then cp -rp "$MAIN/data/ss13app/$f" "$WT/data/ss13app/"; fi
done
cp -rp "$MAIN/.claude/skills/bot-ai-testing" "$WT/.claude/skills/"
# The lint binary and the gym's times are ignored too
if [ -d "$MAIN/tools/lint/bin" ]; then mkdir -p "$WT/tools/lint/bin"; cp -rpn "$MAIN/tools/lint/bin/." "$WT/tools/lint/bin/"; fi
if [ -f "$MAIN/data/bot_gym_times.json" ]; then cp -p "$MAIN/data/bot_gym_times.json" "$WT/data/"; fi
echo "Ready: $WT ($(ls "$WT"/*.dll | wc -l) DLLs, from $MAIN)"
