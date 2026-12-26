#!/usr/bin/env bash
set -euo pipefail

# RapidLeech start script for GitHub Actions Ubuntu runner
# Starts PHP web server and Cloudflare Tunnel

echo "=== Starting RapidLeech Server ==="

# Configuration
RAPIDLEECH_DIR="${HOME}/rapidleech"
WEB_HOST="127.0.0.1"
WEB_PORT="8000"
PID_DIR="${HOME}/.rapidleech-pids"
PHP_PID_FILE="${PID_DIR}/php.pid"
TUNNEL_PID_FILE="${PID_DIR}/tunnel.pid"
LOG_DIR="${HOME}/.rapidleech-logs"
PHP_LOG="${LOG_DIR}/php.log"
TUNNEL_LOG="${LOG_DIR}/tunnel.log"

# Required environment variables
: "${CF_TUNNEL_TOKEN:?CF_TUNNEL_TOKEN secret is required}"

# Create directories
mkdir -p "${PID_DIR}" "${LOG_DIR}" "${RAPIDLEECH_DIR}/files"

# Function to check if a process is running
is_running() {
  local pid_file="$1"
  if [ -f "${pid_file}" ]; then
    local pid
    pid=$(cat "${pid_file}")
    if kill -0 "${pid}" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

# Stop any existing processes
if is_running "${PHP_PID_FILE}"; then
  echo "Stopping existing PHP server (PID $(cat ${PHP_PID_FILE}))..."
  kill "$(cat ${PHP_PID_FILE})" 2>/dev/null || true
  sleep 1
fi

if is_running "${TUNNEL_PID_FILE}"; then
  echo "Stopping existing tunnel (PID $(cat ${TUNNEL_PID_FILE}))..."
  kill "$(cat ${TUNNEL_PID_FILE})" 2>/dev/null || true
  sleep 1
fi

echo "[1/3] Starting PHP web server on ${WEB_HOST}:${WEB_PORT}..."
cd "${RAPIDLEECH_DIR}"
nohup php -S "${WEB_HOST}:${WEB_PORT}" -t "${RAPIDLEECH_DIR}" > "${PHP_LOG}" 2>&1 &
echo $! > "${PHP_PID_FILE}"

# Wait for PHP server to start
echo "Waiting for PHP server to be ready..."
for i in $(seq 1 30); do
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://${WEB_HOST}:${WEB_PORT}/" 2>/dev/null || echo "000")
  if [ "${HTTP_CODE}" != "000" ]; then
    echo "PHP server is ready (HTTP ${HTTP_CODE})."
    break
  fi
  if ! kill -0 "$(cat ${PHP_PID_FILE})" 2>/dev/null; then
    echo "ERROR: PHP server failed to start. Logs:"
    cat "${PHP_LOG}"
    exit 1
  fi
  sleep 1
done

HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://${WEB_HOST}:${WEB_PORT}/" 2>/dev/null || echo "000")
if [ "${HTTP_CODE}" = "000" ]; then
  echo "ERROR: PHP server health check failed. Logs:"
  cat "${PHP_LOG}"
  exit 1
fi

if [ "${HTTP_CODE}" != "200" ] && [ "${HTTP_CODE}" != "302" ]; then
  echo "ERROR: PHP server returned HTTP ${HTTP_CODE}. PHP error log:"
  cat "${PHP_LOG}" 2>/dev/null || true
  exit 1
fi

echo "[2/3] Starting Cloudflare Tunnel..."
export CF_TUNNEL_TOKEN
nohup cloudflared tunnel run --token "${CF_TUNNEL_TOKEN}" > "${TUNNEL_LOG}" 2>&1 &
echo $! > "${TUNNEL_PID_FILE}"

# Wait for tunnel to start
echo "Waiting for Cloudflare Tunnel to be ready..."
for i in $(seq 1 30); do
  if kill -0 "$(cat ${TUNNEL_PID_FILE})" 2>/dev/null; then
    if grep -q "Connection established\|Connected\|tunnel run\|success" "${TUNNEL_LOG}" 2>/dev/null; then
      echo "Cloudflare Tunnel is ready."
      break
    fi
  else
    echo "ERROR: Cloudflare Tunnel process exited. Logs:"
    cat "${TUNNEL_LOG}"
    exit 1
  fi
  sleep 1
done

echo "[3/3] Verifying server availability..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://${WEB_HOST}:${WEB_PORT}/" 2>/dev/null || echo "000")
if [ "${HTTP_CODE}" != "000" ]; then
  echo "RapidLeech is available at http://${WEB_HOST}:${WEB_PORT}/ (HTTP ${HTTP_CODE})"
else
  echo "WARNING: Local health check returned no response, but tunnel may still be starting."
fi

echo "=== RapidLeech Server Started ==="
echo "PHP PID: $(cat ${PHP_PID_FILE})"
echo "Tunnel PID: $(cat ${TUNNEL_PID_FILE})"
echo "Public URL: ${RAPIDLEECH_URL:-not configured}"
