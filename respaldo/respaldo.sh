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

 respaldo_menu() {
        local op sel
        local opciones=(
            "1. Respaldo de ventas"
            "2. Cierre mensual"
            "3. Espejo (rsync)"
            "4. Dump"
            "5. Restore"
            "6. Regresar"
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
                6) return 0 ;;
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
