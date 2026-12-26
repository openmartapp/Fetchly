#!/usr/bin/env bash
set -euo pipefail

# RapidLeech installation script for GitHub Actions Ubuntu runner
# Installs PHP, cloudflared, and RapidLeech application

echo "=== RapidLeech Installation ==="

# Configuration
PHP_VERSION="7.4"
RAPIDLEECH_DIR="${HOME}/rapidleech"
RAPIDLEECH_REPO="https://github.com/rapidleech/rapidleech.git"
RAPIDLEECH_TAG="rev_42"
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

echo "[4/6] Downloading RapidLeech (${RAPIDLEECH_TAG})..."
if [ -d "${RAPIDLEECH_DIR}" ]; then
  rm -rf "${RAPIDLEECH_DIR}"
fi
git clone --branch "${RAPIDLEECH_TAG}" --depth 1 "${RAPIDLEECH_REPO}" "${RAPIDLEECH_DIR}"

echo "[5/6] Configuring RapidLeech..."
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
sed -i "s/'disable_phpinfo' => false,/'disable_phpinfo' => true,/" "${RAPIDLEECH_DIR}/configs/config.php"
sed -i "s/'disable_debug' => false,/'disable_debug' => true,/" "${RAPIDLEECH_DIR}/configs/config.php"
sed -i "s/'bw_save' => false,/'bw_save' => true,/" "${RAPIDLEECH_DIR}/configs/config.php"

# Add $secretkey global variable (used by encrypt()/decrypt() in classes/other.php)
# Must use <?php ?> tags because config.php ends with ?> (anything after is output as HTML)
printf '<?php\n$secretkey = '\''%s'\'';\n?>\n' "${SECRET_KEY}" >> "${RAPIDLEECH_DIR}/configs/config.php"

# Set file permissions
chmod 755 "${RAPIDLEECH_DIR}"
chmod 666 "${CONFIG_DIR}/files.lst" 2>/dev/null || true
chmod 777 "${RAPIDLEECH_DIR}/files" 2>/dev/null || true
chmod 644 "${CONFIG_DIR}/config.php"

echo "[6/6] Patching RapidLeech for PHP 8.x compatibility..."
# Fix unparenthesized nested ternary operators (PHP 8.0+ fatal error) in classes/other.php sec2time()
if [ -f "${RAPIDLEECH_DIR}/classes/other.php" ]; then
  sed -i 's/\$hour = (\$hour > 1) ? \$hour \. " ".lang(129)\. " " : (\$hour == 1) ? \$hour \. " ".lang(130)\. " " : "";/\$hour = (\$hour > 1) ? \$hour . " ".lang(129)." " : ((\$hour == 1) ? \$hour . " ".lang(130)." " : "");/' "${RAPIDLEECH_DIR}/classes/other.php"
  sed -i 's/\$min = (\$min > 1) ? \$min \. " ".lang(131)\. " " : (\$min == 1) ? \$min \. " ".lang(132)\. " " : "";/\$min = (\$min > 1) ? \$min . " ".lang(131)." " : ((\$min == 1) ? \$min . " ".lang(132)." " : "");/' "${RAPIDLEECH_DIR}/classes/other.php"
  sed -i 's/\$sec = (\$sec > 1) ? \$sec \. " ".lang(133) : (\$sec == 1 || \$sec == 0) ? \$sec \. " ".lang(134) : "";/\$sec = (\$sec > 1) ? \$sec . " ".lang(133) : ((\$sec == 1 || \$sec == 0) ? \$sec . " ".lang(134) : "");/' "${RAPIDLEECH_DIR}/classes/other.php"
fi
# Guard constant redefinition in configs/setup.php (index.php defines them first)
if [ -f "${RAPIDLEECH_DIR}/configs/setup.php" ]; then
  sed -i "s/define('RAPIDLEECH', 'yes');/if (!defined('RAPIDLEECH')) { define('RAPIDLEECH', 'yes'); }/" "${RAPIDLEECH_DIR}/configs/setup.php"
  sed -i "s/define ('CONFIG_DIR', 'configs\/');/if (!defined('CONFIG_DIR')) { define('CONFIG_DIR', 'configs\/'); }/" "${RAPIDLEECH_DIR}/configs/setup.php"
fi

echo "[7/7] Verifying installation..."
php7.4 --version
cloudflared --version

echo "=== Installation complete ==="
echo "RapidLeech installed at: ${RAPIDLEECH_DIR}"
echo "Web server will bind to: ${WEB_HOST}:${WEB_PORT}"
