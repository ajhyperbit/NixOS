#!/usr/bin/env bash
# Build $TOPLEVEL for .forgejo/workflows/check-flake-update.yml within the run's
# CPU and time budget. Writes the raw output to $1, shows it folded in the log
# view, records status=<nix's exit code> in $FORGEJO_OUTPUT and exits with it.
#
# CPU: 3/4 of the CPU threads (nproc) on a schedule, 1/4 on a manual run, split
# into up to 2 parallel builds (--max-jobs) of --cores threads each (--cores is a
# thread count: it becomes make -j). The daemon honours both from the runner's
# non-trusted user. It's a soft cap: it sets how many builds run and the -j they
# get, not a hard cgroup limit.
# Time: manual runs have no limit. Scheduled runs share one deadline (DEADLINE,
# epoch seconds) across every build, so the run ends in time (see the workflow).
#
# Stopping the nix client makes the daemon abandon its builds. --pdeathsig makes
# sure it is stopped when the job is cancelled or times out: the runner only
# kills the step's shell, which would otherwise leave timeout and nix running on
# their own. Tested with kill -9 of the step shell.
set -uo pipefail

log=$1
total=$(nproc)
run=(setpriv --pdeathsig KILL --)
if [ "$FORGEJO_EVENT_NAME" = workflow_dispatch ]; then
	budget=$((total / 4))
	limit="no time limit"
else
	budget=$((total * 3 / 4))
	left=$((DEADLINE - $(date +%s)))
	if [ "$left" -lt 60 ]; then
		echo "::warning::No time left before the cut-off; not building."
		echo "status=124" >>"$FORGEJO_OUTPUT"
		exit 124
	fi
	run+=(timeout --foreground "${left}s" setpriv --pdeathsig TERM --)
	limit="cut off in $((left / 60)) min"
fi
[ "$budget" -ge 1 ] || budget=1
jobs=$((budget >= 2 ? 2 : 1))
threads=$((budget / jobs))
echo "Building with $jobs parallel build(s) x $threads thread(s) = $((jobs * threads)) of $total CPU threads, $limit."

# -L: include build logs of failing derivations; --keep-going: report every
# failure in one run instead of stopping at the first. The awk filter only folds
# the build output in the log view (the plan and errors stay visible).
"${run[@]}" nix build "$TOPLEVEL" --no-link -L --keep-going \
	--max-jobs "$jobs" --cores "$threads" 2>&1 |
	tee "$log" | awk -f .forgejo/scripts/group-nix-log.awk
status=${PIPESTATUS[0]}
echo "status=$status" >>"$FORGEJO_OUTPUT"
exit "$status"
