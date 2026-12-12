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

export DEBIAN_FRONTEND=noninteractive

echo "[1/6] Deshabilitando el editor de temas y plugins desde el panel..."
wp_cli config set DISALLOW_FILE_EDIT true --raw

echo "[2/6] Ocultando versión de Nginx y añadiendo reglas de bloqueo..."
cat > /etc/nginx/conf.d/security.conf <<'EOF'
server_tokens off;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
EOF

cat > /etc/nginx/snippets/wordpress-seguridad.conf <<'EOF'
location ~* /(readme|license|licencia|changelog)\.(html|txt|md)$ {
    return 404;
}
location = /xmlrpc.php {
    deny all;
    access_log off;
    log_not_found off;
}
location ~* /uploads/.*\.php$ {
    deny all;
}
EOF

nginx -t
systemctl reload nginx

echo "[3/6] Ocultando versión de WordPress, XML-RPC y enumeración de usuarios..."
mkdir -p "${WP_PATH}/wp-content/mu-plugins"
cat > "${WP_PATH}/wp-content/mu-plugins/security-hardening.php" <<'EOF'
<?php
// Ocultar versión de WordPress en cabecera HTML, RSS y parámetros ?ver=
remove_action('wp_head', 'wp_generator');
add_filter('the_generator', '__return_empty_string');
add_filter('get_bloginfo_rss', function ($valor, $dato) {
    return 'version' === $dato ? '' : $valor;
}, 10, 2);

function ocultar_version_assets($src) {
    $version = get_bloginfo('version');
    if (is_string($src) && strpos($src, 'ver=' . $version) !== false) {
        $src = add_query_arg('ver', substr(wp_hash($version), 0, 8), $src);
    }
    return $src;
}
add_filter('style_loader_src', 'ocultar_version_assets', 9999);
add_filter('script_loader_src', 'ocultar_version_assets', 9999);
add_filter('script_module_loader_src', 'ocultar_version_assets', 9999);

// Deshabilitar XML-RPC y enumeración de usuarios en la REST API
add_filter('xmlrpc_enabled', '__return_false');
add_filter('rest_endpoints', function ($endpoints) {
    if (!is_user_logged_in()) {
        unset($endpoints['/wp/v2/users']);
        unset($endpoints['/wp/v2/users/(?P<id>[\d]+)']);
    }
    return $endpoints;
});
EOF

echo "[4/6] Eliminando ficheros informativos de WordPress, temas y plugins..."
rm -f "${WP_PATH}/readme.html" "${WP_PATH}/license.txt" "${WP_PATH}/licencia.txt" "${WP_PATH}/wp-config-sample.php"
find "${WP_PATH}/wp-content/themes" "${WP_PATH}/wp-content/plugins" -type f \
  \( -iname 'readme.txt' -o -iname 'readme.md' -o -iname 'license.txt' \
  -o -iname 'changelog.txt' -o -iname 'changelog.md' \) -delete

echo "[5/6] Configurando límite de intentos de inicio de sesión (Plugin + Fail2Ban)..."
wp_cli option update limit_login_allowed_retries "${LOGIN_MAX_INTENTOS}"
wp_cli option update limit_login_lockout_duration "${LOGIN_SEGUNDOS_BLOQUEO}"

apt-get update -y
apt-get install -y fail2ban nftables

cat > /etc/fail2ban/jail.local <<'EOF'
[DEFAULT]
backend = systemd
banaction = nftables-multiport
EOF

cat > /etc/fail2ban/filter.d/wordpress-login.conf <<'EOF'
[Definition]
failregex = ^<HOST> .* "POST /wp-login\.php HTTP/.*" 200
ignoreregex =
EOF

cat > /etc/fail2ban/jail.d/wordpress.conf <<'EOF'
[wordpress-login]
enabled = true
backend = auto
port = http,https
filter = wordpress-login
logpath = /var/log/nginx/wordpress_access.log
maxretry = 5
findtime = 300
bantime = 600
EOF

systemctl enable --now fail2ban
systemctl restart fail2ban

echo "[6/6] Reaplicando propietario y permisos (755 / 644 / 640)..."
chown -R www-data:www-data "${WP_PATH}"
find "${WP_PATH}" -type d -exec chmod 755 {} +
find "${WP_PATH}" -type f -exec chmod 644 {} +
chmod 640 "${WP_PATH}/wp-config.php"