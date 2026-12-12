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

if [[ "${WP_ADMIN_USER,,}" == "admin" ]]; then
  echo "ERROR: El usuario administrador no puede llamarse 'admin'." >&2
  exit 1
fi

wp_cli() {
  runuser -u www-data -- env WP_CLI_CACHE_DIR=/tmp/wp-cli-cache \
    /usr/local/bin/wp --path="${WP_PATH}" "$@"
}

echo "[1/8] Instalando WP-CLI..."
if [[ ! -x /usr/local/bin/wp ]]; then
  curl -fsSL -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod 755 /usr/local/bin/wp
fi

echo "[2/8] Descargando e instalando WordPress en español..."
rm -rf "${WP_PATH}"
mkdir -p "${WP_PATH}"
chown -R www-data:www-data "${WP_PATH}"

if ! wp_cli core download --locale="${WP_LOCALE}"; then
  wp_cli core download
fi

wp_cli config create \
  --dbname="${DB_NAME}" \
  --dbuser="${DB_USER}" \
  --dbpass="${DB_PASS}" \
  --dbhost="127.0.0.1" \
  --locale="${WP_LOCALE}"

wp_cli core install \
  --url="${WP_URL_HTTP}" \
  --title="${WP_TITLE}" \
  --admin_user="${WP_ADMIN_USER}" \
  --admin_password="${WP_ADMIN_PASS}" \
  --admin_email="${WP_ADMIN_EMAIL}" \
  --locale="${WP_LOCALE}" \
  --skip-email

echo "[3/8] Configurando idioma, zona horaria y enlaces permanentes..."
wp_cli language core install "${WP_LOCALE}" --activate
wp_cli option update blogname "${WP_TITLE}"
wp_cli option update timezone_string "${WP_TIMEZONE}"
wp_cli rewrite structure '/%postname%/' --hard

echo "[4/8] Instalando tema, plugins y limpiando componentes inactivos..."
wp_cli theme install "${WP_THEME}" --activate
for plugin in ${WP_PLUGINS}; do
  wp_cli plugin install "${plugin}" --activate
done

for tema in $(wp_cli theme list --status=inactive --field=name); do
  wp_cli theme delete "${tema}"
done
for plugin in $(wp_cli plugin list --status=inactive --field=name); do
  wp_cli plugin delete "${plugin}"
done

wp_cli language theme install --all "${WP_LOCALE}"
wp_cli language plugin install --all "${WP_LOCALE}"

echo "[5/8] Creando usuarios con roles editor, autor y colaborador..."
wp_cli user create "${WP_EDITOR_USER}" "${WP_EDITOR_EMAIL}" --role=editor --user_pass="${WP_EDITOR_PASS}"
wp_cli user create "${WP_AUTHOR_USER}" "${WP_AUTHOR_EMAIL}" --role=author --user_pass="${WP_AUTHOR_PASS}"
wp_cli user create "${WP_CONTRIBUTOR_USER}" "${WP_CONTRIBUTOR_EMAIL}" --role=contributor --user_pass="${WP_CONTRIBUTOR_PASS}"

echo "[6/8] Limpiando ejemplos por defecto en inglés (si existen)..."
for slug in hello-world sample-page privacy-policy; do
  ID_POST="$(wp_cli post list --post_type=post,page --post_status=any --name="${slug}" --format=ids)"
  [[ -n "${ID_POST}" ]] && wp_cli post delete "${ID_POST}" --force
done
if wp_cli term get category uncategorized --by=slug >/dev/null 2>&1; then
  wp_cli term update category uncategorized --by=slug --name="General" --slug="general"
fi

echo "[7/8] Creando una página y dos entradas iniciales..."
wp_cli post create --user="${WP_ADMIN_USER}" --post_type=page --post_status=publish \
  --post_name="sobre-este-proyecto" --post_title="Sobre este proyecto" \
  --post_content="<!-- wp:paragraph --><p>Portal desplegado automáticamente mediante Vagrant, Nginx, PHP-FPM, MariaDB y WP-CLI.</p><!-- /wp:paragraph -->"

wp_cli post create --user="${WP_ADMIN_USER}" --post_type=post --post_status=publish \
  --post_name="arquitectura-lemp-automatizada" --post_title="Arquitectura LEMP automatizada" \
  --post_content="<!-- wp:paragraph --><p>Primera entrada publicada automáticamente desde Bash con WP-CLI sobre Debian 12.</p><!-- /wp:paragraph -->"

wp_cli post create --user="${WP_ADMIN_USER}" --post_type=post --post_status=publish \
  --post_name="seguridad-https-y-auditoria" --post_title="Seguridad HTTPS y auditoría WPScan" \
  --post_content="<!-- wp:paragraph --><p>Segunda entrada verificando enlaces permanentes amigables, certificado TLS y refuerzo del servidor.</p><!-- /wp:paragraph -->"

echo "[8/8] Aplicando propietario www-data y permisos (755 / 644 / 640)..."
chown -R www-data:www-data "${WP_PATH}"
find "${WP_PATH}" -type d -exec chmod 755 {} +
find "${WP_PATH}" -type f -exec chmod 644 {} +
chmod 640 "${WP_PATH}/wp-config.php"