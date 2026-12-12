#!/usr/bin/env bash
# Takes the files of j-hc/revanced-magisk-module as they are, in place of the ones here.
#
#   xessex/sync-upstream.sh [repository URL] [branch, tag or commit]
#
# No merge, so no conflict: every file of upstream is replaced, and a file upstream deleted
# since the last sync (xessex/upstream-commit) is deleted. Never touched:
#  - .github/   the workflows of this repository (the ones of j-hc release publicly)
#  - xessex/    everything of Xessex (config, patches, Cloudflare bypass, Google Play)
#  - the keystores: a new key would change the signature of the APKs, and installed apps
#    could no longer be updated.
# The Xessex code is joined to utils.sh at build time (xessex/hooks.sh), not in the file.
set -euo pipefail

UPSTREAM=${1:-https://github.com/j-hc/revanced-magisk-module}
REF=${2:-main}
cd "$(git rev-parse --show-toplevel)"
KEEP='^(\.github/|xessex/|ks\.keystore$|ks-p12\.keystore$)'

echo "Fetching $UPSTREAM $REF"
# A branch by its full name first: this repository has a tag named main.
if git fetch -q "$UPSTREAM" "+refs/heads/$REF:refs/xessex/upstream" 2>/dev/null; then
	NEW=$(git rev-parse refs/xessex/upstream)
else
	git fetch -q "$UPSTREAM" "$REF"
	NEW=$(git rev-parse FETCH_HEAD)
fi
OLD=$(cat xessex/upstream-commit 2>/dev/null || true)

{ git ls-tree -r --name-only "$NEW" | grep -Ev "$KEEP" || true; } | while read -r f; do
	git checkout "$NEW" -- "$f"
done
if [ -n "$OLD" ] && git cat-file -e "$OLD^{commit}" 2>/dev/null; then
	{ git diff --name-only --diff-filter=D "$OLD" "$NEW" | grep -Ev "$KEEP" || true; } | while read -r f; do
		if [ -e "$f" ]; then git rm -qf "$f" && echo "Deleted, as upstream did: $f"; fi
	done
fi
echo "$NEW" >xessex/upstream-commit
git add -A xessex/upstream-commit
git status --short
echo "Upstream: $UPSTREAM @ $NEW"
