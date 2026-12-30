#!/bin/zsh
# Checks that Revoke's lists still cover the agents on this Mac, using the app's own
# rules. Run it after T3 Code, an editor, or an agent app updates:
#
#   Scripts/coverage-check.sh                       # every watched app installed here
#   Scripts/coverage-check.sh /path/to/Some.app     # one app, such as a download
#   Scripts/coverage-check.sh --registry file.json  # another copy of the ACP Registry
#
# What it looks for:
# 1. Agents in the ACP Registry T3 Code last fetched that Revoke has no row for.
# 2. Helper apps inside a watched app whose bundle ID isn't under the app's, such as
#    Grok Bot Computer Use: macOS lists those separately, so Revoke has to be told
#    whose they are.
# 3. Programs inside a watched app that can set themselves up as launchd jobs, such as
#    an editor's remote tunnel, and aren't tied to the app by signature. launchd starts
#    those with the app closed, so the network filter can't trace them back to it.
# 4. launchd jobs installed now that run a watched app's or CLI's program.
#
# It only reads. It exits 1 if it finds a gap, and names the list to add each to.
set -eu
cd "$(dirname "$0")/.."
build=${TMPDIR:-/tmp}/revoke-coverage-check
mkdir -p "$build"
swiftc -O -o "$build/coverage-check" Scripts/coverage-check/main.swift Shared/AgentCLI.swift App/Pane.swift App/Links.swift
exec "$build/coverage-check" "$@"
