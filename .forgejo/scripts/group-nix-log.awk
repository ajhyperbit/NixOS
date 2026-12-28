# Fold `nix build` output for the Forgejo log view.
# Used by .forgejo/workflows/check-flake-update.yml; the raw output is kept in
# build.log separately, this only changes what the UI shows.
#
# - Everything up to and including the plan ("these N derivations will be built:",
#   "these N paths will be fetched (...):" and their store paths) stays visible.
# - From the first line after the plan, the output goes into a collapsible
#   "Build log" group.
# - Top-level `error:` blocks (the line and its indented continuation) are printed
#   outside the group so failures stay visible; the group reopens after each one.

function open_group(title) {
  print "::group::" title
  grouped = 1
}

function close_group() {
  if (grouped) print "::endgroup::"
  grouped = 0
}

BEGIN {
  seen_plan = 0  # a plan header has been printed
  started = 0    # past the plan: build output has begun
  grouped = 0    # inside a ::group::
  in_error = 0   # printing an error block outside the group
}

{
  plan_header = ($0 ~ /^th(ese|is) .*(will be built|will be fetched)/)
  plan_entry = seen_plan && !started && ($0 ~ /^  \/nix\/store\//)

  if (!started) {
    if (plan_header) seen_plan = 1
    if (plan_header || plan_entry || !seen_plan) {
      print
      fflush()
      next
    }
    started = 1
    open_group("Build log")
  }

  if ($0 ~ /^error:/) {
    close_group()
    in_error = 1
  } else if (in_error && $0 !~ /^([[:space:]]|$)/) {
    in_error = 0
    open_group("Build log (continued)")
  }

  print
  fflush()
}

END {
  close_group()
}
