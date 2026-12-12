# Despliegue automatizado de WordPress sobre pila LEMP con Vagrant

![Debian 12](https://img.shields.io/badge/Debian_12-A81D33?style=for-the-badge&logo=debian&logoColor=white)
![Vagrant](https://img.shields.io/badge/Vagrant-1868F2?style=for-the-badge&logo=vagrant&logoColor=white)
![VMware](https://img.shields.io/badge/VMware_Workstation-607078?style=for-the-badge&logo=vmware&logoColor=white)
![Nginx](https://img.shields.io/badge/Nginx-HTTP%2F2_%2B_TLS-009639?style=for-the-badge&logo=nginx&logoColor=white)
![MariaDB](https://img.shields.io/badge/MariaDB-127.0.0.1-003545?style=for-the-badge&logo=mariadb&logoColor=white)
![PHP 8.2](https://img.shields.io/badge/PHP_8.2-FPM-777BB4?style=for-the-badge&logo=php&logoColor=white)
![WordPress](https://img.shields.io/badge/WordPress-WP--CLI-21759B?style=for-the-badge&logo=wordpress&logoColor=white)
![Fail2Ban](https://img.shields.io/badge/Fail2Ban-nftables-8B0000?style=for-the-badge&logo=linux&logoColor=white)

**Autor:** Alejandro Duque  
**Módulo:** Implantación de Aplicaciones Web (IAW) — 2º ASIR  
**Curso:** 2026/2027  
**Entorno de despliegue:** Vagrant + VMware Workstation (`vmware_desktop`) sobre CachyOS Linux  

Práctica de **Implantación de Aplicaciones Web (IAW)** el aprovisionamiento automatizado mediante **Vagrant** y **VMware Workstation** de una máquina virtual **Debian 12 (`bookworm`)** con pila **LEMP** (**Linux, Nginx, MariaDB y PHP 8.2-FPM**), despliegue desatendido de **WordPress** en español mediante **WP-CLI**, cifrado **HTTPS con HTTP/2**, auditoría de seguridad comparativa con **WPScan** y aplicación de medidas de bastionado (*hardening*).

---

## Índice de contenidos

1. [Introducción teórica y pila LEMP](#1-introducción-teórica-y-pila-lemp)
2. [Arquitectura e infraestructura](#2-arquitectura-e-infraestructura)
3. [Requisitos previos y estructura del repositorio](#3-requisitos-previos-y-estructura-del-repositorio)
4. [Diseño de la infraestructura (`Vagrantfile` y `.env.example`)](#4-diseño-de-la-infraestructura-vagrantfile-y-envexample)
5. [Aprovisionamiento de la pila LEMP (`provision/lemp.sh`)](#5-aprovisionamiento-de-la-pila-lemp-provisionlempsh)
6. [Despliegue automatizado de WordPress con WP-CLI (`provision/wordpress.sh`)](#6-despliegue-automatizado-de-wordpress-con-wp-cli-provisionwordpresssh)
7. [Configuración HTTPS, certificado SAN y HTTP/2 (`provision/https.sh`)](#7-configuración-https-certificado-san-y-http2-provisionhttpssh)
8. [Bastionado del servidor y defensa activa (`provision/hardening.sh`)](#8-bastionado-del-servidor-y-defensa-activa-provisionhardeningsh)
9. [Ejecución paso a paso, auditoría WPScan y validación](#9-ejecución-paso-a-paso-auditoría-wpscan-y-validación)
10. [Screencast demostrativo](#10-screencast-demostrativo)
11. [Incidencias encontradas y soluciones aplicadas](#11-incidencias-encontradas-y-soluciones-aplicadas)
12. [Decisiones técnicas y conclusiones](#12-decisiones-técnicas-y-conclusiones)
13. [Bibliografía y uso de Inteligencia Artificial](#13-bibliografía-y-uso-de-inteligencia-artificial)

---

## 1. Introducción teórica y pila LEMP

La **pila LEMP** es un conjunto de tecnologías de código abierto diseñadas para alojar y servir aplicaciones web dinámicas con alto rendimiento y bajo consumo de recursos:

* **`L`inux (Debian 12 Bookworm):** Sistema operativo base encargado de la gestión de procesos, red, permisos de sistema de archivos y servicios de sistema mediante `systemd`.
* **`E`ngine-X (Nginx):** Servidor web y proxy inverso basado en una arquitectura asíncrona dirigida por eventos. Gestiona las conexiones HTTP/HTTPS entrantes, aplica el cifrado **TLS 1.2/1.3** con soporte **HTTP/2**, sirve directamente los recursos estáticos y delega las peticiones `.php` al gestor de procesos FastCGI.
* **`M`ariaDB (`10.11`):** Sistema gestor de bases de datos relacionales encargado de almacenar de forma persistente entradas, páginas, usuarios, opciones y metadatos de WordPress. En despliegues mono-máquina se vincula exclusivamente a `127.0.0.1:3306` para impedir conexiones externas.
* **`P`HP 8.2 (`PHP-FPM`):** Intérprete del lado del servidor que ejecuta el núcleo, temas y plugins de WordPress a través de un *pool* independiente (`php8.2-fpm.sock`), permitiendo ajustar de forma aislada los límites de subida, memoria y directivas de seguridad.

Sobre esta base se despliega **WordPress** de manera completamente automatizada mediante **WP-CLI** (la interfaz oficial de línea de comandos de WordPress) y se refuerza posteriormente el conjunto con **Fail2Ban** sobre `nftables`, cabeceras de seguridad HTTP, *mu-plugin* de ocultación de huella y auditoría mediante **WPScan**.

---

## 2. Arquitectura e infraestructura

El despliegue se ejecuta en una única máquina virtual **`lempAlejandro`** sobre **VMware Workstation (`vmware_desktop`)** en un anfitrión **CachyOS Linux**. El acceso desde el equipo anfitrión se realiza mediante reenvío de puertos (`forwarded_port`) hacia `localhost`, manteniendo los servicios internos encapsulados dentro de la VM:

```text
+-----------------------------------------------------------------------------------+
|                        EQUIPO ANFITRIÓN (CachyOS Linux)                           |
|          HTTP: http://localhost:8080  --->  HTTPS: https://localhost:8443         |
+-----------------------------------------+-----------------------------------------+
                                          | Port Forwarding (8080->80, 8443->443)
                                          v
+-----------------------------------------------------------------------------------+
|               VM: lempAlejandro (Debian 12 Bookworm - generic/debian12)           |
|               2 vCPU  |  2048 MB RAM  |  Carpeta /vagrant vía rsync               |
|                                                                                   |
|   +---------------------------------------------------------------------------+   |
|   | Nginx (HTTP/2 + TLS 1.2/1.3 + Cabeceras seguridad + server_tokens off)    |   |
|   |   - Puerto 80  -> Redirección 301 permanente hacia https://localhost:8443 |   |
|   |   - Puerto 443 y 127.0.0.1:8443 -> VirtualHost HTTPS (/var/www/wordpress) |   |
|   +-------------------------------------+-------------------------------------+   |
|                                         | FastCGI (/run/php/php8.2-fpm.sock)      |
|                                         v                                         |
|   +---------------------------------------------------------------------------+   |
|   | PHP 8.2-FPM (upload_max_filesize=64M, post_max_size=65M, fix_pathinfo=0)  |   |
|   |   - WordPress 7.2 (es_ES) + Astra + Classic Editor + Limit Login Attempts |   |
|   |   - mu-plugin: wp-content/mu-plugins/security-hardening.php               |   |
|   +-------------------------------------+-------------------------------------+   |
|                                         | TCP 127.0.0.1:3306                      |
|                                         v                                         |
|   +---------------------------------------------------------------------------+   |
|   | MariaDB Server (bind-address = 127.0.0.1)                                 |   |
|   |   - BD: wordpress (utf8mb4_unicode_ci) | Usuario: wp_usuario@localhost    |   |
|   +---------------------------------------------------------------------------+   |
|                                                                                   |
|   +---------------------------------------------------------------------------+   |
|   | Defensa activa: Fail2Ban (backend = systemd, banaction = nftables)        |   |
|   |   - Jaula wordpress-login sobre /var/log/nginx/wordpress_access.log       |   |
|   +---------------------------------------------------------------------------+   |
+-----------------------------------------------------------------------------------+
```

### Especificaciones técnicas del entorno

| Parámetro | Valor configurado |
| :--- | :--- |
| **Nombre de la máquina virtual** | `lempAlejandro` |
| **Sistema operativo invitado** | Debian GNU/Linux 12 (*Bookworm* — caja `generic/debian12`) |
| **Proveedor de virtualización** | VMware Workstation (`vmware_desktop`) |
| **Recursos asignados** | `2 vCPU` y `2048 MB` de RAM |
| **Sincronización de carpetas** | `rsync` desde `.` hacia `/vagrant` |
| **Acceso HTTP (Redirección `301`)** | `http://localhost:8080` (`guest: 80 -> host: 8080`) |
| **Acceso HTTPS (`HTTP/2` activo)** | `https://localhost:8443` (`guest: 443 -> host: 8443`, loopback `127.0.0.1:8443`) |
| **Panel de administración** | `https://localhost:8443/wp-admin/` |
| **Raíz web de WordPress** | `/var/www/wordpress` (propietario `www-data:www-data`) |
| **Base de datos y usuario SQL** | Base `wordpress` (`utf8mb4_unicode_ci`), usuario `'wp_usuario'@'localhost'` |
| **Certificado TLS** | X.509 autofirmado RSA 2048 bits (365 días, SAN `DNS:localhost,IP:127.0.0.1`) |

---

## 3. Requisitos previos y estructura del repositorio

### Requisitos en el sistema anfitrión

Para reproducir este despliegue en **CachyOS Linux** (o cualquier distribución Linux con terminal **`fish`**) se necesita:

1. **VMware Workstation** instalado y servicios de red virtual activos (`vmware-networks`).
2. **[Vagrant](https://developer.hashicorp.com/vagrant/install)** con el plugin **`vagrant-vmware-desktop`** y el servicio del sistema **`vagrant-vmware-utility`** habilitado:
   ```fish
   vagrant plugin install vagrant-vmware-desktop
   sudo systemctl enable --now vagrant-vmware-utility
   ```
3. Puertos **`8080/tcp`** y **`8443/tcp`** libres en el equipo anfitrión.
4. Conexión a Internet durante el aprovisionamiento para descargar la caja `generic/debian12`, paquetes APT, WP-CLI, el núcleo de WordPress, tema y plugins.
5. Herramienta **WPScan** disponible (ejecutada en la práctica mediante `vagrant ssh -c "wpscan ..."` contra `https://localhost:8443`) para generar los informes comparativos.

### Estructura del repositorio

```text
practica-wordpress-lemp/
├── Vagrantfile                        # Definición de la VM lempAlejandro, puertos, rsync y provisioners
├── .env.example                       # Plantilla pública de variables de entorno (credenciales y parámetros)
├── README.md                          # Documentación técnica y memoria completa de la práctica
├── provision/
│   ├── lemp.sh                        # Instalación de Nginx, MariaDB, PHP 8.2-FPM, límites y BD wordpress
│   ├── wordpress.sh                   # Despliegue desatendido con WP-CLI, roles, tema y plugins
│   ├── https.sh                       # Certificado autofirmado SAN, HTTP/2, redirección 301 y FORCE_SSL_ADMIN
│   └── hardening.sh                   # Bastionado de Nginx, wp-config.php, mu-plugin y Fail2Ban (nftables)
├── auditoria/
│   ├── wpscan-antes.txt               # Informe de WPScan antes de ejecutar hardening.sh
│   └── wpscan-despues.txt             # Informe de WPScan tras aplicar hardening.sh
├── capturas/
│   ├── 01_vagrant_status.png          # Estado de la VM y hostname lempAlejandro
│   ├── 02_servicios_puertos.png       # Servicios LEMP/Fail2Ban activos, jail y puertos en escucha
│   ├── 03_bd_permisos.png             # Base de datos, grants, usuarios/plugins WP-CLI y permisos
│   ├── 04_redireccion_cert_h2.png     # Redirección 301, HTTP/2 y certificado X.509 con SAN
│   ├── 05_wordpress_https.png         # Portada en español y cabecera HTTP/2 con cabeceras de seguridad
│   ├── 06_wpscan_antes.png            # Hallazgos iniciales de WPScan
│   ├── 07_hardening_panel.png         # Menú Plugins sin editor de archivos y /readme.html 404 Not Found
│   ├── 08_wpscan_despues.png          # Verificación post-bastionado con WPScan
│   ├── 09_subida_imagen.png           # Biblioteca de medios (límite 64 MB) y subida sobre HTTPS
│   ├── error01_vmnet8.png             # Error inicial del servicio NAT en vmnet8 de VMware
│   └── error02_nginx_ipv6.png         # Error de enlace de Nginx en [::1]:8443
└── screencast/
    └── wordpress-lemp.mp4             # Vídeo demostrativo del despliegue y validaciones
```


---

## 4. Diseño de la infraestructura (`Vagrantfile` y `.env.example`)

### 4.1. Contenido de `Vagrantfile`

```ruby
Vagrant.configure("2") do |config|
  # Caja base Debian 12 compatible con VMware Desktop
  config.vm.box = "generic/debian12"

  # Sincronización explícita por rsync para garantizar acceso a /vagrant en VMware
  config.vm.synced_folder ".", "/vagrant", type: "rsync",
    rsync__exclude: [".vagrant/", "capturas/", "screencast/", "auditoria/"]

  config.vm.define "lempAlejandro" do |lemp|
    lemp.vm.hostname = "lempAlejandro"

    # Mapeo de puertos entre el equipo anfitrión y la máquina virtual
    lemp.vm.network "forwarded_port", guest: 80, host: 8080
    lemp.vm.network "forwarded_port", guest: 443, host: 8443

    lemp.vm.provider "vmware_desktop" do |v|
      v.gui = false
      v.memory = "2048"
      v.cpus = 2
      v.linked_clone = false
    end

    # Ejecución secuencial automática con 'vagrant up'
    lemp.vm.provision "lemp", type: "shell", path: "provision/lemp.sh"
    lemp.vm.provision "wordpress", type: "shell", path: "provision/wordpress.sh"
    lemp.vm.provision "https", type: "shell", path: "provision/https.sh"
    lemp.vm.provision "hardening", type: "shell", path: "provision/hardening.sh"
  end
end
```

### 4.2. Explicación detallada del `Vagrantfile`

* `config.vm.box = "generic/debian12"`: Selecciona la imagen oficial minimalista de Debian 12 (*Bookworm*) con soporte nativo para el proveedor VMware.
* `config.vm.synced_folder ".", "/vagrant", type: "rsync", rsync__exclude: [...]`: Garantiza que `.env`/`.env.example` y `provision/` estén accesibles en `/vagrant` dentro de la VM sin depender de módulos HGFS de VMware, excluyendo ficheros pesados o binarios locales (`capturas/`, `screencast/`, `auditoria/` y `.vagrant/`).
* `config.vm.define "lempAlejandro"` y `lemp.vm.hostname = "lempAlejandro"`: Define la instancia y fija su nombre de host conforme a la convención del módulo.
* `forwarded_port` (`80 -> 8080` y `443 -> 8443`): Publica los puertos web de la máquina virtual hacia los puertos locales `8080` y `8443` del anfitrión.
* Bloque `vmware_desktop`: Ejecuta la máquina en modo *headless* (`v.gui = false`), asigna `2048 MB` de memoria RAM y `2` núcleos virtuales (`v.cpus = 2`) para ejecutar WordPress, WP-CLI y WPScan con holgura, y desactiva los clones enlazados (`v.linked_clone = false`) para garantizar la estabilidad tras reinicios.
* Provisionadores secuenciales (`lemp`, `wordpress`, `https`, `hardening`): Permiten desplegar toda la infraestructura automáticamente con `vagrant up`, o reejecutar o escalonar fases concretas con `vagrant up --provision-with <fases>` (por ejemplo, para ejecutar WPScan antes y después de `hardening`).

### 4.3. Plantilla de variables de entorno (`.env.example`)

Para centralizar parámetros y credenciales sin exponer claves reales en el repositorio, todos los scripts cargan `/vagrant/.env` (o `/vagrant/.env.example` como respaldo):

```bash
# Identificación de la máquina y direcciones
VM_NAME="lempAlejandro"
WP_PATH="/var/www/wordpress"
WP_URL_HTTP="http://localhost:8080"
WP_URL_HTTPS="https://localhost:8443"

# Base de datos MariaDB
DB_NAME="wordpress"
DB_USER="wp_usuario"
DB_PASS="Ejemplo_Pass_BD_2026!"

# Límites de subida (mínimo 64 MB para archivos y 65 MB para la petición completa)
UPLOAD_MAX_SIZE="64M"
POST_MAX_SIZE="65M"

# Configuración de WordPress
WP_LOCALE="es_ES"
WP_TIMEZONE="Europe/Madrid"
WP_TITLE="Portal WordPress de Alejandro Duque"
WP_THEME="astra"
WP_PLUGINS="limit-login-attempts-reloaded classic-editor"

# Usuario Administrador (prohibido usar 'admin')
WP_ADMIN_USER="alejandro"
WP_ADMIN_PASS="Ejemplo_Admin_2026!"
WP_ADMIN_EMAIL="alejandro@ejemplo.local"

# Usuarios adicionales requeridos (editor, autor y colaborador)
WP_EDITOR_USER="editor_alejandro"
WP_EDITOR_PASS="Ejemplo_Editor_2026!"
WP_EDITOR_EMAIL="editor@ejemplo.local"

WP_AUTHOR_USER="autor_alejandro"
WP_AUTHOR_PASS="Ejemplo_Autor_2026!"
WP_AUTHOR_EMAIL="autor@ejemplo.local"

WP_CONTRIBUTOR_USER="colaborador_alejandro"
WP_CONTRIBUTOR_PASS="Ejemplo_Colab_2026!"
WP_CONTRIBUTOR_EMAIL="colaborador@ejemplo.local"

# Certificado autofirmado (SAN) y control de intentos de acceso
SSL_DAYS="365"
SSL_SUBJECT="/C=ES/ST=Badajoz/L=Merida/O=IES Albarregas/OU=ASIR/CN=localhost"
SSL_SAN="DNS:localhost,IP:127.0.0.1"
LOGIN_MAX_INTENTOS="4"
LOGIN_SEGUNDOS_BLOQUEO="1200"
```

---

## 5. Aprovisionamiento de la pila LEMP (`provision/lemp.sh`)

### 5.1. Contenido de `provision/lemp.sh`

```bash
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
```

### 5.2. Explicación detallada de las órdenes

* `set -euo pipefail` y `cargar_env()`: Activa el modo estricto de Bash y limpia posibles saltos de línea CRLF (`sed 's/\r$//'`) antes de exportar las variables desde `/vagrant/.env` o `/vagrant/.env.example`.
* `apt-get install -y nginx mariadb-server php-fpm ...`: Instala el servidor web **Nginx**, el motor **MariaDB**, **PHP 8.2-FPM**, la interfaz CLI y todas las extensiones requeridas y recomendadas por WordPress (`php-mysql` para SQL, `php-curl` para peticiones remotas, `php-gd` y `php-imagick` para miniaturas y tratamiento multimedia, `php-intl` y `php-mbstring` para UTF-8 e internacionalización, `php-xml` para feeds/sitemaps, `php-zip` para paquetes y `php-bcmath`).
* `/etc/php/${PHP_VER}/${sapi}/conf.d/99-wordpress.ini`: Fija `upload_max_filesize = 64M`, `post_max_size = 65M`, `memory_limit = 256M`, `max_execution_time = 300` y desactiva `cgi.fix_pathinfo = 0` tanto en PHP-FPM como en CLI para evitar vulnerabilidades de resolución de rutas en FastCGI.
* `/etc/nginx/conf.d/uploads.conf`: Define `client_max_body_size 65M;` de forma global en Nginx para permitir la subida de ficheros multimedia superiores a 2 MB sin errores `413 Request Entity Too Large`.
* `sed -i 's/^#\?bind-address.*/bind-address = 127.0.0.1/' ...`: Restringe MariaDB exclusivamente a la interfaz loopback (`127.0.0.1:3306`).
* Sentencias `mariadb -e ...`: Crean de forma idempotente la base de datos `wordpress` con conjunto de caracteres `utf8mb4_unicode_ci` y el usuario `'wp_usuario'@'localhost'` con privilegios limitados únicamente a esa base de datos.
* `systemctl enable --now ...` y `systemctl restart ...`: Habilitan al arranque y reinician `mariadb`, `php8.2-fpm` y `nginx`.

---

## 6. Despliegue automatizado de WordPress con WP-CLI (`provision/wordpress.sh`)

### 6.1. Contenido de `provision/wordpress.sh`

```bash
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
```

### 6.2. Explicación detallada de las órdenes

* Validación de usuario administrador: Bloquea la ejecución si `WP_ADMIN_USER` es `admin` para evitar el usuario predeterminado más atacado por fuerza bruta.
* Función auxiliar `wp_cli()`: Ejecuta `/usr/local/bin/wp` como usuario `www-data` (sin usar `--allow-root` como `root`) fijando `WP_CLI_CACHE_DIR=/tmp/wp-cli-cache` para que la caché sea escribible.
* `wp_cli core download`, `config create`, `core install`: Descarga WordPress en español (`es_ES`), crea `wp-config.php` conectado a `127.0.0.1` e inicializa la base de datos de forma desatendida.
* Idioma, zona horaria y enlaces permanentes: Activa `es_ES`, ajusta `Europe/Madrid` y establece la estructura de enlaces amigables `/%postname%/`.
* Tema, plugins y limpieza: Instala y activa el tema **Astra** y los plugins **Limit Login Attempts Reloaded** y **Classic Editor**, elimina cualquier tema o plugin inactivo para reducir la superficie de ataque, e instala los paquetes de traducción al español.
* Gestión de contenido y roles: Crea las cuentas `editor_alejandro`, `autor_alejandro` y `colaborador_alejandro`, borra las entradas/páginas de ejemplo iniciales, renombra la categoría `uncategorized` a `General` y publica la página *Sobre este proyecto* junto con dos entradas iniciales.
* Permisos del sistema de archivos: Fija propiedad `www-data:www-data`, permisos `755` en directorios, `644` en ficheros y `640` en `wp-config.php` para evitar lectura por otros usuarios locales.

### 6.3. Cuentas y roles configurados en WordPress

| Usuario | Rol | Correo electrónico | Contraseña (`.env.example`) | Permisos y función verificada |
| :--- | :--- | :--- | :--- | :--- |
| `alejandro` | **Administrador** | `alejandro@ejemplo.local` | `Ejemplo_Admin_2026!` | Control total del sitio y verificación del bloqueo de edición de archivos |
| `editor_alejandro` | **Editor** | `editor@ejemplo.local` | `Ejemplo_Editor_2026!` | Creación, edición y publicación de entradas y páginas propias y de terceros |
| `autor_alejandro` | **Autor** | `autor@ejemplo.local` | `Ejemplo_Autor_2026!` | Creación, edición y publicación únicamente de sus propias entradas |
| `colaborador_alejandro` | **Colaborador** | `colaborador@ejemplo.local` | `Ejemplo_Colab_2026!` | Redacción de borradores enviados a revisión, sin permiso de publicación |

---

## 7. Configuración HTTPS, certificado SAN y HTTP/2 (`provision/https.sh`)

### 7.1. Contenido de `provision/https.sh`

```bash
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
```

### 7.2. Explicación detallada de las órdenes

* `openssl req -x509 -nodes -newkey rsa:2048 ... -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"`: Emite un certificado autofirmado válido durante `365` días con clave RSA de 2048 bits (`chmod 600` en `/etc/ssl/private/wordpress.key`) incluyendo explícitamente la extensión **Subject Alternative Name (SAN)** exigida por navegadores modernos para `localhost` y `127.0.0.1`.
* Bloque `server` HTTP (`listen 80`): Responde con `return 301 https://localhost:8443$request_uri;` redirigiendo de forma permanente todo el tráfico recibido desde `http://localhost:8080`.
* Bloque `server` HTTPS: Habilita `ssl http2` en los puertos `443` y `127.0.0.1:8443` (este último permite ejecutar auditorías locales como WPScan directamente contra `https://localhost:8443` desde el interior de la propia VM), restringe protocolos a `TLSv1.2` y `TLSv1.3`, pasa `fastcgi_param HTTPS on;` a PHP-FPM e incluye los fragmentos de seguridad `/etc/nginx/snippets/wordpress-*.conf`.
* `wp_cli option update` y `wp_cli search-replace`: Actualizan las URLs `home` y `siteurl` a `https://localhost:8443`, migran todas las referencias en base de datos para eliminar contenido mixto y activan `FORCE_SSL_ADMIN`.

---

## 8. Bastionado del servidor y defensa activa (`provision/hardening.sh`)

### 8.1. Contenido de `provision/hardening.sh`

```bash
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
```

### 8.2. Explicación detallada de las órdenes

* `DISALLOW_FILE_EDIT = true`: Deshabilita desde `wp-config.php` los editores de código de temas y plugins dentro del escritorio de WordPress, impidiendo la inyección de PHP arbitrario incluso ante el compromiso de una cuenta administradora.
* `/etc/nginx/conf.d/security.conf` y `snippets/wordpress-seguridad.conf`: Ocultan la versión exacta de Nginx (`server_tokens off;`), añaden cabeceras defensivas (`X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy`), devuelven `404` ante documentación (`readme`, `license`, `changelog`), bloquean `xmlrpc.php` y prohíben ejecutar código `.php` dentro de `/uploads/`.
* *Mu-plugin* `security-hardening.php`: Se carga automáticamente sin poder desactivarse desde el panel; elimina la etiqueta `wp_generator` en HTML y RSS, ofusca las cadenas `?ver=` de hojas de estilo y scripts mediante `wp_hash()`, deshabilita XML-RPC y bloquea los endpoints públicos `/wp/v2/users` de la API REST para usuarios no autenticados.
* Limpieza de documentación: Borra `readme.html`, `license.txt`, `licencia.txt`, `wp-config-sample.php` y ficheros `readme`/`changelog`/`license` de temas y plugins.
* Defensa frente a fuerza bruta: Combina **Limit Login Attempts Reloaded** (`4` intentos / `1200` segundos de bloqueo) con **Fail2Ban** adaptado a **Debian 12** (`backend = systemd` y `banaction = nftables-multiport` en `jail.local`, junto a la jaula `wordpress-login` supervisando peticiones `POST /wp-login.php` con código `200` en `/var/log/nginx/wordpress_access.log`).

---

## 9. Ejecución paso a paso, auditoría WPScan y validación

### 9.1. Despliegue por fases para realizar la auditoría comparativa

Todos los comandos locales están adaptados a la terminal **`fish`** de CachyOS:

```fish
# 1. Preparar el archivo de entorno local a partir de la plantilla
cp .env.example .env

# 2. Arrancar las redes virtuales de VMware y levantar la VM hasta HTTPS (sin hardening todavía)
sudo vmware-networks --start
vagrant up --provision-with lemp,wordpress,https

# 3. Ejecutar el primer escaneo WPScan previo al bastionado y guardar el informe
vagrant ssh -c "wpscan --url https://localhost:8443 --disable-tls-checks --enumerate vp,vt,u --format cli-no-colour --output /tmp/wpscan-antes.txt && cat /tmp/wpscan-antes.txt" > auditoria/wpscan-antes.txt

# 4. Aplicar la fase de bastionado (hardening.sh)
vagrant provision --provision-with hardening

# 5. Limpiar caché de WPScan y lanzar el segundo escaneo post-bastionado
vagrant ssh -c "rm -rf ~/.wpscan/cache && wpscan --url https://localhost:8443 --disable-tls-checks --cache-ttl 0 --enumerate vp,vt,u --format cli-no-colour --output /tmp/wpscan-despues.txt && cat /tmp/wpscan-despues.txt" > auditoria/wpscan-despues.txt
```

> Si se desea desplegar todo el entorno directamente de principio a fin sin pausa intermedia para auditoría, basta con ejecutar `vagrant up`.

### 9.2. Auditoría de seguridad con WPScan (Antes vs. Después)

* **Informe previo al bastionado:** [`auditoria/wpscan-antes.txt`](auditoria/wpscan-antes.txt)
* **Informe posterior al bastionado:** [`auditoria/wpscan-despues.txt`](auditoria/wpscan-despues.txt)

| Vector / Hallazgo auditado | Riesgo | Estado inicial (`wpscan-antes.txt`) | Medida aplicada | Resultado tras bastionado (`wpscan-despues.txt`) |
| :--- | :--- | :--- | :--- | :--- |
| **Versión de Nginx** | **Medio:** facilita buscar CVE específicos | Expuesta (`server: nginx/1.22.1`) | `server_tokens off;` en `/etc/nginx/conf.d/security.conf` | Oculta (`server: nginx`) + cabecera `referrer-policy` |
| **Interfaz `xmlrpc.php`** | **Medio:** vector de fuerza bruta y *pingback* | Detectada (`XML-RPC seems to be enabled`) | Regla `location = /xmlrpc.php` (`deny all`) + filtro `xmlrpc_enabled` | Eliminada de los hallazgos (bloqueada) |
| **Fichero `readme.html` y `readme.txt`** | **Bajo:** revela la versión exacta del núcleo y tema | Accesibles (`/readme.html` y `astra/readme.txt`) | Borrado físico + regla Nginx `return 404` | No encontrados (`404 Not Found`) |
| **Huella de versión de WordPress** | **Medio:** expone la versión exacta (`7.2`) | Detectada en *RSS Generator* (`?v=7.2`) | Eliminación de `wp_generator`, filtro RSS y hash en `?ver=` | No detectada (`The WordPress version could not be detected.`) |
| **Enumeración vía API REST** | **Medio:** expone usuarios vía JSON público | Confirmada vía `/wp-json/wp/v2/users` | Deshabilitado `/wp/v2/users` para no autenticados en `mu-plugin` | Eliminado el vector REST API (siguen visibles vía *Author Sitemap* / IDs) |
| **Edición de archivos desde el panel** | **Alto:** permite inyectar PHP tras comprometer cuenta | Activa en Apariencia y Plugins | `DISALLOW_FILE_EDIT = true` en `wp-config.php` | Menús de edición eliminados del escritorio |
| **Ataques de fuerza bruta en login** | **Alto:** intentos ilimitados sobre `wp-login.php` | Sin límite de intentos ni bloqueo IP | Limit Login Attempts (`4` intentos) + *jail* `wordpress-login` en Fail2Ban | Bloqueo temporal automático en WordPress y `nftables` |

### 9.3. Evidencias gráficas de comprobación y validación

#### Estado de la máquina virtual (`lempAlejandro`)

```fish
vagrant status
vagrant ssh -c "hostname"
```

![Estado de la máquina virtual y hostname](capturas/01_vagrant_status.png)

*Comprobación de `vagrant status` (`running (vmware_desktop)`) y salida de `hostname` (`lempAlejandro`).*

#### Servicios LEMP, Fail2Ban y puertos en escucha

```fish
vagrant ssh -c "sudo systemctl status nginx php8.2-fpm mariadb fail2ban --no-pager -n 0 | grep -E '●|Active:' && sudo fail2ban-client status wordpress-login && sudo ss -tlnp"
```

![Servicios LEMP y puertos en escucha](capturas/02_servicios_puertos.png)

*Servicios `nginx`, `php8.2-fpm`, `mariadb` y `fail2ban` activos; jaula `wordpress-login` supervisando `/var/log/nginx/wordpress_access.log`; MariaDB escuchando exclusivamente en `127.0.0.1:3306` y Nginx en `80`, `443` y `127.0.0.1:8443`.*

#### Base de datos dedicada, usuarios, plugins y permisos en `/var/www/wordpress`

```fish
vagrant ssh -c "sudo mariadb -e \"SHOW DATABASES; SHOW GRANTS FOR 'wp_usuario'@'localhost';\" && cd /var/www/wordpress && sudo -u www-data wp user list && sudo -u www-data wp plugin list && stat -c '%a %U:%G %n' . wp-config.php index.php"
```

![Base de datos dedicada y permisos](capturas/03_bd_permisos.png)

*Base de datos `wordpress` con privilegios exclusivos para `wp_usuario@localhost`, cuatro usuarios con roles diferenciados (`administrator`, `editor`, `author`, `contributor`), plugins `classic-editor`, `limit-login-attempts-reloaded` y `security-hardening` (`must-use`), y permisos `755` / `640` (`wp-config.php`) / `644` (`index.php`).*

#### Redirección `8080 -> 8443`, certificado TLS y `HTTP/2`

```fish
curl -sI http://localhost:8080 | grep -E 'HTTP|Location'
curl -skI https://localhost:8443 | grep -E 'HTTP|Server'
vagrant ssh -c "openssl x509 -in /etc/ssl/certs/wordpress.crt -noout -subject -issuer -ext subjectAltName"
```

![Redirección 301, certificado TLS y HTTP/2](capturas/04_redireccion_cert_h2.png)

*Redirección `HTTP/1.1 301 Moved Permanently` hacia `https://localhost:8443/`, respuesta `HTTP/2 200` y certificado X.509 con extensión `Subject Alternative Name` (`DNS:localhost, IP Address:127.0.0.1`).*

#### Portada en español sobre HTTPS y cabeceras de seguridad

![Portada de WordPress en español y cabeceras HTTP/2](capturas/05_wordpress_https.png)

*Portal WordPress de Alejandro Duque con tema Astra en español, categoría `General`, página `Sobre este proyecto`, entradas iniciales y herramientas de desarrollador confirmando `HTTP/2`, `server: nginx`, `x-frame-options: SAMEORIGIN`, `x-content-type-options: nosniff` y `referrer-policy: strict-origin-when-cross-origin`.*

#### Auditoría inicial con WPScan (`wpscan-antes.txt`)

```fish
grep -E '^\[|server:|Readme:|\| Version:' auditoria/wpscan-antes.txt
```

![Auditoría inicial con WPScan](capturas/06_wpscan_antes.png)

*Detección inicial de `server: nginx/1.22.1`, `xmlrpc.php`, `/readme.html`, versión de WordPress `7.2`, `astra/readme.txt` y enumeración de los cuatro usuarios.*

#### Verificación del bastionado en el panel (`DISALLOW_FILE_EDIT` y `404`)

![Verificación del bastionado en el panel](capturas/07_hardening_panel.png)

*Menú de Plugins y Apariencia sin editor de archivos por `DISALLOW_FILE_EDIT = true`, junto con la respuesta `404 Not Found` de Nginx al solicitar `https://localhost:8443/readme.html`.*

#### Auditoría final con WPScan (`wpscan-despues.txt`)

![Auditoría final con WPScan](capturas/08_wpscan_despues.png)

*Escaneo tras aplicar `hardening.sh`: cabecera `server: nginx` sin versión, eliminación de `xmlrpc.php` y `readme.html`, detección de `mu-plugins` y ocultación completa de la versión de WordPress (`The WordPress version could not be detected.`).*

#### Prueba de subida multimedia sobre HTTPS (`64 MB`)

![Prueba de subida de imagen superior a 2 MB](capturas/09_subida_imagen.png)

*Biblioteca de medios en `https://localhost:8443/wp-admin/upload.php` mostrando `Tamaño máximo de archivo: 64 MB.` y la imagen subida correctamente sobre HTTPS.*

---

## 10. Screencast demostrativo

El vídeo completo verificando secuencialmente el funcionamiento de la máquina virtual, los servicios y puertos, la redirección `8080 -> 8443` con certificado SAN y HTTP/2, la portada personalizada, los usuarios y roles (incluyendo acceso de colaborador), las medidas de bastionado, la comparativa de WPScan y la subida de una imagen superior a 2 MB se encuentra en el repositorio:

* **[Ver vídeo demostrativo (`screencast/wordpress-lemp.mp4`)](screencast/wordpress-lemp.mp4)**

---

## 11. Incidencias encontradas y soluciones aplicadas

### Incidencia 1: Fallo de inicio del servicio NAT en `vmnet8` de VMware

![Incidencia de fallo de servicio NAT en vmnet8](capturas/error01_vmnet8.png)

* **Diagnóstico:** Al ejecutar `sudo vmware-networks --start` y `vagrant up --provision-with lemp,wordpress,https`, VMware devolvió `Failed to start NAT service on vmnet8` y Vagrant detuvo el arranque de `lempAlejandro` por colisión con procesos residuales de red (`vmnet-natd`) de sesiones anteriores.
* **Solución:** Se detuvieron las redes virtuales de VMware, se forzaron a finalizar los procesos `vmnet-natd` colgados, se reinició el servicio `vagrant-vmware-utility` y se levantaron nuevamente las interfaces antes de relanzar Vagrant:

```fish
sudo vmware-networks --stop
sudo pkill -9 -f vmnet-natd; true
sudo systemctl restart vagrant-vmware-utility
sudo vmware-networks --start
```

### Incidencia 2: Fallo de arranque de Nginx al enlazar loopback IPv6 (`[::1]:8443`)

![Incidencia de enlace IPv6 en Nginx](capturas/error02_nginx_ipv6.png)

* **Diagnóstico:** Durante las primeras pruebas de `provision/https.sh`, la configuración `nginx -t` falló con `nginx: [emerg] bind() to [::1]:8443 failed (99: Cannot assign requested address)` debido a que la interfaz `lo` de la caja minimalista `generic/debian12` no disponía de la dirección IPv6 `::1` asignada en ese entorno.
* **Solución:** Se configuró explícitamente la escucha loopback en IPv4 (`listen 127.0.0.1:8443 ssl http2;`) dentro de `/etc/nginx/sites-available/wordpress`, validando posteriormente la sintaxis con `nginx -t` y comprobando los sockets activos con `sudo ss -tlnp`.

### Incidencia 3: Fallo de `fail2ban.service` por ausencia de `/var/log/auth.log` en Debian 12

* **Diagnóstico:** Debian 12 (*Bookworm*) prescinde de `rsyslog` por defecto y centraliza los registros del sistema en `systemd-journald`, lo que provoca que la jaula predeterminada `sshd` de Fail2Ban falle al arrancar buscando `/var/log/auth.log`.
* **Solución:** En `provision/hardening.sh` se generó `/etc/fail2ban/jail.local` con `backend = systemd` y `banaction = nftables-multiport` (instalando el paquete `nftables`), manteniendo `backend = auto` exclusivamente en la jaula `wordpress-login` para monitorizar el fichero `/var/log/nginx/wordpress_access.log`.

---

## 12. Decisiones técnicas y conclusiones

| Aspecto del despliegue | Implementación adoptada | Justificación técnica |
| :--- | :--- | :--- |
| **Sincronización con VMware** | `synced_folder` explícito con `type: "rsync"` | Evita que `/vagrant` quede vacío en `generic/debian12` al no depender de módulos HGFS |
| **Gestión de credenciales** | Plantilla `.env.example` pública + `.env` local | Centraliza contraseñas, límites y cuentas en un único punto sin exponer secretos en GitHub |
| **Base de datos local** | `bind-address = 127.0.0.1` + `'wp_usuario'@'localhost'` | Aplica el principio de mínimo privilegio evitando exposición en red del puerto `3306` |
| **Acceso HTTPS local** | Certificado autofirmado con extensión SAN + `127.0.0.1:8443` | Permite validación TLS/HTTP2 en navegador y ejecución directa de WPScan desde la VM |
| **Bastionado en capas** | Nginx (`security.conf`) + `wp-config.php` + `mu-plugin` + Fail2Ban | Reduce la huella del servidor, bloquea `xmlrpc.php`/edición web y mitiga fuerza bruta |

El despliegue automatizado mediante **Vagrant** y scripts idempotentes en **Bash** permite reproducir de forma íntegra y en pocos minutos una pila **LEMP** segura con **WordPress** sobre **Debian 12**, verificando mediante auditorías **WPScan** antes y después del bastionado la reducción efectiva de superficie de exposición.

---

## 13. Bibliografía y uso de Inteligencia Artificial

### Referencias técnicas

* [Documentación oficial de Vagrant (Provider VMware & Rsync)](https://developer.hashicorp.com/vagrant/docs)
* [Documentación oficial de Nginx](https://nginx.org/en/docs/)
* [Documentación oficial de MariaDB](https://mariadb.com/kb/en/documentation/)
* [Manual de PHP: configuración y directivas de seguridad](https://www.php.net/manual/es/ini.core.php)
* [Documentación oficial de WP-CLI](https://wp-cli.org/)
* [Guía oficial de Hardening de WordPress](https://developer.wordpress.org/advanced-administration/security/hardening/)
* [Documentación oficial de WPScan](https://github.com/wpscanteam/wpscan/wiki)
* [Documentación de Fail2Ban](https://www.fail2ban.org/wiki/index.php/Main_Page)

### Uso de herramientas de Inteligencia Artificial

| Herramienta | Propósito en la práctica | Fecha |
| :--- | :--- | :--- |
| **Gemini** | Apoyo en la revisión de scripts de aprovisionamiento y diagnóstico de incidencias en Debian 12 / VMware. | Diciembre de 2026 |
