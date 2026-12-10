#!/bin/bash
# Prints a commit id for ab_gym.sh's REV=: HEAD with some files swapped for the copies given. Use it when HEAD's copy of a file
# can't be the "before" (other work in that file since HEAD that the rest of the tree needs to compile), so the "before" is the
# working tree's file with just the fix taken out.
# Usage: tools/bot_gym/rev_with.sh <repo path> <before copy> [<repo path> <before copy> ...]
#   REV=$(tools/bot_gym/rev_with.sh hippiestation/code/modules/bots_ai/bot_reflexes.dm /tmp/reflexes_before.dm) \
#     tools/bot_gym/ab_gym.sh "slides off" 3 hippiestation/code/modules/bots_ai/bot_reflexes.dm
# It uses a scratch index and makes no branch or tag, so the real index and every ref stay as they are. The commit is left
# unreferenced and git's gc drops it in time.
set -e
cd "$(git rev-parse --show-toplevel)"
idx=$(mktemp)
trap 'rm -f "$idx"' EXIT
export GIT_INDEX_FILE="$idx"
git read-tree HEAD
while [ $# -ge 2 ]; do
  sha=$(git hash-object -w -- "$2")
  git update-index --add --cacheinfo 100644,"$sha","$1"
  shift 2
done
tree=$(git write-tree)
git commit-tree "$tree" -p HEAD -m "rev_with: before copies for an A/B"
