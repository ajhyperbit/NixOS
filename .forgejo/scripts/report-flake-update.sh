#!/usr/bin/env bash
# Report a check-flake-update run as a Forgejo issue. Called by
# .forgejo/workflows/check-flake-update.yml after the update and build steps.
#
# Every failure is sorted into one or more kinds, recorded as labels on the issue:
#   eval   evaluation, syntax, option or flake input error: needs a config change
#   build  a derivation failed to build
#   cache  a binary cache or other server returned an error
# When a later run succeeds, the issue gets one comment saying so. It is closed only
# if every kind it collected is `build`; `eval` and `cache` issues stay open for you
# to confirm and close. `flake-update/passing` marks that the success comment was
# made, so the next successful runs stay quiet until a new failure removes it.
#
# Environment: LABEL, TOPLEVEL, BUILD_TIMEOUT, UPDATE_STATUS, BUILD_STATUS, and the
# FORGEJO_* variables the runner sets. Reads update.log and build.log in the cwd.
# The failed update/build step already marks the run red, so this exits 0 once it
# has reported (or decided not to) and non-zero only if reporting itself failed.
set -euo pipefail

api_base="$FORGEJO_SERVER_URL/api/v1/repos/$FORGEJO_REPOSITORY"
passing="$LABEL/passing"

api() {
	curl -fsS -H "Authorization: token $FORGEJO_TOKEN" \
		-H 'Content-Type: application/json' "$api_base$1" "${@:2}"
}

# FORGEJO_SERVER_URL is the address the runner uses (http://127.0.0.1:3000 here);
# links in issues need the public one, which the repo's html_url carries.
repo_url=$(api "" | jq -r '.html_url // empty')
run_url="${repo_url:-$FORGEJO_SERVER_URL/$FORGEJO_REPOSITORY}/actions/runs/$FORGEJO_RUN_NUMBER"
strip() { sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$@"; }

label_description() {
	case "$1" in
	"$LABEL") echo "Automated flake.lock update check" ;;
	*/eval) echo "Evaluation, syntax, option or input error: needs a config change" ;;
	*/build) echo "A derivation failed to build" ;;
	*/cache) echo "A binary cache or other server returned an error" ;;
	*/passing) echo "The latest flake.lock update check passed" ;;
	esac
}

# Print the id of label $1, creating it if needed.
label_id() {
	local id
	id=$(api "/labels?limit=100" | jq -r --arg n "$1" '.[] | select(.name == $n) | .id' | head -n 1)
	if [ -z "$id" ]; then
		id=$(jq -n --arg n "$1" --arg d "$(label_description "$1")" \
			'{name: $n, color: "#d93f0b", description: $d}' |
			api /labels -X POST -d @- | jq -r .id)
	fi
	echo "$id"
}

comment() {
	jq -n --rawfile body "$2" '{body: $body}' |
		api "/issues/$1/comments" -X POST -d @- >/dev/null
}

if [ "$UPDATE_STATUS" = 0 ] && [ "$BUILD_STATUS" = 124 ]; then
	echo "::warning::Build did not finish within $BUILD_TIMEOUT; no issue opened."
	exit 0
fi

issue=$(api "/issues?state=open&type=issues&labels=$LABEL&limit=1")
open=$(jq -r '.[0].number // empty' <<<"$issue")
labels=$(jq -r '.[0].labels[]?.name' <<<"$issue")
has() { grep -qxF "$LABEL/$1" <<<"$labels"; }

# --- Success ------------------------------------------------------------------
if [ "$UPDATE_STATUS" = 0 ] && [ "$BUILD_STATUS" = 0 ]; then
	echo "Build with the updated flake.lock succeeded."
	if [ -z "$open" ]; then exit 0; fi
	if has passing; then
		echo "#$open already notes that the check passes; leaving it alone."
		exit 0
	fi

	{
		echo "The system builds again with today's \`flake.lock\` update ([run]($run_url))."
		echo
		has eval && echo "- **eval:** the evaluation error no longer occurs. Check it was actually fixed, then close this issue."
		has cache && echo "- **cache:** the cache/server error no longer occurs; the server is reachable and serving again."
		has build && echo "- **build:** the failing build now succeeds."
	} >ok.md

	if has eval || has cache; then
		echo >>ok.md
		echo "Leaving this open for you to close (only build failures are closed automatically)." >>ok.md
		comment "$open" ok.md
		jq -n --argjson id "$(label_id "$passing")" '{labels: [$id]}' |
			api "/issues/$open/labels" -X POST -d @- >/dev/null
		echo "Commented on #$open (left open)"
	else
		echo >>ok.md
		echo "Closing this. Reopen it if the original problem wasn't actually resolved." >>ok.md
		comment "$open" ok.md
		api "/issues/$open" -X PATCH -d '{"state":"closed"}' >/dev/null
		echo "Closed #$open"
	fi
	exit 0
fi

# --- Failure ------------------------------------------------------------------
if [ "$UPDATE_STATUS" != 0 ]; then
	stage="nix flake update"
	log=update.log
else
	stage="nix build $TOPLEVEL"
	log=build.log
fi
strip "$log" >clean.log

# Nix error blocks: each `error:` line plus its indented continuation lines (eval
# traces, "last N log lines" of a failed builder). Fall back to the end of the log.
awk '/^error:/ {p=1; print; next}
     p && (/^[[:space:]]/ || /^$/) {print; next}
     {p=0}' clean.log >errors.txt
