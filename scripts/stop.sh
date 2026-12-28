#!/usr/bin/env bash
set -euo pipefail

# RapidLeech stop script for GitHub Actions Ubuntu runner
# Stops PHP web server and Cloudflare Tunnel gracefully

echo "=== Stopping RapidLeech Server ==="

# Configuration
PID_DIR="${HOME}/.rapidleech-pids"
PHP_PID_FILE="${PID_DIR}/php.pid"
TUNNEL_PID_FILE="${PID_DIR}/tunnel.pid"
TAILSCALE_PID_FILE="${PID_DIR}/tailscaled.pid"

# Stop Cloudflare Tunnel
if [ -f "${TUNNEL_PID_FILE}" ]; then
  TUNNEL_PID=$(cat "${TUNNEL_PID_FILE}")
  if kill -0 "${TUNNEL_PID}" 2>/dev/null; then
    echo "Stopping Cloudflare Tunnel (PID ${TUNNEL_PID})..."
    kill "${TUNNEL_PID}" 2>/dev/null || true
    sleep 2
    kill -9 "${TUNNEL_PID}" 2>/dev/null || true
  fi
  rm -f "${TUNNEL_PID_FILE}"
fi

# Stop Tailscale
if [ -f "${TAILSCALE_PID_FILE}" ]; then
  TAILSCALE_PID=$(cat "${TAILSCALE_PID_FILE}")
  if kill -0 "${TAILSCALE_PID}" 2>/dev/null; then
    echo "Stopping Tailscale daemon (PID ${TAILSCALE_PID})..."
    tailscale down 2>/dev/null || true
    kill "${TAILSCALE_PID}" 2>/dev/null || true
    sleep 2
    kill -9 "${TAILSCALE_PID}" 2>/dev/null || true
  fi
  rm -f "${TAILSCALE_PID_FILE}"
fi

# Stop PHP web server
if [ -f "${PHP_PID_FILE}" ]; then
  PHP_PID=$(cat "${PHP_PID_FILE}")
  if kill -0 "${PHP_PID}" 2>/dev/null; then
    echo "Stopping PHP web server (PID ${PHP_PID})..."
    kill "${PHP_PID}" 2>/dev/null || true
    sleep 2
    kill -9 "${PHP_PID}" 2>/dev/null || true
  fi
  rm -f "${PHP_PID_FILE}"
fi

# Clean up any remaining processes
pkill -f "cloudflared tunnel" 2>/dev/null || true
pkill -f "php -S" 2>/dev/null || true
pkill -f "tailscaled" 2>/dev/null || true

# Clean up temporary PID files
rm -f "${PHP_PID_FILE}" "${TUNNEL_PID_FILE}"

# Free up disk space: clean apt cache, pip cache, and RapidLeech downloaded files
echo "Cleaning up disk space..."
apt-get clean 2>/dev/null || true
rm -rf /var/cache/apt/archives/* 2>/dev/null || true
pip cache purge 2>/dev/null || true
RAPIDLEECH_DIR="${HOME}/rapidleech"
if [ -d "${RAPIDLEECH_DIR}/files" ]; then
  rm -rf "${RAPIDLEECH_DIR}/files"/* 2>/dev/null || true
fi

echo "=== RapidLeech Server Stopped ==="
