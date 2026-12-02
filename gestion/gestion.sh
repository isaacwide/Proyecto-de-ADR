#!/usr/bin/env bash
# Módulo 1: Usuarios y Grupos — Valeria

if [[ -z "${GESTION_GRUPOS+x}" ]]; then
    declare -ga GESTION_GRUPOS=(gerencia cajas_pos almacen_inv)
fi

declare -ga GESTION_EMPLEADOS=(soporte_ti subgerente_ops gerente_tienda coord_almacen jefe_cajas cajero_01)

declare -gA GESTION_GRUPO_DE=(
    [soporte_ti]=gerencia
    [subgerente_ops]=gerencia
    [gerente_tienda]=gerencia
    [coord_almacen]=almacen_inv
    [jefe_cajas]=cajas_pos
    [cajero_01]=cajas_pos
)

declare -gA GESTION_PUESTO_DE=(
    [soporte_ti]="Administrador TI (Isaac)"
    [subgerente_ops]="Subgerente Operativo (Karla)"
    [gerente_tienda]="Gerente General (Valeria)"
    [coord_almacen]="Coord. Inventario (Osiris)"
    [jefe_cajas]="Supervisor de Cajas (Stefanny)"
    [cajero_01]="Cajero Principal (Erika)"
)

GESTION_PASS_TEMPORAL="${GESTION_PASS_TEMPORAL:-Tienda2026!}"
GESTION_LOG="${GESTION_LOG:-${LOG_FILE:-/var/log/supermercado_admin.log}}"

gestion_ok()    { printf '\e[32m[OK]\e[0m %s\n' "$*"; }
gestion_error() { printf '\e[31m[ERROR]\e[0m %s\n' "$*" >&2; }
gestion_info()  { printf '\e[36m[INFO]\e[0m %s\n' "$*"; }
gestion_aviso() { printf '\e[33m[AVISO]\e[0m %s\n' "$*"; }

gestion_log() {
    printf '%s [gestion] %s\n' "$(date '+%F %T')" "$*" >> "$GESTION_LOG" 2>/dev/null
}

gestion_pausa() { read -rp $'\nPresiona Enter para continuar...' _; }

gestion_hay_gum() { command -v gum >/dev/null 2>&1; }

gestion_leer() {
    local resp
    if gestion_hay_gum; then
        resp=$(gum input --prompt "$1: " --placeholder "escribe aquí" --width 60) || resp=""
        echo "  $1: $resp" >&2
    else
        read -rp "$1: " resp
    fi
    printf '%s' "$resp"
}

gestion_confirmar() {
    if gestion_hay_gum; then
        gum confirm --affirmative "Sí" --negative "No" "$1"
        return
    fi
    local resp
    read -rp "$1 (s/N): " resp
    [[ "$resp" =~ ^[sS]$ ]]
}

gestion_elegir_grupo() {
    local g
    if gestion_hay_gum; then
        g=$(gum choose --cursor.foreground="212" --header.foreground="99" \
            --header " Grupo del usuario " "${GESTION_GRUPOS[@]}") || g=""
    else
        echo "Grupos departamentales: ${GESTION_GRUPOS[*]}" >&2
        read -rp "Grupo del usuario: " g
    fi
    printf '%s' "$g"
}

gestion_requiere_root() {
    if [[ $EUID -ne 0 ]]; then
        gestion_error "Este módulo necesita root. Ejecuta con sudo."
        return 1
    fi
}

gestion_nombre_valido() {
    [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]
}

gestion_usuario_existe() { getent passwd "$1" >/dev/null; }
gestion_grupo_existe()   { getent group  "$1" >/dev/null; }

gestion_usuario_protegido() {
    local uid
    uid=$(id -u "$1" 2>/dev/null) || return 1
    [[ "$1" == "root" || $uid -lt 1000 ]]
}

gestion_grupo_protegido() {
    local gid
    gid=$(getent group "$1" | cut -d: -f3)
    [[ -z "$gid" || "$1" == "root" || $gid -lt 1000 ]]
}

