#!/usr/bin/env bash
# Generates a short-lived installation access token for the ccip-monitor-bot GitHub App.
# Usage: ./scripts/bot-token.sh
# Requires: node, gh CLI, .env file with GITHUB_APP_CLIENT_ID, GITHUB_APP_INSTALLATION_ID, GITHUB_APP_PEM_PATH

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/../.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "Error: .env file not found at $ENV_FILE" >&2
  echo "Copy .env.example to .env and fill in the values." >&2
  exit 1
fi

source "$ENV_FILE"

if [ -z "${GITHUB_APP_CLIENT_ID:-}" ] || [ -z "${GITHUB_APP_INSTALLATION_ID:-}" ] || [ -z "${GITHUB_APP_PEM_PATH:-}" ]; then
  echo "Error: Missing required .env variables. See .env.example" >&2
  exit 1
fi

if [ ! -f "$GITHUB_APP_PEM_PATH" ]; then
  echo "Error: Private key not found at $GITHUB_APP_PEM_PATH" >&2
  exit 1
fi

# Generate JWT using Node.js
JWT=$(node -e "
const crypto = require('crypto');
const fs = require('fs');
const pem = fs.readFileSync('${GITHUB_APP_PEM_PATH}', 'utf8');
const now = Math.floor(Date.now() / 1000);
const header = Buffer.from(JSON.stringify({alg: 'RS256', typ: 'JWT'})).toString('base64url');
const payload = Buffer.from(JSON.stringify({iat: now - 60, exp: now + 600, iss: '${GITHUB_APP_CLIENT_ID}'})).toString('base64url');
const unsigned = header + '.' + payload;
const signature = crypto.createSign('RSA-SHA256').update(unsigned).sign(pem, 'base64url');
console.log(unsigned + '.' + signature);
")

# Exchange JWT for installation access token
gh api "/app/installations/${GITHUB_APP_INSTALLATION_ID}/access_tokens" \
  --method POST \
  -H "Authorization: Bearer $JWT" \
  --jq '.token'
