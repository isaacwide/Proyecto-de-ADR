#!/bin/bash
# =====================================================================
#  tareas/tareas.sh  -  MÓDULO 2: AUTOMATIZACIÓN DE TAREAS (cron y at)
#
#  Uso:
#    - Desde main.sh:   source "$BASE_DIR/tareas/tareas.sh"  y luego  tareas_menu
#    - Solo (pruebas):  sudo bash tareas/tareas.sh
#
#  Usa gum para los menús si está instalado; si no, usa menús normales.
#  Todas las funciones empiezan con "tareas_" para no chocar con los
#  módulos de los demás integrantes.
# =====================================================================

# ---------------------------------------------------------------------
# Configuración del módulo (toma BASE_SRV de config/tienda.conf)
# ---------------------------------------------------------------------
tareas_init() {
    TIENDA_DIR="${BASE_SRV:-/srv/tienda}"
    TAREAS_LOG="$TIENDA_DIR/logs/tareas.log"
}

# ---------------------------------------------------------------------
# Mensajes con color
# ---------------------------------------------------------------------
tareas_ok()     { echo -e "\e[32m[OK]\e[0m $*"; }
tareas_error()  { echo -e "\e[31m[ERROR]\e[0m $*"; }
tareas_info()   { echo -e "\e[36m[INFO]\e[0m $*"; }
tareas_titulo() { echo -e "\e[1;35m$*\e[0m"; }
tareas_pausa()  { echo; read -rp "Presiona ENTER para continuar..." _; }

# ---------------------------------------------------------------------
# Interfaz: gum si está instalado, menús normales si no
# ---------------------------------------------------------------------
tareas_hay_gum() { command -v gum >/dev/null 2>&1; }

# Muestra un menú y deja el número elegido en TAREAS_OP
# Uso: tareas_elegir "Título" "1) Opción" "2) Opción" ... "0) Regresar"
tareas_elegir() {
    local titulo="$1" sel
    shift
    if tareas_hay_gum; then
        sel="$(gum choose --cursor.foreground="212" --header.foreground="99" \
                          --header " $titulo " "$@")" || sel=""
        if [[ -n "$sel" ]]; then
            TAREAS_OP="${sel%%)*}"
        else
            TAREAS_OP="0"            # Esc = regresar
        fi
    else
        tareas_titulo "=========== $titulo ==========="
        printf '  %s\n' "$@"
        read -rp "Elige una opción: " TAREAS_OP
    fi
}

# Pide un dato y lo deja en TAREAS_RESP (ENTER = valor sugerido)
# Uso: tareas_leer "Texto" "valor sugerido"
tareas_leer() {
    local texto="$1" sugerido="$2"
    if tareas_hay_gum; then
        TAREAS_RESP="$(gum input --prompt "$texto: " --width 90 \
                         --placeholder "${sugerido:-escribe aquí}")" || TAREAS_RESP=""
        TAREAS_RESP="${TAREAS_RESP:-$sugerido}"
        echo "  $texto: $TAREAS_RESP"      # deja visible lo que se capturó
    else
        if [[ -n "$sugerido" ]]; then
            read -rp "  $texto [$sugerido]: " TAREAS_RESP
        else
            read -rp "  $texto: " TAREAS_RESP
        fi
        TAREAS_RESP="${TAREAS_RESP:-$sugerido}"
    fi
}

# Pregunta sí/no  -> regresa 0 si la respuesta es sí
tareas_confirmar() {
    local r
    if tareas_hay_gum; then
        gum confirm --affirmative "Sí" --negative "No" "$1"
        return
    fi
    read -rp "$1 (s/n): " r
    [[ "$r" =~ ^[sS]$ ]]
}

# Guarda en la bitácora lo que hace el menú
tareas_log() {
    mkdir -p "$(dirname "$TAREAS_LOG")"
    echo "$(date '+%F %T') | menu | $*" >> "$TAREAS_LOG"
    # También en el log general del proyecto (LOG_FILE de tienda.conf)
    if [[ -n "$LOG_FILE" ]]; then
        echo "$(date '+%F %T') | TAREAS | $*" >> "$LOG_FILE" 2>/dev/null
    fi
    return 0
}