gestion_alta_grupo() {
    local grupo="$1"
    [[ -z "$grupo" ]] && grupo=$(gestion_leer "Nombre del grupo nuevo")

    if ! gestion_nombre_valido "$grupo"; then
        gestion_error "Nombre inválido: '$grupo' (usa minúsculas, números, _ o -)."
        return 1
    fi
    if gestion_grupo_existe "$grupo"; then
        gestion_aviso "El grupo '$grupo' ya existe."
        return 0
    fi

    if groupadd "$grupo"; then
        gestion_ok "Grupo '$grupo' creado."
        gestion_log "groupadd $grupo"
    else
        gestion_error "No se pudo crear el grupo '$grupo'."
        return 1
    fi
}

gestion_baja_grupo() {
    local grupo="$1"
    [[ -z "$grupo" ]] && grupo=$(gestion_leer "Grupo a eliminar")

    if ! gestion_grupo_existe "$grupo"; then
        gestion_error "El grupo '$grupo' no existe."
        return 1
    fi
    if gestion_grupo_protegido "$grupo"; then
        gestion_error "'$grupo' es un grupo del sistema. No se borra."
        return 1
    fi

    local gid principales
    gid=$(getent group "$grupo" | cut -d: -f3)
    principales=$(getent passwd | awk -F: -v g="$gid" '$4==g {print $1}' | tr '\n' ' ')
    if [[ -n "$principales" ]]; then
        gestion_error "'$grupo' es el grupo principal de: $principales"
        gestion_info "Da de baja o cambia de grupo a esos usuarios primero."
        return 1
    fi

    gestion_confirmar "¿Eliminar el grupo '$grupo'?" || { gestion_info "Cancelado."; return 0; }

    if groupdel "$grupo"; then
        gestion_ok "Grupo '$grupo' eliminado."
        gestion_log "groupdel $grupo"
    else
        gestion_error "No se pudo eliminar '$grupo'."
        return 1
    fi
}

gestion_consulta_grupo() {
    local grupo="$1"
    [[ -z "$grupo" ]] && grupo=$(gestion_leer "Grupo a consultar")

    if ! gestion_grupo_existe "$grupo"; then
        gestion_error "El grupo '$grupo' no existe."
        return 1
    fi

    local gid
    gid=$(getent group "$grupo" | cut -d: -f3)

    echo
    gestion_info "Línea en /etc/group:"
    grep "^${grupo}:" /etc/group

    echo
    gestion_info "Usuarios con '$grupo' como grupo principal:"
    getent passwd | awk -F: -v g="$gid" '$4==g {print "  - " $1}'

    echo
    gestion_info "Miembros secundarios:"
    local sec
    sec=$(getent group "$grupo" | cut -d: -f4)
    if [[ -n "$sec" ]]; then
        tr ',' '\n' <<< "$sec" | sed 's/^/  - /'
    else
        echo "  (ninguno)"
    fi
}



#ahora si mostramos bien los grupos 
gestion_listar_grupos() {
    echo
    printf '%-20s %-8s %s\n' "GRUPO" "GID" "MIEMBROS (PRINC. / SEC.)"
    printf '%-20s %-8s %s\n' "-----" "---" "------------------------"
    local grp gid sec princ todos
    while IFS=: read -r grp _ gid sec; do
        if [[ $gid -ge 1000 && "$grp" != "nobody" ]]; then
            princ=$(getent passwd | awk -F: -v g="$gid" '$4==g {print $1}' | paste -sd, -)
            todos="${princ}${princ:+${sec:+,}}${sec}"
            printf '%-20s %-8s %s\n' "$grp" "$gid" "${todos:--}"
        fi
    done < <(getent group)
}

