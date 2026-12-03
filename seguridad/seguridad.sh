#!/usr/bin/env bash
gestion_error() { printf '\e[31m[ERROR]\e[0m %s\n' "$*" >&2; }


seguridad_menu() {
    local opcion

     while true; do
        [[ -t 1 ]] && clear
        if command -v gum >/dev/null 2>&1 && [[ -t 0 && -t 1 ]]; then
            opcion=$(gum choose \
                --cursor="➜ " \
                --cursor.foreground="212" \
                --header=" Seleciona una opcion  " \
                --header.foreground="99" \
                "1. seguridad_cacti " \
                "2. seguridad_nagios" \
                "3. seguridad_captura" \
                "4. seguridad_nmap" \
                "5. Salir") || return 0
            opcion="${opcion%%.*}"
        else
            printf '\n1. seguridad_cacti\n2. seguridad_nagios\n3. seguridad_captura\n4. seguridad_nmap\n5. Salir\n'
            read -r -p "Seleccione una opción: " opcion || return 0
        fi

        case "$opcion" in
            1) seguridad_cacti ;;
            2) seguridad_nagios ;;
            3) seguridad_captura ;;
            4) seguridad_nmap ;;
            5) return 0 ;;
            *) gestion_error "Opción inválida." ;;
        esac

        if [[ -t 0 && -t 1 ]]; then
            read -r -p "Presiona Enter para continuar..." || return 0
        fi
    done
}

# Abre una URL solo con el navegador predeterminado del escritorio.
seguridad_abrir_navegador() {
    local url="$1"

    if ! command -v xdg-open >/dev/null 2>&1; then
        echo "No se encontró xdg-open para usar el navegador predeterminado; abre manualmente: $url"
        return 1
    fi

    echo "Abra el siguiente enlace con Ctrl + clic en su navegador predeterminado:"
    echo "  $url"
  
}

seguridad_cacti() {
    seguridad_abrir_navegador "http://192.168.122.117/cacti/"
}

seguridad_nagios() {
    seguridad_abrir_navegador "http://192.168.122.117/nagios/"
}

seguridad_captura() {
    local archivo filtro
    local -a argumentos

    if ! command -v tshark >/dev/null 2>&1; then
        echo "tshark no está instalado o no está disponible en PATH."
        return 1
    fi

    if [[ -z "$INTERFAZ_RED" || -z "$DIR_BACKUP" ]]; then
        echo "Falta configurar INTERFAZ_RED o DIR_BACKUP."
        return 1
    fi

    # -D lista interfaces sin iniciar una captura.
    echo "Interfaces disponibles:"
    if ! tshark -D; then
        echo "No se pudieron consultar las interfaces. Revisa los permisos de captura."
        return 1
    fi

    echo "Interfaz configurada: $INTERFAZ_RED"
    read -r -p "Filtro de captura (ejemplo: tcp; Enter para todo): " filtro || return 0

    if ! mkdir -p -- "$DIR_BACKUP"; then
        echo "No se pudo crear la carpeta de capturas: $DIR_BACKUP"
        return 1
    fi

    # Un nombre único evita sobrescribir capturas anteriores.
    if ! archivo=$(mktemp --suffix=.pcap "$DIR_BACKUP/captura_pos_XXXXXXXX"); then
        echo "No se pudo crear el archivo de captura. Revisa los permisos de $DIR_BACKUP."
        return 1
    fi

    argumentos=(-i "$INTERFAZ_RED" -a duration:30 -F pcap -w "$archivo")
    if [[ -n "$filtro" ]]; then
        argumentos+=(-f "$filtro")
    fi

    echo "Capturando durante 30 segundos en $INTERFAZ_RED..."
    if tshark "${argumentos[@]}"; then
        echo "Captura guardada en: $archivo"
    else
        echo "La captura falló. Revisa la interfaz, el filtro y los permisos de captura."
        echo "Puede haber quedado un archivo vacío o parcial en: $archivo"
        return 1
    fi
}

# Valida una sola dirección IPv4, sin rangos ni opciones adicionales.
seguridad_ipv4_valida() {
    local parte
    [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for parte in "${BASH_REMATCH[@]:1}"; do
        (( 10#$parte <= 255 )) || return 1
    done
}

seguridad_nmap() {
    local opcion destino prefijo

    if ! command -v nmap >/dev/null 2>&1; then
        echo "Nmap no está instalado o no está disponible en PATH."
        return 1
    fi

    echo "=== Diagnóstico con Nmap ==="
    echo "1. Buscar equipos en la subred de la tienda"
    echo "2. Revisar puertos y servicios de un equipo"
    echo "3. Volver"
    read -r -p "Seleccione una opción: " opcion || return 0

    case "$opcion" in
        1)
            if [[ -z "$SUBRED_TIENDA" ]]; then
                echo "Falta configurar SUBRED_TIENDA."
                return 1
            fi

            prefijo="${SUBRED_TIENDA##*/}"
            if [[ "$SUBRED_TIENDA" != */* || ! "$prefijo" =~ ^[0-9]{1,2}$ ]] ||
                ! seguridad_ipv4_valida "${SUBRED_TIENDA%/*}"; then
                echo "SUBRED_TIENDA debe ser una subred IPv4, por ejemplo 192.168.10.0/24."
                return 1
            fi
            if (( 10#$prefijo > 32 )); then
                echo "El prefijo de la subred debe estar entre 0 y 32."
                return 1
            fi

            echo "Buscando equipos en la red del laboratorio: $SUBRED_TIENDA"
            if ! nmap -sn "$SUBRED_TIENDA"; then
                echo "La búsqueda falló. Revisa la conexión y el mensaje de Nmap."
                return 1
            fi
            echo "Compara los equipos encontrados con el inventario de equipos autorizados."
            ;;
        2)
            read -r -p "IPv4 del equipo autorizado del laboratorio (Enter para volver): " destino || return 0
            [[ -z "$destino" ]] && return 0
            if ! seguridad_ipv4_valida "$destino"; then
                echo "Introduce una sola IPv4 válida, sin rangos ni subredes."
                return 1
            fi

            echo "Revisando puertos y versiones de servicios en $destino..."
            if ! nmap -sV "$destino"; then
                echo "El escaneo falló. Revisa la conexión y el mensaje de Nmap."
                return 1
            fi
            ;;
        3) return 0 ;;
        *) echo "Opción inválida"; return 1 ;;
    esac
}

# Permite ejecutar el módulo solo; al usar source únicamente define funciones.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    seguridad_base=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd) || exit 1
    if [[ ! -r "$seguridad_base/config/tienda.conf" ]]; then
        echo "No se encontró la configuración: $seguridad_base/config/tienda.conf"
        exit 1
    fi
    source "$seguridad_base/config/tienda.conf" || exit 1
    unset seguridad_base
    seguridad_menu
fi
