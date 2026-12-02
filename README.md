# Práctica 2.4. Despliegue automatizado de WordPress en AWS EC2 y réplica en otra instancia
 
**Alumno:** Cristian Platero
**Módulo:** Despliegue de Aplicaciones Web · DAW 2 · Curso 2026-27
**IP elástica de mi instancia:** 52.22.69.232
**Compañero:** _(nombre y IP elástica)_
**Modo de instalación elegido (raíz / propio directorio):** _(pendiente)_
 
---
 
## Estado de la práctica
 
| Apartado | Estado |
|---|---|
| Preparación en AWS | ✅ Hecho |
| A1. Archivo `.env` | ✅ Hecho |
| A2. `install_lamp.sh` | ✅ Hecho y ejecutado |
| A3. `setup_https.sh` | ✅ Hecho y ejecutado |
| A4. `deploy_wordpress_root_directory.sh` | ✍️ Script hecho, falta ejecutar |
| A5. `deploy_wordpress_own_directory.sh` | ✍️ Script hecho, falta ejecutar (solo si se elige este modo) |
| A6. Seguridad con `.htaccess` | ✍️ Archivos hechos, falta probar |
| A7. Instalación y contenido | ⏳ Pendiente |
| B1. `backup_wordpress.sh` | ⏳ Pendiente |
| B2. `restore_wordpress.sh` | ⏳ Pendiente |
| B3. Réplica cruzada | ⏳ Pendiente |
| B4. Preguntas | ⏳ Pendiente |
 
---
 
## Estructura del repositorio
 
```
.
├── README.md
├── .gitignore
├── conf
│   ├── 000-default.conf
│   └── default-ssl.conf
├── htaccess
│   ├── .htaccess
│   └── wp-admin.htaccess
└── scripts
    ├── .env.example
    ├── install_lamp.sh
    ├── setup_https.sh
    ├── deploy_wordpress_root_directory.sh
    ├── deploy_wordpress_own_directory.sh
    ├── backup_wordpress.sh
    ├── restore_wordpress.sh
    └── replicate_to_remote.sh
```
 
El archivo `scripts/.env` contiene contraseñas y **no se sube nunca**: está en el `.gitignore`. En el repositorio solo hay `.env.example`, con valores de ejemplo. Los paquetes de copia (`*.tar.gz`, `*.sql`, `*.sha256`) tampoco se suben.
 
Todos los scripts empiezan con esta cabecera y se ejecutan con `sudo` desde la carpeta `scripts`:
 
```bash
#!/bin/bash
set -e
source .env
set -x
```
 
- `set -e`: el script se detiene en el primer error.
- `source .env`: carga las variables.
- `set -x`: muestra cada comando antes de ejecutarlo. Se activa **después** de cargar el `.env` para que las contraseñas no aparezcan en pantalla (con `set -ex` juntos se mostraban al cargar las variables).
---
 
## Preparación en AWS
 
1. Instancia EC2 con Ubuntu Server 24.04 LTS (tipo: _(t2.micro / t2.small)_).
2. Par de claves: _(vockey / propio)_.
3. Grupo de seguridad con los puertos 22 (SSH), 80 (HTTP) y 443 (HTTPS) abiertos.
4. IP elástica asociada a la instancia, para que no cambie al reiniciar el laboratorio.
![Instancia, grupo de seguridad e IP elástica](img/00_preparacion_aws.png)
 
---
 
## Parte A. Despliegue automatizado en mi instancia
 
### A1. El archivo `.env`
 
Las variables que usan los scripts están en `scripts/.env.example`:
 
| Variable | Uso |
|---|---|
| `WORDPRESS_DB_NAME` | Base de datos de WordPress |
| `WORDPRESS_DB_USER` | Usuario exclusivo de esa base de datos |
| `WORDPRESS_DB_PASSWORD` | Su contraseña |
| `WORDPRESS_DB_HOST` | Servidor de MySQL |
| `IP_CLIENTE_MYSQL` | Desde dónde puede conectarse el usuario |
| `SERVER_NAME` | Mi IP elástica: URL de WordPress, `ServerName` y nombre del certificado |
| `CERT_ORGANIZATION` | Organización que aparece en el certificado |
| `IP_ADMIN` | IP pública con acceso a la administración |
 
La contraseña solo usa letras, números, `-`, `_` y `.`, porque los scripts la escriben en `wp-config.php` con `sed` y caracteres como `/`, `&` o `\` romperían el comando.
 
### A2. `install_lamp.sh`
 
Instala Apache, PHP (con las extensiones que necesita WordPress) y MySQL Server. Para cada uno comprueba primero si ya está instalado (`dpkg -s`), de modo que el script se puede repetir sin problemas. Después copia `conf/000-default.conf` (con `AllowOverride All`), activa `mod_rewrite`, borra el `index.html` por defecto, reinicia Apache y comprueba con `systemctl is-active` que Apache y MySQL están _running_ y que PHP responde.
 
📷 _Captura: salida de la primera ejecución y de la segunda (con los mensajes "ya está instalado")._
 
![Salida de install_lamp.sh](img/A2_install_lamp.png)
 
### A3. `setup_https.sh`: certificado autofirmado
 
Como no hay dominio, el certificado se crea con OpenSSL y lo firma la propia instancia. El script:
 
1. Genera el certificado y su clave solo si no existe ya uno con mi IP.
2. Copia `conf/default-ssl.conf` (host virtual del puerto 443, con `AllowOverride All` y las rutas del certificado) y pone mi IP en el `ServerName`.
3. Activa en `000-default.conf` la redirección permanente (301) de HTTP a HTTPS.
4. Activa el módulo `ssl` y el sitio `default-ssl`, comprueba la sintaxis con `apache2ctl configtest` y reinicia Apache.
El certificado lleva el campo `subjectAltName` (SAN) con mi IP (`IP:52.22.69.232`), porque los navegadores no miran el CN sino el SAN cuando se accede por IP.
 
**Comprobación del certificado y su SAN:**
 
```bash
echo | openssl s_client -connect 52.22.69.232:443 2>/dev/null \
  | openssl x509 -noout -subject -dates -ext subjectAltName
