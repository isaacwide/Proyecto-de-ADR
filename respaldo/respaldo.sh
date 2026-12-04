#!/usr/bin/env bash

respaldo_preparar() {
    RESPALDO_ORIGEN="${BASE_SRV:-/srv/tienda}"
    RESPALDO_DESTINO="${DIR_BACKUP:-/backup/tienda}"

    if ! mkdir -p "$RESPALDO_DESTINO"; then
        echo "Error: no se pudo crear el directorio de respaldo: $RESPALDO_DESTINO" >&2
        return 1
    fi
}

# Respaldo diario de ventas con tar gzip
respaldo_gzip() {
    respaldo_preparar || return 1

    #coomprobamos si existe el directorio :V
    if [[ ! -d "$RESPALDO_ORIGEN/ventas" ]]; then
        echo "Error: no existe el directorio origen: $RESPALDO_ORIGEN/ventas" >&2
        return 1
    fi

    # respaldo con una comprovacion rapida de errores
    echo "Haciendo respaldo de ventas..."
    if tar -czvf "$RESPALDO_DESTINO/ventas_dia.tar.gz" "$RESPALDO_ORIGEN/ventas"; then
        echo "Listo: $RESPALDO_DESTINO/ventas_dia.tar.gz"
    else
        echo "Error: falló el respaldo con tar gzip." >&2
        return 1
    fi
}

# Cierre mensual con tar bzip2
respaldo_bzip2() {
    respaldo_preparar || return 1

    if [[ ! -d "$RESPALDO_ORIGEN" ]]; then
        echo "Error: no existe el directorio origen: $RESPALDO_ORIGEN" >&2
        return 1
    fi

    echo "Haciendo cierre del mes..."
    if tar -cjvf "$RESPALDO_DESTINO/cierre_mes.tar.bz2" "$RESPALDO_ORIGEN"; then
        echo "Listo: $RESPALDO_DESTINO/cierre_mes.tar.bz2"
    else
        echo "Error: falló el cierre mensual con tar bzip2." >&2
        return 1
    fi
}

# Copia espejo con rsync
respaldo_rsync() {
    respaldo_preparar || return 1

    if [[ ! -d "$RESPALDO_ORIGEN" ]]; then
        echo "Error: no existe el directorio origen: $RESPALDO_ORIGEN" >&2
        return 1
    fi

    echo "Sincronizando espejo..."
    if mkdir -p "$RESPALDO_DESTINO/espejo" && rsync -avz --delete "$RESPALDO_ORIGEN/" "$RESPALDO_DESTINO/espejo/"; then
        echo "Listo: $RESPALDO_DESTINO/espejo"
    else
        echo "Error: falló la sincronización con rsync." >&2
        return 1
    fi
}

# Respaldo de /srv con xfsdump (XFS)
respaldo_dump() {
    respaldo_preparar || return 1

    local ruta="/srv" tipo punto subruta tmp_dump
    local -a args=(-F -l 0 -L "respaldo_srv" -M "tienda_xfs")

    if [[ ! -d "$ruta" ]]; then
        echo "Error: no existe el directorio $ruta." >&2
        return 1
    fi

    read -r tipo punto < <(df -PT "$ruta" 2>/dev/null | awk 'NR==2 {print $2, $7}')
    if [[ "$tipo" != "xfs" ]]; then
        echo "Error: $ruta no está en un sistema de archivos XFS (tipo: ${tipo:-desconocido})." >&2
        return 1
    fi

    tmp_dump="$RESPALDO_DESTINO/srv.xfsdump.tmp"
    rm -f "$tmp_dump"

    if [[ "$punto" != "$ruta" ]]; then
        subruta="${ruta#/}"
        [[ "$punto" != "/" ]] && subruta="${ruta#"$punto"/}"
        args+=(-s "$subruta")
    fi
    args+=(-f "$tmp_dump" "$punto")

    echo "Haciendo respaldo XFS de $ruta (punto de montaje: $punto)..."
    if xfsdump "${args[@]}" && mv -f "$tmp_dump" "$RESPALDO_DESTINO/srv.xfsdump"; then
        echo "Listo: $RESPALDO_DESTINO/srv.xfsdump"
    else
        rm -f "$tmp_dump"
        echo "Error: falló el respaldo con xfsdump." >&2
        return 1
    fi
}

