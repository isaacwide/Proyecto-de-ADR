#!/usr/bin/env bash
#Isaac es gai (confirmado)
#A karla le gusta jungkook (tenganle fe)
#A mi me gusta el amigo de mi amiga (que guapo esta)
ORIGEN="${BASE_SRV:-/srv/tienda}"
DESTINO="${DIR_BACKUP:-/backup/tienda}"
mkdir -p "$DESTINO"
# Respaldo diario de ventas con tar gzip
respaldo_gzip() {
    echo "Haciendo respaldo de ventas..."
    tar -czvf "$DESTINO/ventas_dia.tar.gz" "$ORIGEN/ventas"
    echo "Listo: $DESTINO/ventas_dia.tar.gz"
}

# Cierre mensual con tar bzip2
respaldo_bzip2() {
    echo "Haciendo cierre del mes..."
    tar -cjvf "$DESTINO/cierre_mes.tar.bz2" "$ORIGEN"
    echo "Listo: $DESTINO/cierre_mes.tar.bz2"
}

# Copia espejo con rsync
respaldo_rsync() {
    echo "Sincronizando espejo..."
    rsync -avz --delete "$ORIGEN/" "$DESTINO/espejo/"
    echo "Listo: $DESTINO/espejo"
}

# Respaldo de la partición con dump
respaldo_dump() {
    echo "Haciendo dump de /srv..."
    dump -0uf "$DESTINO/srv.dump" /srv
}

# Restaurar el dump 
respaldo_restore() {
    mkdir -p "$DESTINO/restaurado"
    cd "$DESTINO/restaurado" || return
    restore -rf "$DESTINO/srv.dump"
    echo "Restaurado en: $DESTINO/restaurado"
    cd - > /dev/null
}

# Menú del módulo :D
respaldo_menu() {
    while true; do
        echo
        echo "===== RESPALDO ====="
        echo "1. Respaldo de ventas"
        echo "2. Cierre mensual"
        echo "3. Espejo- Copia de algo :D"
        echo "4. Dump"
        echo "5. Restore"
        echo "6. Regresar"
        read -rp "Elige una opcion: " op

        case "$op" in
            1) respaldo_gzip ;;
            2) respaldo_bzip2 ;;
            3) respaldo_rsync ;;
            4) respaldo_dump ;;
            5) respaldo_restore ;;
            6) return ;;
            *) echo "Opcion invalida" ;;
        esac
    done
}
