#!/bin/bash

set -e 
source .env
set -x

# ---------- 0. Comprobar que se ejecuta con sudo ----------
# SUDO_USER es el usuario que lanzó sudo (ubuntu). Lo usaremos para que el paquete sea suyo

if [ -z "$SUDO_USER" ]; then
    echo "ERROR: ejecuta el script con sudo, no como root"
    exit 1
fi


# ---------- 1. Detectar el modo de instalación ----------

if [ -f /var/www/html/wordpress/wp-config.php ]; then 
    MODO="propio_directorio"
    WP_DIR=/var/www/html/wordpress
elif [ -f /var/www/html/wp-config.php ]; then
    MODO="raiz"
    WP_DIR=/var/www/html
else 
    echo "ERROR: no encuentro WordPress instalado en /var/www/html"
    exit 1
fi

echo "Modo de instalación detectado: $MODO ($WP_DIR)"

# ---------- 2. Nombre del paquete ----------

FECHA=$(date +%Y%m%d-%H%M)
PAQUETE=/tmp/wordpress-$SERVER_NAME-$FECHA.tar.gz
TRABAJO=/tmp/backup_wordpress

# Carpeta temporal de trabajo, siempre limpia

rm -rf $TRABAJO
mkdir $TRABAJO

# ---------- 3. Volcado de la base de datos ----------

echo "Haciendo el volcado de la base de datos..."
mysqldump -u root $WORDPRESS_DB_NAME > $TRABAJO/wordpress.sql

if [ -s $TRABAJO/wordpress.sql ]; then
    echo "OK: wordpress.sql creado"
else 
    echo "ERROR: wordpress.sql está vacío"
    exit 1
fi


# ---------- 4. Copia de wp-content ----------

echo "Empaquetando wp-content..."
tar -czf $TRABAJO/wp-content.tar.gz -C $WP_DIR wp-content


# ---------- 5. Datos del origen ----------

echo "ORIGEN_SERVER=$SERVER_NAME" > $TRABAJO/origen.env
echo "ORIGEN_MODO=$MODO" >> $TRABAJO/origen.env

# ---------- 6. Paquete final ----------

echo "Creando el paquete $PAQUETE..."
tar -czf $PAQUETE -C $TRABAJO wordpress.sql wp-content.tar.gz origen.env



# ---------- 7. Suma de comprobación ----------
# Entramos en /tmp para que el .sha256 lleve solo el nombre del archivo


cd /tmp
sha256sum wordpress-$SERVER_NAME-$FECHA.tar.gz > $PAQUETE.sha256


# ---------- 8. Permisos y propietario ----------

chmod 600 $PAQUETE $PAQUETE.sha256
chown $SUDO_USER:$SUDO_USER $PAQUETE $PAQUETE.sha256

# ---------- 9. Borrar la carpeta temporal ----------
# Contiene el volcado de la base de datos, con usuarios y hashes de contraseñas

rm -rf $TRABAJO

# ---------- Comprobar que todo está bien ----------

ls -l $PAQUETE $PAQUETE.sha256

if sha256sum -c $PAQUETE.sha256; then
    echo "OK: el paquete coincide con su suma de comprobación"
else 
    echo "ERROR: el paquete no coinicide con su suma de comprobación"
    exit 1
fi

echo "Contenido del paquete:"
tar -tzf $PAQUETE

echo "Copia de seguridad creada: $PAQUETE"


