# Restaurar el respaldo XFS con xfsrestore
respaldo_restore() {
    respaldo_preparar || return 1

    if [[ ! -f "$RESPALDO_DESTINO/srv.xfsdump" ]]; then
        echo "Error: no existe el archivo de respaldo: $RESPALDO_DESTINO/srv.xfsdump" >&2
        return 1
    fi

    if ! mkdir -p "$RESPALDO_DESTINO/restaurado"; then
        echo "Error: no se pudo crear $RESPALDO_DESTINO/restaurado" >&2
        return 1
    fi

    echo "Restaurando respaldo XFS en $RESPALDO_DESTINO/restaurado..."
    if xfsrestore -F -f "$RESPALDO_DESTINO/srv.xfsdump" "$RESPALDO_DESTINO/restaurado"; then
        echo "Restaurado en: $RESPALDO_DESTINO/restaurado"
    else
        echo "Error: falló la restauración con xfsrestore." >&2
        return 1
    fi
}

# Imprime una linea "dispositivo|tamano|montaje" por cada dispositivo ext4 (USB o disco virtual) que puede recibir el respaldo.
# Omite la raiz, /boot y el disco donde vive el origen, para no guardar el respaldo en el mismo disco que se respalda.
# Args:
#   $1: directorio que se va a respaldar, por ejemplo /srv/tienda.
# Salida:
#   Una linea por dispositivo, ej. "/dev/sdb1|7.5G|-"; el montaje es "-" cuando el dispositivo no esta montado.
respaldo_ext4_listar() {
    local origen="$1" dev montaje origen_dev
    origen_dev=$(findmnt -nro SOURCE --target "$origen" 2>/dev/null)

    # lsblk -nrpo da rutas completas (/dev/sdb1) sin dibujos de arbol; awk deja solo las de tipo ext4.
    while read -r dev; do
        [[ "$dev" == "$origen_dev" ]] && continue
        montaje=$(findmnt -nro TARGET --source "$dev" 2>/dev/null | head -n 1)
        [[ "$montaje" == "/" || "$montaje" == /boot* ]] && continue
        printf '%s|%s|%s\n' "$dev" "$(lsblk -dno SIZE "$dev" | tr -d ' ')" "${montaje:--}"
    done < <(lsblk -nrpo NAME,FSTYPE | awk '$2 == "ext4" {print $1}')
}

