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
nohup php7.4 -S "${WEB_HOST}:${WEB_PORT}" -t "${RAPIDLEECH_DIR}" > "${PHP_LOG}" 2>&1 &
echo $! > "${PHP_PID_FILE}"

# Wait for PHP server to start
echo "Waiting for PHP server to be ready..."
PHP_READY=false
for i in $(seq 1 30); do
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://${WEB_HOST}:${WEB_PORT}/" 2>/dev/null || echo "000")
  if [ "${HTTP_CODE}" != "000" ] && [ "${HTTP_CODE}" != "000000" ]; then
    echo "PHP server is ready (HTTP ${HTTP_CODE})."
    PHP_READY=true
    break
  fi
  if ! kill -0 "$(cat ${PHP_PID_FILE})" 2>/dev/null; then
    echo "ERROR: PHP server process exited. Logs:"
    cat "${PHP_LOG}" 2>/dev/null || true
    exit 1
  fi
  sleep 1
done

if [ "${PHP_READY}" = "false" ]; then
  echo "ERROR: PHP server did not become ready. Logs:"
  cat "${PHP_LOG}" 2>/dev/null || true
  exit 1
fi

if [ "${HTTP_CODE}" != "200" ] && [ "${HTTP_CODE}" != "302" ] && [ "${HTTP_CODE}" != "401" ]; then
  echo "ERROR: PHP server returned HTTP ${HTTP_CODE}. PHP error log:"
  cat "${PHP_LOG}" 2>/dev/null || true
  exit 1
fi

echo "[2/3] Starting Cloudflare Tunnel..."
if [ -n "${CF_TUNNEL_TOKEN:-}" ]; then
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
else
  echo "Skipping Cloudflare Tunnel (CF_TUNNEL_TOKEN not set)."
fi

echo "[3/4] Starting Tailscale..."
if [ -n "${TAILSCALE_AUTH_KEY:-}" ]; then
  TAILSCALE_PID_FILE="${PID_DIR}/tailscaled.pid"
  TAILSCALE_LOG="${LOG_DIR}/tailscale.log"

  # Start tailscaled daemon
  nohup tailscaled > "${TAILSCALE_LOG}" 2>&1 &
  echo $! > "${TAILSCALE_PID_FILE}"

  # Wait for tailscaled to be ready
  echo "Waiting for Tailscale daemon to be ready..."
  TAILSCALE_READY=false
  for i in $(seq 1 30); do
    if tailscale status >/dev/null 2>&1; then
      echo "Tailscale daemon is ready."
      TAILSCALE_READY=true
      break
    fi
    if ! kill -0 "$(cat ${TAILSCALE_PID_FILE})" 2>/dev/null; then
      echo "ERROR: Tailscale daemon process exited. Logs:"
      cat "${TAILSCALE_LOG}" 2>/dev/null || true
      exit 1
    fi
    sleep 1
  done

  if [ "${TAILSCALE_READY}" = "false" ]; then
    echo "ERROR: Tailscale daemon did not become ready. Logs:"
    cat "${TAILSCALE_LOG}" 2>/dev/null || true
    exit 1
  fi

  # Authenticate and bring Tailscale up
  echo "Bringing Tailscale up..."
  export TAILSCALE_AUTH_KEY
  tailscale up --authkey="${TAILSCALE_AUTH_KEY}" --accept-routes --accept-dns=false
else
  echo "Skipping Tailscale (TAILSCALE_AUTH_KEY not set)."
fi

echo "[4/4] Verifying server availability..."
echo "RapidLeech is available at http://${WEB_HOST}:${WEB_PORT}/ (last checked: HTTP ${HTTP_CODE})"

echo "=== RapidLeech Server Started ==="
echo "PHP PID: $(cat ${PHP_PID_FILE})"
echo "Tunnel PID: $(cat ${TUNNEL_PID_FILE})"
echo "Public URL: ${RAPIDLEECH_URL:-not configured}"
