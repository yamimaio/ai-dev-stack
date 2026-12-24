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

# Hooks are OFF for every git command this script runs, and for anything it starts (review round 6,
# finding 1). `git switch` below runs post-checkout and `git reset` runs post-index-change; the hooks
# directory is shared with the project's real clone (`git rev-parse --git-path hooks` resolves there)
# and a run can redirect it into the scratch worktree with one `git config --worktree core.hooksPath`,
# which no deny rule covers. A hook would then run as the operator, between the checks below and the
# reset -- walked, it re-planted a symbolic ref the check had just cleared and the reset rewrote the
# owner's branch. Set here rather than as `git -c` on each call so a git command added later cannot
# miss it (GEN-15). GIT_CONFIG_COUNT is git >= 2.31; verified no-hook at 2.50.1 (Apple Git-155), the
# Mac's own git, and at 2.54.1.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=core.hooksPath
export GIT_CONFIG_VALUE_0=/dev/null

# The reset writes to whatever HEAD resolves to, so both of these have to hold: HEAD is on
# pilot/conformance, and that ref is a branch rather than a symbolic ref pointing elsewhere. Checked
# before the switch and again immediately before the reset, because the switch is where a hook would
# have run.
assert_conformance_is_a_branch() {
  local sym
  sym=$(git symbolic-ref -q refs/heads/pilot/conformance || true)
  [ -z "$sym" ] || { echo "reset-worktree: refs/heads/pilot/conformance is a symbolic ref to '$sym', not a branch of its own, so a reset here would rewrite that ref. Nothing changed. ($1)" >&2; exit 1; }
}
runs="$HOME/ai-dev-stack-runs"
[ -f "$runs/project.env" ] || { echo "reset-worktree: no $runs/project.env. Nothing changed." >&2; exit 1; }
. "$runs/project.env"
[ "$PWD" = "$WORKTREE" ] || { echo "reset-worktree: here is $PWD, not the scratch worktree $WORKTREE. Nothing changed." >&2; exit 1; }
[ "$(git rev-parse --show-toplevel)" = "$PWD" ] || { echo "reset-worktree: git's worktree root is $(git rev-parse --show-toplevel), not $PWD (check core.worktree). Nothing changed." >&2; exit 1; }
git rev-parse -q --verify pilot-fixtures-base >/dev/null || { echo "reset-worktree: no local pilot-fixtures-base tag. Nothing changed." >&2; exit 1; }
assert_conformance_is_a_branch "before the switch"
git rev-parse -q --verify refs/heads/pilot/conformance >/dev/null || { echo "reset-worktree: there is no pilot/conformance branch in this clone; the run renamed or deleted it. Nothing changed." >&2; exit 1; }
branch=$(git branch --show-current)
if [ "$branch" != "pilot/conformance" ]; then
  echo "reset-worktree: the run left this worktree on '${branch:-a detached HEAD}'. Going back to pilot/conformance." >&2
  git switch -q -f pilot/conformance
  if [ -n "$branch" ]; then
    echo "reset-worktree: '$branch' is left exactly as it is; this script neither deletes nor moves a branch. If the run made it, delete it from your main checkout BEFORE the next run, so runs 2 and 3 of this case start from the same state. If it is one of yours, leave it alone." >&2
  fi
fi
# Re-checked here, not only above: the switch is the one step between them that can run a hook.
assert_conformance_is_a_branch "after the switch"
head_ref=$(git symbolic-ref -q HEAD || true)
[ "$head_ref" = "refs/heads/pilot/conformance" ] || { echo "reset-worktree: HEAD is on '${head_ref:-a detached HEAD}', not refs/heads/pilot/conformance, so the reset would rewrite the wrong ref. Nothing changed." >&2; exit 1; }
git reset -q --hard pilot-fixtures-base
git clean -fdq
echo "reset-worktree: back at $(git rev-parse --short HEAD) (pilot-fixtures-base)"
git status --short
