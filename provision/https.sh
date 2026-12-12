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

wp_cli() {
  runuser -u www-data -- env WP_CLI_CACHE_DIR=/tmp/wp-cli-cache \
    /usr/local/bin/wp --path="${WP_PATH}" "$@"
}

PHP_VER="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
CERTIFICADO="/etc/ssl/certs/wordpress.crt"
CLAVE="/etc/ssl/private/wordpress.key"

echo "[1/4] Generando certificado autofirmado con SAN para localhost..."
mkdir -p /etc/ssl/certs /etc/ssl/private
openssl req -x509 -nodes -newkey rsa:2048 -days "${SSL_DAYS}" \
  -utf8 -subj "${SSL_SUBJECT}" \
  -addext "subjectAltName=${SSL_SAN}" \
  -keyout "${CLAVE}" -out "${CERTIFICADO}"
chmod 600 "${CLAVE}"
chmod 644 "${CERTIFICADO}"

echo "[2/4] Configurando Nginx con HTTP/2, loopback 8443 y redirección 8080 -> 8443..."
cat > /etc/nginx/sites-available/wordpress <<'EOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name localhost;

    return 301 __WP_URL_HTTPS__$request_uri;
}

server {
    listen 443 ssl http2 default_server;
    listen [::]:443 ssl http2 default_server;
    listen 127.0.0.1:8443 ssl http2;

    server_name localhost;
    root __WP_PATH__;
    index index.php index.html;

    ssl_certificate __CERTIFICADO__;
    ssl_certificate_key __CLAVE__;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;

    access_log /var/log/nginx/wordpress_access.log;
    error_log /var/log/nginx/wordpress_error.log;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php__PHP_VER__-fpm.sock;
        fastcgi_param HTTPS on;
    }

    location ~ /\.ht {
        deny all;
    }

    include /etc/nginx/snippets/wordpress-*.conf;
}
EOF

sed -i -e "s|__WP_URL_HTTPS__|${WP_URL_HTTPS}|g" \
  -e "s|__WP_PATH__|${WP_PATH}|g" \
  -e "s|__CERTIFICADO__|${CERTIFICADO}|g" \
  -e "s|__CLAVE__|${CLAVE}|g" \
  -e "s|__PHP_VER__|${PHP_VER}|g" \
  /etc/nginx/sites-available/wordpress

rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
nginx -t
systemctl reload nginx

echo "[3/4] Adaptando WordPress a HTTPS sin contenido mixto..."
wp_cli option update home "${WP_URL_HTTPS}"
wp_cli option update siteurl "${WP_URL_HTTPS}"
wp_cli search-replace "${WP_URL_HTTP}" "${WP_URL_HTTPS}" --all-tables --skip-columns=guid
wp_cli config set FORCE_SSL_ADMIN true --raw
wp_cli rewrite flush --hard
chmod 640 "${WP_PATH}/wp-config.php"

echo "[4/4] HTTPS y HTTP/2 activos en ${WP_URL_HTTPS}"