```
 
![Salida de openssl s_client con el SAN](img/A3_openssl_san.png)
 
**Certificado en el navegador** (el aviso «La conexión no es privada» es lo esperado en un certificado autofirmado):
 
![Certificado en el navegador](img/A3_certificado_navegador.png)
 
**Redirección 301 de HTTP a HTTPS:**
 
```bash
curl -I http://52.22.69.232
```
 
![Salida de curl -I con la redirección 301](img/A3_curl_301.png)
 
### A4. `deploy_wordpress_root_directory.sh`
 
Instala WordPress en `/var/www/html`. Por este orden: descarga y copia WordPress, crea la base de datos y el usuario (con `IF NOT EXISTS`, para poder repetir el script sin borrar nada), crea `wp-config.php` a partir de la plantilla y lo rellena con `sed`, sustituye las security keys por unas nuevas, copia los `.htaccess`, pone propietario `www-data` y permisos, y reinicia Apache.
 
Las líneas que usan la contraseña van rodeadas de `set +x` / `set -x` para que no aparezca en pantalla.
 
📷 _Captura: `ls -l /var/www/html` y `ls -l /var/www/html/wp-config.php`._
📷 _Captura: salida de una segunda ejecución del script sin errores._
 
_(pendiente)_
 
### A5. `deploy_wordpress_own_directory.sh`
 
_(Solo si se elige este modo.)_ Igual que el anterior, pero WordPress se instala en `/var/www/html/wordpress` y el sitio se sigue viendo en `https://52.22.69.232/`. Las diferencias: `WP_SITEURL` y `WP_HOME` en `wp-config.php`, y un `index.php` en la raíz que apunta a `wordpress/wp-blog-header.php`.
 
_(pendiente)_
 
### A6. Seguridad mínima con `.htaccess`
 
- `htaccess/.htaccess`: bloquea `wp-config.php` (403), restringe `wp-login.php` a la IP de administración y contiene las reglas de reescritura de WordPress.
- `htaccess/wp-admin.htaccess`: restringe `wp-admin/` a la IP de administración, salvo `admin-ajax.php`, que usa la parte pública del sitio.
📷 _Captura: `curl -I` sobre `wp-config.php` con el 403._
📷 _Captura: 403 en `wp-login.php` desde otra IP (por ejemplo, desde el móvil con datos móviles)._
 
_(pendiente)_
 
### A7. Instalación y contenido
 
Instalación terminada en `https://52.22.69.232`, enlaces permanentes activados («Nombre de la entrada») y contenido de prueba: una entrada con imagen destacada, un enlace interno a otra entrada y un plugin activo.
 
📷 _Captura: una entrada con enlace permanente._
 
_(pendiente)_
 
---
 
## Parte B. Réplica en la instancia de mi compañero
 
### B1. `backup_wordpress.sh`
 
_(pendiente)_
 
📷 _Captura: salida de `backup_wordpress.sh`._
 
### B2. `restore_wordpress.sh`
 
_(pendiente)_
 
📷 _Captura: salida de `restore_wordpress.sh` en la instancia de mi compañero._
 
### B3. Réplica cruzada
 
_(pendiente)_
 
📷 _Captura: `https://IP_COMPAÑERO` con mi contenido y salida de `curl -sk https://IP_COMPAÑERO/ | grep -c TU_IP`._
 
### Ampliación (opcional): `replicate_to_remote.sh`
 
_(pendiente)_
 
---
 
## B4. Preguntas
 
**1. ¿Qué diferencia hay entre replicar la receta (los scripts) y replicar los datos? ¿Qué se perdería si solo copiaras `/var/www/html` a la otra instancia?**
 
_(pendiente)_
 
**2. ¿Por qué se usa `wp search-replace` y no un `sed` sobre `wordpress.sql`?**
 
_(pendiente)_
 
**3. ¿Por qué no se puede replicar directamente de una instalación en la raíz a una en su propio directorio?**
 
_(pendiente)_
 
**4. ¿Qué pasaría si `deploy_wordpress_root_directory.sh` usara `DROP DATABASE IF EXISTS` y lo ejecutaras en una instancia con contenido?**
 
_(pendiente)_
 
**5. ¿Qué información sensible hay en el repositorio, en `.env` y en el paquete, y cómo la has protegido?**
 
_(pendiente)_
 
**6. ¿Por qué avisa el navegador con mi certificado si la conexión va cifrada? ¿Qué cambiaría con uno de Let's Encrypt o con uno firmado por la CA del aula?**
 
_(pendiente)_
 
---
 
## Referencias
 
- José Juan Sánchez Hernández. *Práctica 1.6: Instalación de WordPress en AWS EC2*. Implantación de Aplicaciones Web. https://josejuansanchez.org/iaw/practica-01-06/
- Documentación de WordPress: https://developer.wordpress.org/advanced-administration/
- OpenSSL, orden `req`: https://docs.openssl.org/3.0/man1/openssl-req/
- WP-CLI, orden `search-replace`: https://developer.wordpress.org/cli/commands/search-replace/

 