# Respalda todo /srv/tienda en un .tar.gz con fecha dentro de un dispositivo ext4 (USB o disco virtual) que elige el usuario.
# Monta el dispositivo si hace falta y lo desmonta al terminar; nunca formatea: si no hay un dispositivo ext4, solo avisa.
# Variables:
#   BASE_SRV: directorio a respaldar (por defecto /srv/tienda).
#   MONTAJE_EXT4: carpeta donde se monta el dispositivo si no estaba montado (por defecto /mnt/respaldo_ext4).
# Retorna:
#   0 si el respaldo quedo guardado y verificado; 1 si falta root, no existe el origen, no hay ext4, la opcion es invalida o falla el montaje o el tar.
respaldo_ext4() {
    local origen="${BASE_SRV:-/srv/tienda}"
    local punto="${MONTAJE_EXT4:-/mnt/respaldo_ext4}"
    local -a disp=()
    local linea sel dev montaje archivo montado_aqui=0 ok=0 i

    if [[ $EUID -ne 0 ]]; then
        echo "Error: se necesita root para montar el dispositivo." >&2
        return 1
    fi

    if [[ ! -d "$origen" ]]; then
        echo "Error: no existe el directorio origen: $origen" >&2
        return 1
    fi

    while IFS= read -r linea; do
        disp+=("$linea")
    done < <(respaldo_ext4_listar "$origen")

    if (( ${#disp[@]} == 0 )); then
        echo "No se encontró ningún dispositivo ext4 (USB o disco virtual)." >&2
        echo "Conecta uno ya formateado en ext4 y revisa con: lsblk -f" >&2
        return 1
    fi

    # Con gum se elige con flechas; sin gum (o sin terminal interactiva) se pide un numero.
    if command -v gum >/dev/null 2>&1 && [[ -t 0 && -t 1 ]]; then
        sel=$(printf '%s\n' "${disp[@]}" | gum choose --header=" Dispositivo ext4 (dispositivo|tamaño|montaje) ") || return 0
    else
        echo "Dispositivos ext4 disponibles:"
        for i in "${!disp[@]}"; do
            IFS='|' read -r dev linea montaje <<< "${disp[$i]}"
            printf '  %d. %s  %s  montado en: %s\n' "$((i + 1))" "$dev" "$linea" "$montaje"
        done
        read -rp "Elige un dispositivo: " i || return 0
        if [[ ! "$i" =~ ^[0-9]+$ ]] || (( i < 1 || i > ${#disp[@]} )); then
            echo "Opcion invalida" >&2
            return 1
        fi
        sel="${disp[$((i - 1))]}"
    fi
    # De "dispositivo|tamano|montaje" solo se usan el dispositivo y el montaje.
    IFS='|' read -r dev _ montaje <<< "$sel"

    # Si el script monta el dispositivo, tambien lo desmonta al final; si ya estaba montado, se deja como estaba.
    if [[ "$montaje" == "-" ]]; then
        if ! mkdir -p "$punto" || ! mount -t ext4 "$dev" "$punto"; then
            echo "Error: no se pudo montar $dev en $punto" >&2
            return 1
        fi
        montaje="$punto"
        montado_aqui=1
    fi

    # Confirma de nuevo que lo montado es ext4 antes de escribir en el.
    if [[ "$(findmnt -nro FSTYPE --mountpoint "$montaje")" != "ext4" ]]; then
        echo "Error: $montaje no es ext4." >&2
    else
        archivo="$montaje/respaldo_tienda/tienda_$(date +%Y-%m-%d_%H%M%S).tar.gz"
        echo "Respaldando $origen en $dev ($montaje)..."
        # -C guarda la ruta como "tienda/..." en vez de "srv/tienda/..."; tar -tzf relee el archivo para confirmar que no quedo corrupto.
        if mkdir -p "$montaje/respaldo_tienda" \
            && tar -czvf "$archivo" -C "$(dirname "$origen")" "$(basename "$origen")" \
            && tar -tzf "$archivo" >/dev/null; then
            sync
            echo "Listo: $archivo ($(du -h "$archivo" | cut -f1))"
            ok=1
        else
            # Borra el archivo a medias para no dejar un respaldo incompleto que parezca bueno.
            rm -f "$archivo"
            echo "Error: falló el respaldo en $dev." >&2
        fi
    fi

    if (( montado_aqui )); then
        umount "$montaje" && echo "$dev desmontado; ya puedes retirarlo."
    fi
    # Se desmonta antes de salir, aun si fallo el respaldo; por eso el resultado se guarda en ok y se devuelve al final.
    (( ok ))
}

 respaldo_menu() {
        local op sel
        local opciones=(
            "1. Respaldo de ventas"
            "2. Cierre mensual"
            "3. Espejo (rsync)"
            "4. Dump"
            "5. Restore"
            "6. Respaldo a USB / disco virtual (ext4)"
            "7. Regresar"
        )

        while true; do
            [[ -t 1 ]] && clear
            if command -v gum >/dev/null 2>&1 && [[ -t 0 && -t 1 ]]; then
                sel=$(gum choose \
                    --cursor="➜ " \
                    --cursor.foreground="212" \
                    --header=" Módulo de Respaldo " \
                    --header.foreground="99" \
                    "${opciones[@]}") || return 0
                op="${sel%%.*}"
            else
                echo "===== RESPALDO ====="
                printf '  %s\n' "${opciones[@]}"
                read -rp "Elige una opcion: " op || return 0
            fi

            case "$op" in
                1) respaldo_gzip ;;
                2) respaldo_bzip2 ;;
                3) respaldo_rsync ;;
                4) respaldo_dump ;;
                5) respaldo_restore ;;
                6) respaldo_ext4 ;;
                7) return 0 ;;
                *) echo "Opcion invalida" ;;
            esac

            if [[ -t 0 && -t 1 ]]; then
                read -rp $'\nPresiona Enter para continuar...' _ || return 0
            fi
        done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    _respaldo_base="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
    [[ -r "$_respaldo_base/config/tienda.conf" ]] && source "$_respaldo_base/config/tienda.conf"
    unset _respaldo_base
    respaldo_menu
fi
