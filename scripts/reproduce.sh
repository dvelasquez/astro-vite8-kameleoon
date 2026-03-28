#!/usr/bin/env bash
set -euo pipefail

# This script reproduces the ERR_MODULE_NOT_FOUND error that occurs when
# deploying the Astro build output without node_modules (e.g. in Docker).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
DEPLOY_DIR="/tmp/astro-kameleoon-deploy"
PORT=4321

echo "=== Step 1: Building the project ==="
cd "$PROJECT_DIR"
pnpm build

echo ""
echo "=== Step 2: Simulating deployment (dist/ only, no node_modules) ==="
rm -rf "$DEPLOY_DIR"
mkdir -p "$DEPLOY_DIR"
cp -r dist "$DEPLOY_DIR/dist"
cp -r public "$DEPLOY_DIR/public" 2>/dev/null || true

echo ""
echo "=== Step 3: Starting server and making a request ==="
cd "$DEPLOY_DIR"

# Start server in background
HOST=0.0.0.0 PORT=$PORT node ./dist/server/entry.mjs &>/tmp/astro-kameleoon-server.log &
SERVER_PID=$!

# Wait for server to start
sleep 2

echo "Server started (PID: $SERVER_PID). Making request to http://localhost:$PORT/ ..."
echo ""

# Make a request — this triggers the lazy import of Kameleoon SDK
RESPONSE=$(curl -s http://localhost:$PORT/ 2>&1) || true

# Kill the server
kill $SERVER_PID 2>/dev/null || true
wait $SERVER_PID 2>/dev/null || true

echo "=== Server output ==="
cat /tmp/astro-kameleoon-server.log
echo ""
echo "=== Response ==="
echo "$RESPONSE"
echo ""

# Check if the error was reproduced
if grep -q "ERR_MODULE_NOT_FOUND" /tmp/astro-kameleoon-server.log || echo "$RESPONSE" | grep -q "ERR_MODULE_NOT_FOUND"; then
  echo "=== ERROR REPRODUCED ==="
  echo "The ERR_MODULE_NOT_FOUND error was successfully reproduced."
else
  echo "=== Check output above for errors ==="
fi

echo ""
echo "This happens because Vite leaves @kameleoon/nodejs-sdk as an external"
echo "import (it has an ESM exports map), but the package is not available at"
echo "runtime since node_modules is not included in the deployment."

# Cleanup
rm -rf "$DEPLOY_DIR"
rm -f /tmp/astro-kameleoon-server.log
