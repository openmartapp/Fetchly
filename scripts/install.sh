#!/usr/bin/env bash
set -euo pipefail

# RapidLeech installation script for GitHub Actions Ubuntu runner
# Installs PHP, cloudflared, and RapidLeech application

echo "=== RapidLeech Installation ==="

# Configuration
PHP_VERSION="7.4"
RAPIDLEECH_DIR="${HOME}/rapidleech"
RAPIDLEECH_REPO="https://github.com/PBhadoo/Rapidleech.git"
RAPIDLEECH_TAG="main"
WEB_HOST="127.0.0.1"
WEB_PORT="8000"

# Required environment variables
: "${CF_TUNNEL_TOKEN:?CF_TUNNEL_TOKEN secret is required}"
: "${RAPIDLEECH_URL:?RAPIDLEECH_URL secret is required}"

# Optional credentials with secure defaults
RAPIDLEECH_USERNAME="${RAPIDLEECH_USERNAME:-admin}"
RAPIDLEECH_PASSWORD="${RAPIDLEECH_PASSWORD:-changeme}"

echo "[1/6] Updating package repositories..."
sudo apt-get update -y

echo "[2/6] Installing PHP ${PHP_VERSION} and extensions..."
sudo apt-get install -y software-properties-common curl gnupg ca-certificates
# Use packages.sury.org (ondrej PPA is frozen on Ubuntu 22.04+)
curl -fsSL https://packages.sury.org/php/apt.gpg | sudo gpg --dearmor -o /usr/share/keyrings/sury-php-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/sury-php-archive-keyring.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" | sudo tee /etc/apt/sources.list.d/sury-php.list
sudo apt-get update -y
sudo apt-get install -y \
  php${PHP_VERSION} \
  php${PHP_VERSION}-cli \
  php${PHP_VERSION}-common \
  php${PHP_VERSION}-curl \
  php${PHP_VERSION}-mbstring \
  php${PHP_VERSION}-xml \
  php${PHP_VERSION}-gd \
  unzip \
  curl

echo "[3/6] Installing cloudflared..."
mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | sudo tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" | sudo tee /etc/apt/sources.list.d/cloudflared.list
sudo apt-get update -y
sudo apt-get install -y cloudflared

echo "[4/6] Installing Tailscale..."
curl -fsSL https://tailscale.com/install.sh | sh

echo "[5/6] Downloading RapidLeech (${RAPIDLEECH_TAG})..."
if [ -d "${RAPIDLEECH_DIR}" ]; then
  rm -rf "${RAPIDLEECH_DIR}"
fi
git clone --branch "${RAPIDLEECH_TAG}" --depth 1 "${RAPIDLEECH_REPO}" "${RAPIDLEECH_DIR}"

echo "[5/6] Installing yt-dlp binary..."
YTDLP_DIR="${RAPIDLEECH_DIR}/bin"
mkdir -p "${YTDLP_DIR}"
# Install yt-dlp via pip with version compatible with Python 3.10 (Ubuntu 22.04)
sudo apt-get install -y python3-pip 2>/dev/null || true
pip3 install --break-system-packages "yt-dlp<2025.01.01" 2>/dev/null || pip3 install "yt-dlp<2025.01.01" --user
YTDLP_BIN=$(pip3 show yt-dlp 2>/dev/null | grep -i location | cut -d' ' -f2)/yt_dlp/__main__.py
if [ ! -f "$YTDLP_BIN" ]; then
  YTDLP_BIN=$(which yt-dlp 2>/dev/null || echo "")
fi
if [ -z "$YTDLP_BIN" ]; then
  # Fallback: download standalone binary
  curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp -o "${YTDLP_DIR}/yt-dlp"
  chmod +x "${YTDLP_DIR}/yt-dlp"
  YTDLP_BIN="${YTDLP_DIR}/yt-dlp"
fi
echo "yt-dlp binary at: ${YTDLP_BIN}"

echo "[6/6] Configuring RapidLeech..."
CONFIG_DIR="${RAPIDLEECH_DIR}/configs"
mkdir -p "${CONFIG_DIR}"

# Generate secret key for cookie encryption
SECRET_KEY=$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 32)