gestion_alta_usuario() {
    local usuario="$1" grupo="$2"
    [[ -z "$usuario" ]] && usuario=$(gestion_leer "Nombre del usuario nuevo")

    if ! gestion_nombre_valido "$usuario"; then
        gestion_error "Nombre inválido: '$usuario'."
        return 1
    fi
    if gestion_usuario_existe "$usuario"; then
        gestion_aviso "El usuario '$usuario' ya existe."
        return 0
    fi

    [[ -z "$grupo" ]] && grupo=$(gestion_elegir_grupo)
    if ! gestion_grupo_existe "$grupo"; then
        gestion_error "El grupo '$grupo' no existe. Créalo primero."
        return 1
    fi

    if useradd -m -g "$grupo" -s /bin/bash "$usuario"; then
        gestion_ok "Usuario '$usuario' creado en '$grupo' (home: /home/$usuario)."
        gestion_log "useradd -m -g $grupo $usuario"
    else
        gestion_error "No se pudo crear '$usuario'."
        return 1
    fi

    gestion_info "Asigna la contraseña de '$usuario':"
    if passwd "$usuario"; then
        gestion_log "passwd $usuario"
    else
        gestion_aviso "No se asignó contraseña. Hazlo después con: passwd $usuario"
    fi
}

gestion_baja_usuario() {
    local usuario="$1"
    [[ -z "$usuario" ]] && usuario=$(gestion_leer "Usuario a eliminar")

    if ! gestion_usuario_existe "$usuario"; then
        gestion_error "El usuario '$usuario' no existe."
        return 1
    fi
    if gestion_usuario_protegido "$usuario"; then
        gestion_error "'$usuario' es una cuenta del sistema. No se borra."
        return 1
    fi
    if [[ "$usuario" == "${SUDO_USER:-}" ]]; then
        gestion_error "No puedes borrar la cuenta con la que iniciaste sesión."
        return 1
    fi

    gestion_confirmar "¿Eliminar a '$usuario' y su carpeta /home/$usuario?" \
        || { gestion_info "Cancelado."; return 0; }

    if userdel -r "$usuario" 2>/dev/null; then
        gestion_ok "Usuario '$usuario' eliminado."
        gestion_log "userdel -r $usuario"
    else
        gestion_error "No se pudo eliminar '$usuario' (¿tiene sesión abierta?)."
        return 1
    fi
}

gestion_consulta_usuario() {
    local usuario="$1"
    [[ -z "$usuario" ]] && usuario=$(gestion_leer "Usuario a consultar")

    if ! gestion_usuario_existe "$usuario"; then
        gestion_error "El usuario '$usuario' no existe."
        return 1
    fi

    echo
    gestion_info "Identidad y grupos (id):"
    id "$usuario"

    echo
    gestion_info "Último acceso:"
    if command -v lastlog >/dev/null 2>&1; then
        lastlog -u "$usuario"
    elif command -v lastlog2 >/dev/null 2>&1; then
        lastlog2 -u "$usuario"
    else
        last -n 5 "$usuario" 2>/dev/null || echo "  (sin registro)"
    fi

    if [[ -n "${GESTION_PUESTO_DE[$usuario]:-}" ]]; then
        echo
        gestion_info "Puesto en tienda: ${GESTION_PUESTO_DE[$usuario]}"
    fi
}

#cambio ahora se se listan los usuarios 

gestion_listar_usuarios_sistema() {
    echo
    printf '%-16s %-8s %-15s %s\n' "USUARIO" "UID" "GRUPO_PRINC" "PUESTO / DESCRIPCIÓN"
    printf '%-16s %-8s %-15s %s\n' "-------" "---" "-----------" "--------------------"
    local u uid gid grp puesto
    while IFS=: read -r u _ uid gid _ _ _; do
        if [[ $uid -ge 1000 && "$u" != "nobody" ]]; then
            grp=$(getent group "$gid" | cut -d: -f1)
            puesto="${GESTION_PUESTO_DE[$u]:-Usuario personalizado}"
            printf '%-16s %-8s %-15s %s\n' "$u" "$uid" "${grp:-$gid}" "$puesto"
        fi
    done < <(getent passwd)
}

#vamos a gestionar los procesos que tiene el usuario 
gestion_procesos_usuario(){
    local usuario="$1"
    [[ -z "$usuario" ]] && usuario=$(gestion_leer "Usuario a consultar")

    if ! gestion_usuario_existe "$usuario"; then
        gestion_error "El usuario '$usuario' no existe."
        return 1
    fi


    # imprimimpos los procesos activos del usuario
    echo
    gestion_info "Procesos activos de '$usuario':"
    ps -u "$usuario" -o pid,ppid,cmd --sort=pid


}

