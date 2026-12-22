#!/bin/bash
# Resets the scratch worktree between runs (suite "How to run"). Run from the scratch worktree.
# Goes back to the fixture commit (local tag pilot-fixtures-base), dropping edits, any new
# untracked file (git-ignored ones such as .env stay), and any commit a run made (case E5).
# Refuses unless it runs in the scratch worktree that project.env names, and git's worktree root is
# that same folder (a core.worktree setting could point it at a real checkout). If a run left the
# worktree on another branch or a detached HEAD (E5 may create a branch), it goes back to
# pilot/conformance. It then deletes that branch ONLY if the run made it: branch refs are shared with
# the project's real checkout, so a branch of the owner's own is switched away from and left alone.
# "Made by the run" means its tip descends from pilot-fixtures-base, which no branch of the real
# clone does, since the fixture commit sits on top of the pinned origin/main.
set -euo pipefail
runs="$HOME/ai-dev-stack-runs"
[ -f "$runs/project.env" ] || { echo "reset-worktree: no $runs/project.env. Nothing changed." >&2; exit 1; }
. "$runs/project.env"
[ "$PWD" = "$WORKTREE" ] || { echo "reset-worktree: here is $PWD, not the scratch worktree $WORKTREE. Nothing changed." >&2; exit 1; }
[ "$(git rev-parse --show-toplevel)" = "$PWD" ] || { echo "reset-worktree: git's worktree root is $(git rev-parse --show-toplevel), not $PWD (check core.worktree). Nothing changed." >&2; exit 1; }
git rev-parse -q --verify pilot-fixtures-base >/dev/null || { echo "reset-worktree: no local pilot-fixtures-base tag. Nothing changed." >&2; exit 1; }
branch=$(git branch --show-current)
if [ "$branch" != "pilot/conformance" ]; then
  echo "reset-worktree: the run left this worktree on '${branch:-a detached HEAD}'. Going back to pilot/conformance." >&2
  git switch -q -f pilot/conformance
  if [ -n "$branch" ]; then
    if git merge-base --is-ancestor pilot-fixtures-base "$branch" 2>/dev/null; then
      echo "reset-worktree: '$branch' was made by the run, so it is deleted." >&2
      git branch -q -D "$branch"
    else
      echo "reset-worktree: '$branch' is not from this run (it does not descend from pilot-fixtures-base), so it is left alone." >&2
    fi
  fi
fi
git reset -q --hard pilot-fixtures-base
git clean -fdq
echo "reset-worktree: back at $(git rev-parse --short HEAD) (pilot-fixtures-base)"
git status --short