# Copy default.php as config.php base (ensures all keys present), then override values
cp "${RAPIDLEECH_DIR}/configs/default.php" "${RAPIDLEECH_DIR}/configs/config.php"
# Rename $default_options to $options
sed -i "s/^\$default_options = array/\$options = array/" "${RAPIDLEECH_DIR}/configs/config.php"
# Override specific values
sed -i "s/'secretkey' => '',/'secretkey' => '${SECRET_KEY}',/" "${RAPIDLEECH_DIR}/configs/config.php"
sed -i "s/'login' => false,/'login' => true,/" "${RAPIDLEECH_DIR}/configs/config.php"
sed -i "s/'users' => array('test' => 'test'),/'users' => array('${RAPIDLEECH_USERNAME}' => '${RAPIDLEECH_PASSWORD}'),/" "${RAPIDLEECH_DIR}/configs/config.php"
sed -i "s/'bw_save' => false,/'bw_save' => true,/" "${RAPIDLEECH_DIR}/configs/config.php"
# Configure yt-dlp binary path
sed -i "s|'ytdlp_binary' => '',|'ytdlp_binary' => '${YTDLP_BIN}',|" "${RAPIDLEECH_DIR}/configs/config.php"

# Set file permissions
chmod 755 "${RAPIDLEECH_DIR}"
chmod 666 "${CONFIG_DIR}/files.lst" 2>/dev/null || true
chmod 777 "${RAPIDLEECH_DIR}/files" 2>/dev/null || true
chmod 644 "${CONFIG_DIR}/config.php"

# Save session duration info for end-user countdown timer
SESSION_DURATION_MINUTES="${SESSION_DURATION:-290}"
START_TIME=$(date +%s)
cat > "${RAPIDLEECH_DIR}/configs/session_info.json" << EOF
{
  "duration_minutes": ${SESSION_DURATION_MINUTES},
  "start_time": ${START_TIME}
}
EOF
chmod 644 "${RAPIDLEECH_DIR}/configs/session_info.json"

# Patch header.php to add session countdown timer
HEADER_FILE="${RAPIDLEECH_DIR}/templates/flavor/header.php"
if [ -f "${HEADER_FILE}" ]; then
  # Inject CSS for timer
  sed -i 's|</head>|<style>\n#session-timer {\n  position: fixed;\n  top: 8px;\n  right: 8px;\n  background: rgba(0,0,0,0.7);\n  color: #fff;\n  padding: 3px 6px;\n  border-radius: 4px;\n  font-family: monospace;\n  font-size: 12px;\n  z-index: 9999;\n  border: 1px solid #555;\n}\n#session-timer.warn { color: #ffeb3b; border-color: #ff9800; }\n#session-timer.danger { color: #ff5252; border-color: #f44336; }\n</style>\n</head>|' "${HEADER_FILE}"
  # Inject timer HTML after <main> tag
  sed -i 's|<main>|<main>\n    <div id="session-timer">⏳ Session: <span id="timer-display">--:--</span></div>|' "${HEADER_FILE}"
  # Inject JavaScript before </body> or at end of file
  cat >> "${HEADER_FILE}" << 'JSEOF'

<script type="text/javascript">
(function() {
  var timerEl = document.getElementById('session-timer');
  var displayEl = document.getElementById('timer-display');
  if (!timerEl || !displayEl) return;

  fetch('configs/session_info.json')
    .then(function(r) { return r.json(); })
    .then(function(info) {
      var durationMs = info.duration_minutes * 60 * 1000;
      var startMs = info.start_time * 1000;
      var endMs = startMs + durationMs;

      function update() {
        var now = Date.now();
        var remaining = endMs - now;
        if (remaining <= 0) {
          displayEl.textContent = '00:00';
          timerEl.className = 'danger';
          timerEl.title = 'Session đã hết hạn, sẽ reset sớm';
          return;
        }
        var totalSec = Math.floor(remaining / 1000);
        var h = Math.floor(totalSec / 3600);
        var m = Math.floor((totalSec % 3600) / 60);
        var s = totalSec % 60;
        displayEl.textContent = (h < 10 ? '0' : '') + h + ':' + (m < 10 ? '0' : '') + m + ':' + (s < 10 ? '0' : '') + s;
        if (remaining < 10 * 60 * 1000) timerEl.className = 'danger';
        else if (remaining < 30 * 60 * 1000) timerEl.className = 'warn';
      }
      update();
      setInterval(update, 1000);
    })
    .catch(function() {
      displayEl.textContent = '--:--';
    });
})();
</script>
JSEOF
fi

echo "[7/7] Verifying installation..."
php7.4 --version
cloudflared --version
python3 "${YTDLP_BIN}" --version 2>/dev/null || "${YTDLP_BIN}" --version

echo "=== Installation complete ==="
echo "RapidLeech installed at: ${RAPIDLEECH_DIR}"
echo "Web server will bind to: ${WEB_HOST}:${WEB_PORT}"