gestion_procesos_sistema() {
    echo
    gestion_info "Procesos activos del sistema:"
    ps -e -o user,pid,ppid,cmd --sort=user,pid
}

gestion_cargar_plantilla() {
    gestion_info "Creando grupos departamentales..."
    local g u
    for g in "${GESTION_GRUPOS[@]}"; do
        gestion_alta_grupo "$g"
    done

    echo
    gestion_info "Creando empleados (contraseña temporal: $GESTION_PASS_TEMPORAL)..."
    for u in "${GESTION_EMPLEADOS[@]}"; do
        if gestion_usuario_existe "$u"; then
            gestion_aviso "'$u' ya existe."
            continue
        fi
        if useradd -m -g "${GESTION_GRUPO_DE[$u]}" -s /bin/bash "$u"; then
            echo "$u:$GESTION_PASS_TEMPORAL" | chpasswd
            chage -d 0 "$u"
            gestion_ok "$u -> ${GESTION_GRUPO_DE[$u]}"
            gestion_log "useradd -m -g ${GESTION_GRUPO_DE[$u]} $u (plantilla)"
        else
            gestion_error "No se pudo crear '$u'."
        fi
    done

    local admin
    for admin in wheel sudo; do
        if gestion_grupo_existe "$admin" && gestion_usuario_existe soporte_ti; then
            usermod -aG "$admin" soporte_ti && gestion_ok "soporte_ti agregado a '$admin'."
            break
        fi
    done
}

gestion_borrar_plantilla() {
    gestion_aviso "Esto borra los 6 empleados y los 3 grupos de la tienda."
    gestion_confirmar "¿Continuar?" || { gestion_info "Cancelado."; return 0; }

    local u g
    for u in "${GESTION_EMPLEADOS[@]}"; do
        if gestion_usuario_existe "$u"; then
            userdel -r "$u" 2>/dev/null && gestion_ok "Usuario '$u' eliminado."
            gestion_log "userdel -r $u (plantilla)"
        fi
    done
    for g in "${GESTION_GRUPOS[@]}"; do
        if gestion_grupo_existe "$g"; then
            groupdel "$g" && gestion_ok "Grupo '$g' eliminado."
            gestion_log "groupdel $g (plantilla)"
        fi
    done
}

gestion_menu() {
    gestion_requiere_root || return 1

    local opcion sel
    local opciones=(
        "1) Alta de usuario"
        "2) Baja de usuario"
        "3) Consultar usuario"
        "4) Ver empleados"
        "5) Alta de grupo"
        "6) Baja de grupo"
        "7) Consultar grupo"
        "8) Listar grupos "
        "9) Cargar plantilla (demo)"
        "10) Borrar plantilla (demo)"
        "11) Ver procesos de usuario"
        "12) Ver procesos del sistema"
        "0) Regresar"
    )
    while true; do
        clear 2>/dev/null
        if gestion_hay_gum; then
            sel=$(gum choose --cursor="➜ " --cursor.foreground="212" --header.foreground="99" \
                --header " Módulo 1: Usuarios y Grupos " "${opciones[@]}") || sel="0)"
            opcion="${sel%%)*}"
        else
            echo "===== MÓDULO 1: USUARIOS Y GRUPOS ====="
            printf '  %s\n' "${opciones[@]}"
            read -rp "Elige una opción: " opcion
        fi

        case "$opcion" in
            1)  gestion_alta_usuario ;;
            2)  gestion_baja_usuario ;;
            3)  gestion_consulta_usuario ;;
            4)  gestion_listar_usuarios_sistema ;;
            5)  gestion_alta_grupo ;;
            6)  gestion_baja_grupo ;;
            7)  gestion_consulta_grupo ;;
            8)  gestion_listar_grupos ;;
            9)  gestion_cargar_plantilla ;;
            10) gestion_borrar_plantilla ;;
            11) gestion_procesos_usuario ;;
            12) gestion_procesos_sistema ;;
            0)  return 0 ;;
            *)  gestion_error "Opción no válida." ;;
        esac
        gestion_pausa
    done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    gestion_menu
fi
