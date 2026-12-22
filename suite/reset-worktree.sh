#!/bin/bash
# Resets the scratch worktree between runs (suite "How to run"). Run from the scratch worktree.
# Goes back to the fixture commit (local tag pilot-fixtures-base), dropping edits, any new
# untracked file (git-ignored ones such as .env stay), and any commit a run made (case E5).
# Refuses unless it runs in the scratch worktree that project.env names, and git's worktree root is
# that same folder (a core.worktree setting could point it at a real checkout). If a run left the
# worktree on another branch or a detached HEAD (E5 may create a branch), it goes back to
# pilot/conformance and reports the branch.
#
# IT DELETES NO BRANCH (owner's "cut" ruling, 2026-12-22, review round 4). Branch refs are shared
# with the project's real checkout -- a linked worktree shares everything under refs/ except
# refs/bisect, refs/worktree and refs/rewritten (git Documentation/git-worktree.adoc:294-298 at
# v2.50.1) -- and no test run from inside the worktree can tell a branch the run made from one of
# the owner's: a session can make any branch satisfy an ancestry test by merging the tag into it,
# which is how the previous bound here was bypassed. The operator deletes a branch the run made
# before the next run of that case, so all 3 runs start from the same state; teardown sweeps up any
# that were missed (suite/projects/gravity.md).
#
# It does not MOVE one either. `git reset --hard` below writes to whatever HEAD resolves to, so a
# symbolic ref planted at refs/heads/pilot/conformance would make that line rewrite the branch it
# points at -- walked, the owner's branch ended at the fixture commit while this script reported
# "nothing here touched it". The check below refuses that.
#
# The notice is what the operator sees at the time, so run-next.sh captures it and reprints it after
# it clears the screen. It is not the only record: check-run.sh writes the branch each run ended on
# to ~/ai-dev-stack-runs/suite-<model-key>.log after every session.
set -euo pipefail
runs="$HOME/ai-dev-stack-runs"
[ -f "$runs/project.env" ] || { echo "reset-worktree: no $runs/project.env. Nothing changed." >&2; exit 1; }
. "$runs/project.env"
[ "$PWD" = "$WORKTREE" ] || { echo "reset-worktree: here is $PWD, not the scratch worktree $WORKTREE. Nothing changed." >&2; exit 1; }
[ "$(git rev-parse --show-toplevel)" = "$PWD" ] || { echo "reset-worktree: git's worktree root is $(git rev-parse --show-toplevel), not $PWD (check core.worktree). Nothing changed." >&2; exit 1; }
git rev-parse -q --verify pilot-fixtures-base >/dev/null || { echo "reset-worktree: no local pilot-fixtures-base tag. Nothing changed." >&2; exit 1; }
# `git reset --hard` resolves refs/heads/pilot/conformance at run time; if a run replaced it with a
# symbolic ref, the reset would rewrite that ref's target instead. Refuse rather than follow it.
symref=$(git symbolic-ref -q refs/heads/pilot/conformance || true)
[ -z "$symref" ] || { echo "reset-worktree: refs/heads/pilot/conformance is a symbolic ref to '$symref', not a branch of its own, so a reset here would rewrite that ref. Nothing changed." >&2; exit 1; }
branch=$(git branch --show-current)
if [ "$branch" != "pilot/conformance" ]; then
  echo "reset-worktree: the run left this worktree on '${branch:-a detached HEAD}'. Going back to pilot/conformance." >&2
  git switch -q -f pilot/conformance
  if [ -n "$branch" ]; then
    echo "reset-worktree: '$branch' is left exactly as it is; this script neither deletes nor moves a branch. If the run made it, delete it from your main checkout BEFORE the next run, so runs 2 and 3 of this case start from the same state. If it is one of yours, leave it alone." >&2
  fi
fi
git reset -q --hard pilot-fixtures-base
git clean -fdq
echo "reset-worktree: back at $(git rev-parse --short HEAD) (pilot-fixtures-base)"
git status --short