[ -s errors.txt ] || tail -n 60 clean.log >errors.txt

# Problems on this machine's side (no internet/DNS, nix-daemon unreachable, GitHub
# rate limit) aren't reported: a run hit by one can't finish anyway, and the next
# run tries again.
transient='Could(n.t| not) resolve host|Network is unreachable|cannot connect to socket|API rate limit exceeded'
if grep -Eiq "$transient" errors.txt; then
	echo "::warning::Failed on a local network or nix-daemon problem; no issue opened:"
	grep -Ei "$transient" errors.txt | head -n 5
	exit 0
fi

# Sort the failure into kinds, from the top-level `error:` lines only (a failed
# builder's own log lines are indented and don't count).
cache_re='unable to download|HTTP error|Timeout was reached|Connection (timed out|reset|refused)|SSL|no substituter'
# Nix's wording differs by version: "Cannot build '...'. Reason: ..." (current) and
# "builder for '...' failed" / "N dependencies of derivation ... failed to build" (older).
build_re="Cannot build '|builder for .* failed|dependencies of derivation .* failed to build|build of .* failed"
kinds=()
if [ "$UPDATE_STATUS" != 0 ]; then
	kinds=(eval) # a failing `nix flake update` means an input needs attention
else
	top=$(grep '^error:' errors.txt || true)
	if [ -z "$top" ]; then
		kinds=(eval) # unrecognised: keep it open until a human looks
	else
		grep -Eq "$cache_re" <<<"$top" && kinds+=(cache)
		grep -Eq "$build_re" <<<"$top" && kinds+=(build)
		grep -Ev "$cache_re|$build_re" <<<"$top" | grep -q . && kinds+=(eval)
	fi
fi
kind_list=$(printf '%s, ' "${kinds[@]}")
kind_list=${kind_list%, }

# Summary of errors.txt for the top of the issue. With --keep-going nix prints one
# "Cannot build" block per derivation that only failed because a dependency did;
# those are dropped (and counted), as are repeated blocks and output paths. Each
# real builder failure keeps only its last 10 log lines. Other errors (evaluation,
# cache) are kept whole. The full text goes in a collapsed section below it.
awk '
function flush(   i, start) {
	if (head == "") return
	if (dep) { ndep++ }
	else if (!(head in seen)) {
		seen[head] = 1
		print head
		for (i = 1; i <= nbody; i++) print body[i]
		start = nlog > 10 ? nlog - 9 : 1
		if (nlog > 10) print "       > ... (" nlog - 10 " earlier log lines in the full error below)"
		for (i = start; i <= nlog; i++) print logl[i]
		if (hint != "") print hint
	}
	head = ""; nbody = 0; nlog = 0; dep = 0; paths = 0; hint = ""
}
/^error:/ { flush(); head = $0; next }
head == "" { next }
/^       Reason: [0-9]+ dependenc(y|ies) failed/ { dep = 1; next }
/^       Output paths:/ { paths = 1; next }
paths && /^         \/nix\/store\// { next }
{ paths = 0 }
/^       >( |$)/ { logl[++nlog] = $0; next }
/^       Last [0-9]+ log lines:/ { next }
/^       For full logs, run:/ { next }
/^         nix log / { hint = "       (full build log: " substr($0, 10) ")"; next }
{ body[++nbody] = $0 }
END {
	flush()
	if (ndep) print "\n(" ndep " more derivation(s) failed only because a dependency above failed.)"
}' errors.txt >summary.txt
[ -s summary.txt ] || cp errors.txt summary.txt

summary=$(head -c 8000 summary.txt)
errors=$(head -c 20000 errors.txt)
tail=$(tail -n 1000 clean.log | tail -c 60000)
updated=$(strip update.log | head -c 8000)
date=$(date +%Y-%m-%d)

cat >body.md <<EOF
The system no longer builds with an updated \`flake.lock\` ($date).

- **Kind:** $kind_list
- **Failed step:** \`$stage\`
- **Run:** $run_url (full log)

### Error

\`\`\`\`text
$summary
\`\`\`\`

<details>
<summary>Full error output</summary>

\`\`\`\`text
$errors
\`\`\`\`

</details>

<details>
<summary>Updated inputs</summary>

\`\`\`\`text
$updated
\`\`\`\`

</details>

<details>
<summary>Log (last 1000 lines)</summary>

\`\`\`\`text
$tail
\`\`\`\`

</details>
EOF

ids=$(for k in "${kinds[@]}"; do label_id "$LABEL/$k"; done | jq -s .)

if [ -n "$open" ]; then
	comment "$open" body.md
	jq -n --argjson ids "$ids" '{labels: $ids}' |
		api "/issues/$open/labels" -X POST -d @- >/dev/null
	if has passing; then
		api "/issues/$open/labels/$(label_id "$passing")" -X DELETE >/dev/null
	fi
	echo "Commented on #$open ($kind_list)"
else
	jq -n --rawfile body body.md --arg title "flake.lock update breaks the build ($date)" \
		--argjson ids "$ids" --argjson main "$(label_id "$LABEL")" \
		'{title: $title, body: $body, labels: ([$main] + $ids)}' |
		api /issues -X POST -d @- | jq -r --arg k "$kind_list" '"Opened #\(.number) (\($k))"'
fi
