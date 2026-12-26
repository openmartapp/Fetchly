#!/usr/bin/env bash
set -euo pipefail

# RapidLeech session rotation script for GitHub Actions Ubuntu runner
# Triggers the next workflow run via GitHub REST API

echo "=== Session Rotation ==="

# Required environment variables
: "${GH_DISPATCH_TOKEN:?GH_DISPATCH_TOKEN secret is required}"

# Configuration
WORKFLOW_FILE="server.yml"
API_VERSION="2026-03-10"

# Get repository information from GitHub Actions environment
REPO="${GITHUB_REPOSITORY:-}"
if [ -z "${REPO}" ]; then
  echo "ERROR: GITHUB_REPOSITORY environment variable is not set."
  exit 1
fi

OWNER="${REPO%%/*}"
REPO_NAME="${REPO#*/}"

echo "Repository: ${OWNER}/${REPO_NAME}"
echo "Workflow: ${WORKFLOW_FILE}"

# Dispatch the next workflow run
echo "Dispatching next workflow run..."
RESPONSE=$(curl -s -w "\n%{http_code}" \
  -X POST \
  -H "Accept: application/vnd.github+json" \
  -H "Authorization: Bearer ${GH_DISPATCH_TOKEN}" \
  -H "X-GitHub-Api-Version: ${API_VERSION}" \
  "https://api.github.com/repos/${OWNER}/${REPO_NAME}/actions/workflows/${WORKFLOW_FILE}/dispatches" \
  -d "{\"ref\": \"main\"}")

HTTP_CODE=$(echo "${RESPONSE}" | tail -n1)
BODY=$(echo "${RESPONSE}" | sed '$d')

if [ "${HTTP_CODE}" = "200" ]; then
  RUN_ID=$(echo "${BODY}" | grep -o '"workflow_run_id":[0-9]*' | grep -o '[0-9]*' || echo "unknown")
  echo "SUCCESS: Next workflow dispatched."
  echo "Workflow run ID: ${RUN_ID}"
  echo "View at: https://github.com/${OWNER}/${REPO_NAME}/actions/runs/${RUN_ID}"
else
  echo "ERROR: Workflow dispatch failed with HTTP ${HTTP_CODE}."
  echo "Response: ${BODY}"
  exit 1
fi

echo "=== Session Rotation Complete ==="