# ---------------------------------------------------------------------
# Verifica que cron y at estén instalados y que sus servicios corran
# ---------------------------------------------------------------------
tareas_verificar_servicios() {
    local faltan="" svc

    command -v crontab >/dev/null 2>&1 || faltan+=" cronie"
    command -v at      >/dev/null 2>&1 || faltan+=" at"

    if [[ -n "$faltan" ]]; then
        tareas_error "Faltan paquetes:$faltan"
        if tareas_confirmar "¿Instalarlos ahora con dnf?"; then
            dnf install -y $faltan || { tareas_error "No se pudo instalar."; return 1; }
        else
            tareas_info "Instálalos manualmente con:  dnf install -y$faltan"
            return 1
        fi
    fi

    for svc in crond atd; do
        if ! systemctl is-active --quiet "$svc"; then
            tareas_info "El servicio $svc está detenido. Iniciándolo..."
            if systemctl enable --now "$svc" >/dev/null 2>&1; then
                tareas_ok "$svc activo."
            else
                tareas_error "No se pudo iniciar $svc."
                return 1
            fi
        fi
    done
    return 0
}

# ---------------------------------------------------------------------
# Crea las carpetas y los scripts de ejemplo de la tienda (si no existen)
# ---------------------------------------------------------------------
tareas_preparar_scripts() {
    mkdir -p "$TIENDA_DIR"/{ventas,inventario,logs}

    # --- Ejemplo cron 1: corte de caja diario ---
    if [[ ! -f "$TIENDA_DIR/corte.sh" ]]; then
        {
            echo '#!/bin/bash'
            echo "TIENDA=\"$TIENDA_DIR\""
            cat <<'EOF'
# Corte de caja diario (lo ejecuta cron)
ARCHIVO="$TIENDA/ventas/corte_$(date +%F).txt"
{
    echo "===== CORTE DE CAJA - $(date '+%F %T') ====="
    echo "Archivos de ventas registrados: $(find "$TIENDA/ventas" -maxdepth 1 -type f ! -name 'corte_*' | wc -l)"
    echo "Espacio usado por ventas: $(du -sh "$TIENDA/ventas" | cut -f1)"
} > "$ARCHIVO"
echo "$(date '+%F %T') | corte.sh | Corte de caja generado en $ARCHIVO" >> "$TIENDA/logs/tareas.log"
EOF
        } > "$TIENDA_DIR/corte.sh"
    fi

    # --- Ejemplo cron 2: reporte semanal de inventario ---
    if [[ ! -f "$TIENDA_DIR/reporte_inventario.sh" ]]; then
        {
            echo '#!/bin/bash'
            echo "TIENDA=\"$TIENDA_DIR\""
            cat <<'EOF'
# Reporte semanal de inventario (lo ejecuta cron)
ARCHIVO="$TIENDA/inventario/reporte_$(date +%F).txt"
{
    echo "===== REPORTE DE INVENTARIO - $(date '+%F %T') ====="
    echo "Archivos de inventario: $(find "$TIENDA/inventario" -maxdepth 1 -type f ! -name 'reporte_*' | wc -l)"
    echo "Espacio usado: $(du -sh "$TIENDA/inventario" | cut -f1)"
    echo "Últimos archivos modificados:"
    ls -lt "$TIENDA/inventario" | head -n 6
} > "$ARCHIVO"
echo "$(date '+%F %T') | reporte_inventario.sh | Reporte generado en $ARCHIVO" >> "$TIENDA/logs/tareas.log"
EOF
        } > "$TIENDA_DIR/reporte_inventario.sh"
    fi

    # --- Ejemplo at 1: cambio de precios nocturno ---
    if [[ ! -f "$TIENDA_DIR/precios.sh" ]]; then
        {
            echo '#!/bin/bash'
            echo "TIENDA=\"$TIENDA_DIR\""
            cat <<'EOF'
# Cambio de precios nocturno (lo ejecuta at una sola vez)
echo "$(date '+%F %T') - Lista de precios actualizada en todas las cajas" >> "$TIENDA/inventario/precios.log"
echo "$(date '+%F %T') | precios.sh | Cambio de precios aplicado" >> "$TIENDA/logs/tareas.log"
EOF
        } > "$TIENDA_DIR/precios.sh"
    fi

    # --- Ejemplo at 2: activar una promoción ---
    if [[ ! -f "$TIENDA_DIR/promocion.sh" ]]; then
        {
            echo '#!/bin/bash'
            echo "TIENDA=\"$TIENDA_DIR\""
            cat <<'EOF'
# Activación de promoción (lo ejecuta at una sola vez)
echo "$(date '+%F %T') - Promoción activada en cajas POS" >> "$TIENDA/ventas/promociones.log"
echo "$(date '+%F %T') | promocion.sh | Promoción activada" >> "$TIENDA/logs/tareas.log"
EOF
        } > "$TIENDA_DIR/promocion.sh"
    fi

    chmod 750 "$TIENDA_DIR"/{corte,reporte_inventario,precios,promocion}.sh
}

