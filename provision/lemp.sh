#!/bin/bash
set -euo pipefail

cargar_env() {
  set -a
  source <(sed 's/\r$//' "$1")
  set +a
}

if [[ -f /vagrant/.env ]]; then
  cargar_env /vagrant/.env
elif [[ -f /vagrant/.env.example ]]; then
  cargar_env /vagrant/.env.example
else
  echo "ERROR: No se encuentra .env ni .env.example en /vagrant" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

echo "[1/5] Instalando Nginx, MariaDB y PHP-FPM con extensiones para WordPress..."
apt-get update -y
apt-get install -y nginx mariadb-server php-fpm php-cli php-mysql php-curl \
  php-gd php-intl php-mbstring php-xml php-zip php-bcmath php-imagick curl unzip openssl

echo "[2/5] Configurando límites de subida (64M / 65M) y seguridad en PHP..."
PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
for sapi in fpm cli; do
  cat > "/etc/php/${PHP_VER}/${sapi}/conf.d/99-wordpress.ini" <<EOF
upload_max_filesize = ${UPLOAD_MAX_SIZE}
post_max_size = ${POST_MAX_SIZE}
memory_limit = 256M
max_execution_time = 300
cgi.fix_pathinfo = 0
EOF
done

echo "[3/5] Configurando límite de subida en Nginx..."
cat > /etc/nginx/conf.d/uploads.conf <<EOF
client_max_body_size ${POST_MAX_SIZE};
EOF

echo "[4/5] Configurando MariaDB solo en local (127.0.0.1) y creando BD wordpress..."
sed -i 's/^#\?bind-address.*/bind-address = 127.0.0.1/' /etc/mysql/mariadb.conf.d/50-server.cnf
systemctl restart mariadb

mariadb -e "CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
mariadb -e "DROP USER IF EXISTS '${DB_USER}'@'localhost';"
mariadb -e "CREATE USER '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';"
mariadb -e "GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';"
mariadb -e "FLUSH PRIVILEGES;"

echo "[5/5] Habilitando y reiniciando servicios LEMP..."
systemctl enable --now mariadb "php${PHP_VER}-fpm" nginx
systemctl restart "php${PHP_VER}-fpm" nginx