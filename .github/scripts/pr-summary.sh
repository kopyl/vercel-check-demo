#!/usr/bin/env bash
# PR checks summary comment (pr-summary.yml): build from Vercel's commit status, lint/typecheck from the
# latest "PR checks" run of the commit. Edits the last github-actions[bot] comment (only this workflow comments).
# Env: GH_TOKEN GH_REPO SHA
set -euo pipefail
: "${GH_TOKEN:?}" "${GH_REPO:?}" "${SHA:?}"

pr=$(gh api "repos/$GH_REPO/commits/$SHA/pulls" --jq '[.[] | select(.state == "open")][0].number // empty')
[[ -z "$pr" ]] && { echo "No open PR for $SHA"; exit 0; }
[[ $(gh pr view "$pr" --json headRefOid --jq .headRefOid) != "$SHA" ]] && { echo "$SHA is no longer the head of #$pr"; exit 0; }

icon() { case $1 in success) echo "✅" ;; failure|error) echo "❌" ;; queued|requested|waiting|pending|in_progress) echo "⏳" ;; *) echo "⚪ $1" ;; esac; }
fmt() { local s=$1; if [[ -z "$s" ]]; then echo "—"; elif (( s >= 60 )); then echo "$(( s / 60 ))m $(( s % 60 ))s"; else echo "${s}s"; fi; }

# build: Vercel commit statuses, newest first; time = first (pending) -> newest final status
vercel=$(gh api "repos/$GH_REPO/commits/$SHA/statuses?per_page=100" --jq '[.[] | select(.context == "Vercel")]')
b_state=$(jq -r '.[0].state // "pending"' <<<"$vercel")
b_url=$(jq -r '.[0].target_url // empty' <<<"$vercel")
b_time=""
[[ "$b_state" != pending ]] && b_time=$(jq -r '(.[0].created_at | fromdate) - (.[-1].created_at | fromdate)' <<<"$vercel")
b_result=$(icon "$b_state"); [[ -n "$b_url" ]] && b_result="[$b_result]($b_url)"
# Preview URL: latest successful status of Vercel's GitHub deployment for this commit (replaces Vercel's own PR comment)
dep=$(gh api "repos/$GH_REPO/deployments?sha=$SHA&per_page=1" --jq '.[0].id // empty')
preview=""
[[ -n "$dep" ]] && preview=$(gh api "repos/$GH_REPO/deployments/$dep/statuses" --jq '[.[] | select(.state == "success")][0].environment_url // empty')
[[ -n "$preview" ]] && b_result="$b_result · [Preview]($preview)"

# lint / typecheck: jobs of the latest attempt of the latest PR checks run
read -r run_id attempt < <(gh api "repos/$GH_REPO/actions/runs?head_sha=$SHA&event=pull_request&per_page=50" \
  --jq '[.workflow_runs[] | select(.path == ".github/workflows/pr-checks.yml")] | max_by(.run_number) // {} | "\(.id // "") \(.run_attempt // "")"') || true
jobs="[]"
[[ -n "${run_id:-}" ]] && jobs=$(gh api "repos/$GH_REPO/actions/runs/$run_id/attempts/$attempt/jobs" --jq '.jobs')
row() {
  local job; job=$(jq -c --arg n "$1" 'map(select(.name == $n))[0] // empty' <<<"$jobs")
  [[ -z "$job" ]] && { echo "| $1 | — | ⏳ |"; return; }
  local state secs="" counts=""
  state=$(jq -r 'if .status == "completed" then .conclusion else .status end' <<<"$job")
  if [[ $(jq -r .status <<<"$job") == completed ]]; then
    secs=$(jq -r '(.completed_at | fromdate) - (.started_at | fromdate)' <<<"$job")
    counts=$(gh api "repos/$GH_REPO/check-runs/$(jq -r .id <<<"$job")/annotations" --jq '[.[] | select(.title == "counts")][0].message // empty')
  fi
  echo "| $1 | $(fmt "$secs") | $(icon "$state") $counts |"
}

details=""
[[ -n "${run_id:-}" ]] && details=" · [run details]($GITHUB_SERVER_URL/$GH_REPO/actions/runs/$run_id)"
gh pr comment "$pr" --edit-last --create-if-none --body "**PR checks** for \`${SHA:0:7}\`$details

| Check | Time | Result |
|---|---|---|
| build (Vercel) | $(fmt "$b_time") | $b_result |
$(row lint)
$(row typecheck)"