# =====================================================================
#                              C R O N
# =====================================================================

# Valida un campo de cron: *, 5, 1-5, 1,15, */10, 0-30/5 ... dentro de rango
tareas_campo_valido() {            # $1 = valor  $2 = mínimo  $3 = máximo
    local v="$1" min="$2" max="$3" item rango paso a b
    local re='^(\*|[0-9]+(-[0-9]+)?)(/[0-9]+)?$'
    local -a partes

    [[ -n "$v" && "$v" != ,* && "$v" != *, ]] || return 1
    IFS=',' read -ra partes <<< "$v"     # separa por comas (sin expandir el *)
    for item in "${partes[@]}"; do
        [[ "$item" =~ $re ]] || return 1
        rango="${BASH_REMATCH[1]}"
        paso="${BASH_REMATCH[3]#/}"
        if [[ -n "$paso" ]] && (( 10#$paso < 1 )); then return 1; fi
        if [[ "$rango" != "*" ]]; then
            a="${rango%-*}"; b="${rango#*-}"
            (( 10#$a >= min && 10#$b <= max && 10#$a <= 10#$b )) || return 1
        fi
    done
    return 0
}

tareas_leer_campo() {              # $1 etiqueta $2 sugerido $3 min $4 max -> TAREAS_CAMPO
    while true; do
        tareas_leer "$1 ($3-$4)" "$2"
        if tareas_campo_valido "$TAREAS_RESP" "$3" "$4"; then
            TAREAS_CAMPO="$TAREAS_RESP"
            return 0
        fi
        tareas_error "Valor inválido. Usa un número entre $3 y $4, * , rango (1-5), lista (1,15) o paso (*/5)."
    done
}

# Pregunta la fecha/hora en formato cron -> TAREAS_HORARIO
tareas_pedir_horario_cron() {      # $1..$5 = valores sugeridos
    local m h dm mes ds
    echo
    tareas_info "Indica CUÁNDO se ejecutará (ENTER = valor sugerido, * = todos)"
    tareas_leer_campo "Minuto"               "${1:-0}" 0 59; m="$TAREAS_CAMPO"
    tareas_leer_campo "Hora"                 "${2:-*}" 0 23; h="$TAREAS_CAMPO"
    tareas_leer_campo "Día del mes"          "${3:-*}" 1 31; dm="$TAREAS_CAMPO"
    tareas_leer_campo "Mes"                  "${4:-*}" 1 12; mes="$TAREAS_CAMPO"
    tareas_leer_campo "Día semana 0=domingo" "${5:-*}" 0 7;  ds="$TAREAS_CAMPO"
    TAREAS_HORARIO="$m $h $dm $mes $ds"
}

# Agrega una línea al crontab de root (sin duplicar)
tareas_cron_agregar() {            # $1 = línea completa
    local linea="$1"
    echo
    echo "  Línea que se agregará al crontab:"
    echo -e "  \e[1m$linea\e[0m"
    tareas_confirmar "¿Programar esta tarea?" || { tareas_info "Cancelado."; return 0; }

    if crontab -l 2>/dev/null | grep -Fqx -- "$linea"; then
        tareas_info "Esa tarea ya estaba programada."
        return 0
    fi
    if ( crontab -l 2>/dev/null; echo "$linea" ) | crontab -; then
        tareas_ok "Tarea programada en cron."
        tareas_log "CRON agregada: $linea"
    else
        tareas_error "cron rechazó la línea. Revisa el horario o el comando."
    fi
    return 0
}

tareas_cron_listar() {
    local f
    tareas_titulo "--- Tareas cron de root (crontab -l) ---"
    crontab -l 2>/dev/null | grep -v '^[[:space:]]*$' || echo "  (root no tiene tareas programadas)"

    # Tareas cron de otros usuarios (empleados de la tienda)
    for f in /var/spool/cron/*; do
        [[ -f "$f" && "$(basename "$f")" != "root" ]] || continue
        echo
        tareas_titulo "--- Tareas cron del usuario $(basename "$f") ---"
        grep -v '^[[:space:]]*$' "$f"
    done
    return 0
}

tareas_cron_ejemplo_corte() {
    tareas_titulo "Ejemplo 1: Corte de caja diario"
    echo "  Genera el archivo de corte en $TIENDA_DIR/ventas/"
    echo "  Horario sugerido: todos los días a las 23:30"
    tareas_pedir_horario_cron 30 23 '*' '*' '*'
    tareas_cron_agregar "$TAREAS_HORARIO $TIENDA_DIR/corte.sh"
}

tareas_cron_ejemplo_inventario() {
    tareas_titulo "Ejemplo 2: Reporte semanal de inventario"
    echo "  Genera el reporte en $TIENDA_DIR/inventario/"
    echo "  Horario sugerido: cada lunes a las 07:00"
    tareas_pedir_horario_cron 0 7 '*' '*' 1
    tareas_cron_agregar "$TAREAS_HORARIO $TIENDA_DIR/reporte_inventario.sh"
}

tareas_cron_personalizada() {
    local cmd
    tareas_titulo "Programar tarea personalizada (cron)"
    tareas_info "Escribe el comando con rutas completas. Ej: /usr/bin/df -h >> $TIENDA_DIR/logs/disco.log"
    tareas_leer "Comando a ejecutar" ""
    cmd="$TAREAS_RESP"
    [[ -n "$cmd" ]] || { tareas_error "No escribiste ningún comando."; return 0; }
    cmd="${cmd//%/\\%}"            # En cron el % es especial: se escapa solo
    tareas_pedir_horario_cron 0 '*' '*' '*' '*'
    tareas_cron_agregar "$TAREAS_HORARIO $cmd"
}

tareas_cron_eliminar() {
    local -a todas=() idx=() opciones=()
    local i n re_vacia='^[[:space:]]*(#|$)'

    mapfile -t todas < <(crontab -l 2>/dev/null)
    for i in "${!todas[@]}"; do
        [[ "${todas[i]}" =~ $re_vacia ]] && continue
        idx+=("$i")
        opciones+=("${#idx[@]}) ${todas[i]}")
    done
    (( ${#idx[@]} )) || { tareas_info "No hay tareas para eliminar."; return 0; }

    tareas_elegir "Elige la tarea cron a eliminar" "${opciones[@]}" "0) Cancelar"
    n="$TAREAS_OP"
    [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#idx[@]} )) || { tareas_info "Cancelado."; return 0; }

    i="${idx[n-1]}"
    tareas_confirmar "¿Eliminar: ${todas[i]}?" || { tareas_info "Cancelado."; return 0; }
    tareas_log "CRON eliminada: ${todas[i]}"
    unset 'todas[i]'

    if (( ${#todas[@]} )); then
        printf '%s\n' "${todas[@]}" | crontab -
    else
        crontab -r
    fi
    tareas_ok "Tarea eliminada."
}

tareas_menu_cron() {
    while true; do
        clear
        tareas_elegir "AUTOMATIZACIÓN CON CRON (tareas repetitivas)" \
            "1) Listar tareas programadas" \
            "2) Ejemplo 1: Corte de caja diario (sugerido 23:30 diario)" \
            "3) Ejemplo 2: Reporte de inventario (sugerido lunes 07:00)" \
            "4) Programar tarea personalizada" \
            "5) Eliminar una tarea" \
            "6) Ver bitácora de ejecución" \
            "0) Regresar"
        echo
        case "$TAREAS_OP" in
            1) tareas_cron_listar ;;
            2) tareas_cron_ejemplo_corte ;;
            3) tareas_cron_ejemplo_inventario ;;
            4) tareas_cron_personalizada ;;
            5) tareas_cron_eliminar ;;
            6) tareas_ver_bitacora ;;
            0) return 0 ;;
            *) tareas_error "Opción no válida." ;;
        esac
        tareas_pausa
    done
}

# =====================================================================
#                               A T
# =====================================================================

# Pregunta fecha y hora para at -> TAREAS_AT_ARGS (argumentos para at)
tareas_pedir_fecha_at() {          # $1 = hora sugerida HH:MM
    local hora fecha sug_fecha momento
    local re_hora='^([01]?[0-9]|2[0-3]):[0-5][0-9]$'
    local re_fecha='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'

    echo
    tareas_info "Indica CUÁNDO se ejecutará (escribe 'prueba' en la hora para que corra en 1 minuto)"

    while true; do
        tareas_leer "Hora HH:MM" "$1"
        hora="$TAREAS_RESP"
        if [[ "$hora" == "prueba" ]]; then
            TAREAS_AT_ARGS=(now + 1 minute)
            TAREAS_AT_TEXTO="dentro de 1 minuto"
            return 0
        fi
        [[ "$hora" =~ $re_hora ]] && break
        tareas_error "Hora inválida. Ejemplo: 02:00 o 18:45"
    done

    # Fecha sugerida: hoy si la hora aún no pasa, si no mañana
    if (( $(date -d "today $hora" +%s) > $(date +%s) )); then
        sug_fecha="$(date +%F)"
    else
        sug_fecha="$(date -d tomorrow +%F)"
    fi

    while true; do
        tareas_leer "Fecha AAAA-MM-DD" "$sug_fecha"
        fecha="$TAREAS_RESP"
        if [[ ! "$fecha" =~ $re_fecha ]] || ! date -d "$fecha" >/dev/null 2>&1; then
            tareas_error "Fecha inválida. Ejemplo: $(date -d tomorrow +%F)"
            continue
        fi
        momento="$(date -d "$fecha $hora" +%s)"
        if (( momento <= $(date +%s) )); then
            tareas_error "Esa fecha y hora ya pasaron. Elige una futura."
            continue
        fi
        break
    done

    TAREAS_AT_ARGS=(-t "$(date -d "$fecha $hora" +%Y%m%d%H%M)")
    TAREAS_AT_TEXTO="$fecha a las $hora"
}

tareas_at_programar() {            # $1 = comando
    local cmd="$1" salida
    echo
    echo "  Comando : $cmd"
    echo "  Cuándo  : $TAREAS_AT_TEXTO"
    tareas_confirmar "¿Programar esta tarea?" || { tareas_info "Cancelado."; return 0; }

    if salida="$(echo "$cmd" | at "${TAREAS_AT_ARGS[@]}" 2>&1)"; then
        tareas_ok "Tarea programada en at."
        echo "  $(echo "$salida" | grep -i '^job')"
        tareas_log "AT programada ($TAREAS_AT_TEXTO): $cmd"
    else
        tareas_error "at no aceptó la tarea:"
        echo "$salida"
    fi
    return 0
}

tareas_at_listar() {
    tareas_titulo "--- Cola de tareas at (atq) ---"
    if [[ -n "$(atq)" ]]; then
        echo "  Nº   Fecha y hora               Cola  Usuario"
        atq | sort -k1,1n | sed 's/^/  /'
    else
        echo "  (no hay tareas pendientes)"
    fi
    return 0
}

# Muestra las tareas at como menú y deja el número elegido en TAREAS_OP
tareas_at_elegir() {               # $1 = título
    local -a opciones=()
    local linea
    while read -r linea; do
        [[ -n "$linea" ]] && opciones+=("${linea%%[[:space:]]*}) ${linea#*[[:space:]]}")
    done < <(atq | sort -k1,1n)

    if (( ${#opciones[@]} == 0 )); then
        tareas_info "No hay tareas at pendientes."
        TAREAS_OP="0"
        return 0
    fi
    tareas_elegir "$1" "${opciones[@]}" "0) Cancelar"
}

tareas_at_ejemplo_precios() {
    tareas_titulo "Ejemplo 1: Cambio de precios nocturno"
    echo "  Actualiza la lista de precios de las cajas (una sola vez)"
    tareas_pedir_fecha_at "02:00"
    tareas_at_programar "$TIENDA_DIR/precios.sh"
}

tareas_at_ejemplo_promocion() {
    tareas_titulo "Ejemplo 2: Activar promoción"
    echo "  Activa una promoción en las cajas POS en la fecha que elijas"
    tareas_pedir_fecha_at "07:00"
    tareas_at_programar "$TIENDA_DIR/promocion.sh"
}

tareas_at_personalizada() {
    local cmd
    tareas_titulo "Programar tarea personalizada (at)"
    tareas_info "Ej: echo \"Inventario físico mañana\" >> $TIENDA_DIR/logs/avisos.log"
    tareas_leer "Comando a ejecutar" ""
    cmd="$TAREAS_RESP"
    [[ -n "$cmd" ]] || { tareas_error "No escribiste ningún comando."; return 0; }
    tareas_pedir_fecha_at "$(date -d '+1 hour' +%H:00)"
    tareas_at_programar "$cmd"
}

tareas_at_existe() {               # $1 = número de tarea
    [[ "$1" =~ ^[0-9]+$ ]] && atq | awk '{print $1}' | grep -qx "$1"
}

tareas_at_ver() {
    local n
    tareas_at_elegir "Elige la tarea at a revisar"
    n="$TAREAS_OP"
    [[ "$n" == "0" ]] && return 0
    tareas_at_existe "$n" || { tareas_error "Esa tarea no existe."; return 0; }
    echo
    tareas_titulo "--- Comando que ejecutará la tarea $n ---"
    at -c "$n" | grep -v '^[[:space:]]*$' | tail -n 3
    return 0
}

tareas_at_cancelar() {
    local n
    tareas_at_elegir "Elige la tarea at a cancelar"
    n="$TAREAS_OP"
    [[ "$n" == "0" ]] && { tareas_info "Cancelado."; return 0; }
    tareas_at_existe "$n" || { tareas_error "Esa tarea no existe."; return 0; }
    tareas_confirmar "¿Cancelar la tarea $n?" || { tareas_info "Cancelado."; return 0; }
    if atrm "$n"; then
        tareas_ok "Tarea $n cancelada."
        tareas_log "AT cancelada: tarea $n"
    fi
    return 0
}

tareas_menu_at() {
    while true; do
        clear
        tareas_elegir "AUTOMATIZACIÓN CON AT (tareas de una sola vez)" \
            "1) Ver cola de tareas pendientes" \
            "2) Ejemplo 1: Cambio de precios nocturno (sugerido 02:00)" \
            "3) Ejemplo 2: Activar promoción (fecha a elegir)" \
            "4) Programar tarea personalizada" \
            "5) Ver el comando de una tarea" \
            "6) Cancelar una tarea" \
            "7) Ver bitácora de ejecución" \
            "0) Regresar"
        echo
        case "$TAREAS_OP" in
            1) tareas_at_listar ;;
            2) tareas_at_ejemplo_precios ;;
            3) tareas_at_ejemplo_promocion ;;
            4) tareas_at_personalizada ;;
            5) tareas_at_ver ;;
            6) tareas_at_cancelar ;;
            7) tareas_ver_bitacora ;;
            0) return 0 ;;
            *) tareas_error "Opción no válida." ;;
        esac
        tareas_pausa
    done
}

# =====================================================================
#                     BITÁCORA Y MENÚ DEL MÓDULO
# =====================================================================
tareas_ver_bitacora() {
    tareas_titulo "--- Últimos 20 registros de $TAREAS_LOG ---"
    if [[ -s "$TAREAS_LOG" ]]; then
        tail -n 20 "$TAREAS_LOG"
    else
        echo "  (todavía no hay registros)"
    fi
    return 0
}

# Función que llama main.sh
tareas_menu() {
    tareas_init
    tareas_verificar_servicios || { tareas_pausa; return 0; }
    tareas_preparar_scripts

    while true; do
        clear
        tareas_elegir "AUTOMATIZACIÓN DE TAREAS" \
            "1) Cron - tareas repetitivas (diarias, semanales...)" \
            "2) At - tareas de una sola vez" \
            "3) Ver bitácora de ejecución" \
            "0) Regresar al menú principal"
        case "$TAREAS_OP" in
            1) tareas_menu_cron ;;
            2) tareas_menu_at ;;
            3) echo; tareas_ver_bitacora; tareas_pausa ;;
            0) return 0 ;;
            *) tareas_error "Opción no válida."; sleep 1 ;;
        esac
    done
}

# ---------------------------------------------------------------------
# Permite probar el módulo solo:  sudo bash tareas/tareas.sh
# (si se carga con source desde main.sh, esta parte no se ejecuta)
# ---------------------------------------------------------------------
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    if [[ $EUID -ne 0 ]]; then
        echo "Este módulo debe ejecutarse como root:  sudo bash $0"
        exit 1
    fi
    _conf="$(dirname "$0")/../config/tienda.conf"
    [[ -f "$_conf" ]] && source "$_conf"
    tareas_menu
fi
