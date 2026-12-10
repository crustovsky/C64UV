#!/bin/sh
# Applies the repository's rules on GitHub from the files in .github/rulesets,
# so they are written down and the same in every repository of this family:
#   main          no deletion, no force-push, changes only through a pull
#                 request whose checks pass
#   release tags  v* tags cannot be deleted or moved once pushed
# and the settings that go with them. Safe to run again: an existing ruleset
# for the same target is replaced. Needs the repository to be public (or on a
# paid plan), and gh signed in as its owner.
set -eu
cd "$(dirname "$0")/.."
repo="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
for target in branch tag; do
    case $target in branch) file=.github/rulesets/main.json ;; tag) file=.github/rulesets/tags.json ;; esac
    id="$(gh api "repos/$repo/rulesets" -q "[.[] | select(.target == \"$target\")][0].id // empty")"
    if [ -n "$id" ]; then
        gh api -X PUT "repos/$repo/rulesets/$id" --input "$file" >/dev/null
        echo "$repo: ruleset for the $target updated"
    else
        gh api -X POST "repos/$repo/rulesets" --input "$file" >/dev/null
        echo "$repo: ruleset for the $target created"
    fi
done
# The older kind of branch protection would say the same thing twice.
if gh api "repos/$repo/branches/main/protection" >/dev/null 2>&1; then
    gh api -X DELETE "repos/$repo/branches/main/protection" >/dev/null
    echo "$repo: classic protection of main removed (the ruleset covers it)"
fi
gh api -X PATCH "repos/$repo" -F delete_branch_on_merge=true -F has_wiki=false -F has_projects=false >/dev/null
gh api -X PATCH "repos/$repo" --input - >/dev/null <<JSON
{"security_and_analysis": {"secret_scanning": {"status": "enabled"}, "secret_scanning_push_protection": {"status": "enabled"}}}
JSON
echo "$repo: merged branches are deleted, wiki and projects off, secret scanning with push protection on"
