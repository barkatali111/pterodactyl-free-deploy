#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$(dirname "$SCRIPT_DIR")/configs"

PANEL_DOMAIN="${PANEL_DOMAIN:-panel.$(curl -s ifconfig.me).nip.io}"
PANEL_EMAIL="${PANEL_EMAIL:-admin@example.com}"
TIMEZONE="${TIMEZONE:-UTC}"
DB_PASSWORD="${DB_PASSWORD:-$(openssl rand -hex 16)}"
DB_ROOT_PASSWORD="${DB_ROOT_PASSWORD:-$(openssl rand -hex 16)}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-$(openssl rand -hex 12)}"

[ "$(id -u)" -eq 0 ] || { echo "Run as root"; exit 1; }

export DEBIAN_FRONTEND=noninteractive
export TZ="$TIMEZONE"

apt update && apt upgrade -y
apt install -y curl ca-certificates gnupg lsb-release tar unzip git \
  software-properties-common ufw fail2ban jq openssl

add-apt-repository -y ppa:ondrej/php
apt update
apt install -y php8.2 php8.2-{cli,common,gd,mysql,mbstring,bcmath,xml,fpm,curl,zip,redis} \
  mariadb-server redis-server nginx

systemctl enable --now mariadb redis-server nginx

mysql -u root <<MYSQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${DB_ROOT_PASSWORD}';
DELETE FROM mysql.user WHERE User='';
DROP DATABASE IF EXISTS test;
FLUSH PRIVILEGES;
MYSQL

mysql -u root -p"${DB_ROOT_PASSWORD}" <<MYSQL
CREATE DATABASE IF NOT EXISTS panel;
CREATE USER IF NOT EXISTS 'pterodactyl'@'127.0.0.1' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON panel.* TO 'pterodactyl'@'127.0.0.1' WITH GRANT OPTION;
FLUSH PRIVILEGES;
MYSQL

curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer

mkdir -p /var/www/pterodactyl
cd /var/www/pterodactyl
curl -Lo panel.tar.gz https://github.com/pterodactyl/panel/releases/latest/download/panel.tar.gz
tar -xzvf panel.tar.gz
chmod -R 755 storage/* bootstrap/cache/

cp .env.example .env
sed -i "s|^APP_URL=.*|APP_URL=https://${PANEL_DOMAIN}|" .env
sed -i "s|^APP_TIMEZONE=.*|APP_TIMEZONE=${TIMEZONE}|" .env
sed -i "s|^DB_HOST=.*|DB_HOST=127.0.0.1|" .env
sed -i "s|^DB_PORT=.*|DB_PORT=3306|" .env
sed -i "s|^DB_DATABASE=.*|DB_DATABASE=panel|" .env
sed -i "s|^DB_USERNAME=.*|DB_USERNAME=pterodactyl|" .env
sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=${DB_PASSWORD}|" .env
sed -i "s|^REDIS_HOST=.*|REDIS_HOST=127.0.0.1|" .env
sed -i "s|^CACHE_DRIVER=.*|CACHE_DRIVER=redis|" .env
sed -i "s|^SESSION_DRIVER=.*|SESSION_DRIVER=redis|" .env
sed -i "s|^QUEUE_DRIVER=.*|QUEUE_DRIVER=redis|" .env

composer install --no-dev --optimize-autoloader
php artisan key:generate --force
php artisan p:environment:setup --author="${PANEL_EMAIL}" --url="https://${PANEL_DOMAIN}" --timezone="${TIMEZONE}" --cache=redis --session=redis --queue=redis --redis-host=127.0.0.1 --redis-pass="" --redis-port=6379 --telemetry=false
php artisan p:environment:database --host=127.0.0.1 --port=3306 --database=panel --username=pterodactyl --password="${DB_PASSWORD}"
php artisan migrate --seed --force
php artisan p:user:make --email="${PANEL_EMAIL}" --username=admin --name-first=Admin --name-last=User --password="${ADMIN_PASSWORD}" --admin=1

chown -R www-data:www-data /var/www/pterodactyl/*

cp "${CONFIG_DIR}/nginx-pterodactyl.conf" /etc/nginx/sites-available/pterodactyl.conf
sed -i "s|PANEL_DOMAIN_PLACEHOLDER|${PANEL_DOMAIN}|g" /etc/nginx/sites-available/pterodactyl.conf
ln -sf /etc/nginx/sites-available/pterodactyl.conf /etc/nginx/sites-enabled/pterodactyl.conf
rm -f /etc/nginx/sites-enabled/default
nginx -t

apt install -y certbot python3-certbot-nginx
certbot --nginx -d "${PANEL_DOMAIN}" --non-interactive --agree-tos -m "${PANEL_EMAIL}" --redirect

curl -fsSL https://get.docker.com | sh
systemctl enable --now docker

mkdir -p /etc/pterodactyl
ARCH="$(uname -m)"
if [ "$ARCH" = "aarch64" ]; then WA=arm64; else WA=amd64; fi
curl -L -o /usr/local/bin/wings "https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_${WA}"
chmod u+x /usr/local/bin/wings

cp "${CONFIG_DIR}/wings.service" /etc/systemd/system/wings.service
cp "${CONFIG_DIR}/pteroq.service" /etc/systemd/system/pteroq.service
systemctl daemon-reload
systemctl enable --now pteroq

(crontab -l 2>/dev/null; echo "* * * * * php /var/www/pterodactyl/artisan schedule:run >> /dev/null 2>&1") | crontab -

ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow 8080/tcp
ufw allow 2022/tcp
ufw --force enable

cat > /root/pterodactyl-credentials.txt <<CREDS
PANEL_URL=https://${PANEL_DOMAIN}
ADMIN_USER=admin
ADMIN_PASSWORD=${ADMIN_PASSWORD}
DB_PASSWORD=${DB_PASSWORD}
DB_ROOT_PASSWORD=${DB_ROOT_PASSWORD}
CREDS
chmod 600 /root/pterodactyl-credentials.txt

echo "================================================="
echo "PANEL: https://${PANEL_DOMAIN}"
echo "CREDS: /root/pterodactyl-credentials.txt"
echo "NEXT: login, create Node, run 'wings configure', start wings"
echo "================================================="
