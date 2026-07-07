#!/usr/bin/env bash
#
# ==============================================================================
# recolectar_metricas.sh
# ------------------------------------------------------------------------------
# FASE 1 - RECOLECCIÓN (Bash)
# System Health Pipeline - Proyecto Final IRSI (Scripting)
#
# Descripción:
#   Recolecta métricas de salud del sistema (CPU, memoria RAM y disco) y las
#   almacena en formato CSV. Cada ejecución agrega (append) una nueva fila,
#   simulando una recolección periódica (p. ej. vía cron).
#
#   Este archivo CSV es el "contrato de datos" que consume la Fase 2
#   (PowerShell / pwsh).
#
# Uso:
#   ./recolectar_metricas.sh [ruta_salida.csv]
#   ./recolectar_metricas.sh --help
#
#   Si no se indica ruta de salida, se usa por defecto:
#   ./data/metricas.csv
#
# Salida (columnas del CSV):
#   timestamp,hostname,cpu_uso_pct,mem_total_mb,mem_usada_mb,
#   mem_disponible_mb,mem_disponible_pct,disco_total_gb,disco_usado_gb,
#   disco_disponible_gb,disco_usado_pct
#
# Autor: Chet Delgado
# ==============================================================================

set -euo pipefail

mostrar_ayuda() {
    cat <<'AYUDA'
recolectar_metricas.sh

FASE 1 - RECOLECCION (Bash)
Recolecta metricas de CPU, memoria RAM y disco en Linux, y agrega una nueva
fila a un archivo CSV.

Puede trabajar en dos modos:
  real    Lee metricas reales del sistema con /proc/stat, free y df.
  syslog  Lee el ultimo evento SystemHealthMonitor generado por el script
          de simulacion proporcionado por el profesor.

USO:
  ./scripts/recolectar_metricas.sh [ruta_salida.csv] [--source real|syslog]
  ./scripts/recolectar_metricas.sh --help

ARGUMENTOS:
  ruta_salida.csv   Ruta donde se guardaran las metricas.
                    Valor por defecto: ./data/metricas.csv

OPCIONES:
  --source, --fuente   Fuente de metricas: real o syslog.
                       Valor por defecto: real

SALIDA CSV:
  timestamp,hostname,cpu_uso_pct,mem_total_mb,mem_usada_mb,
  mem_disponible_mb,mem_disponible_pct,disco_total_gb,
  disco_usado_gb,disco_disponible_gb,disco_usado_pct

EJEMPLOS:
  ./scripts/recolectar_metricas.sh data/metricas.csv
  ./scripts/recolectar_metricas.sh data/metricas.csv --source syslog
  FUENTE_METRICAS=syslog ./scripts/recolectar_metricas.sh data/metricas.csv
AYUDA
}

# ------------------------------------------------------------------------
# Configuración
# ------------------------------------------------------------------------
ARCHIVO_SALIDA="./data/metricas.csv"
FUENTE_METRICAS="${FUENTE_METRICAS:-real}"
PARTICION_A_MONITOREAR="/"          # Partición de disco a monitorear
INTERVALO_MUESTREO_CPU=1            # Segundos entre muestras para calcular %CPU
SYSLOG_ARCHIVO="${SYSLOG_ARCHIVO:-/var/log/syslog}"
SYSLOG_TAG="SystemHealthMonitor"

mostrar_error() {
    echo "[ERROR] $*" >&2
}

normalizar_fuente_metricas() {
    case "$1" in
        real|live|sistema)
            echo "real"
            ;;
        syslog|simulada|simulado)
            echo "syslog"
            ;;
        *)
            mostrar_error "Fuente de metricas no valida: $1. Usa real o syslog."
            exit 1
            ;;
    esac
}

parsear_argumentos() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help|help)
                mostrar_ayuda
                exit 0
                ;;
            --source|--fuente)
                if [[ $# -lt 2 ]]; then
                    mostrar_error "La opcion $1 requiere un valor: real o syslog."
                    exit 1
                fi
                FUENTE_METRICAS="$(normalizar_fuente_metricas "$2")"
                shift 2
                ;;
            --source=*|--fuente=*)
                FUENTE_METRICAS="$(normalizar_fuente_metricas "${1#*=}")"
                shift
                ;;
            -*)
                mostrar_error "Opcion no reconocida: $1"
                exit 1
                ;;
            *)
                ARCHIVO_SALIDA="$1"
                shift
                ;;
        esac
    done

    FUENTE_METRICAS="$(normalizar_fuente_metricas "$FUENTE_METRICAS")"
}

parsear_argumentos "$@"

# Crear el directorio de salida si no existe
mkdir -p "$(dirname "$ARCHIVO_SALIDA")"

# ------------------------------------------------------------------------
# Función: obtener_timestamp
# ------------------------------------------------------------------------
obtener_timestamp() {
    date '+%Y-%m-%d %H:%M:%S'
}

# ------------------------------------------------------------------------
# Función: obtener_uso_cpu
# Calcula el % de uso de CPU comparando dos lecturas de /proc/stat separadas
# por INTERVALO_MUESTREO_CPU segundos. Este método es más confiable y portable
# que parsear la salida de `top`, ya que /proc/stat siempre tiene el mismo
# formato en cualquier distro Linux.
# ------------------------------------------------------------------------
obtener_uso_cpu() {
    local cpu_linea1 cpu_linea2
    local idle1 total1 idle2 total2
    local diff_idle diff_total uso_pct

    read -r _ user1 nice1 system1 idle1 iowait1 irq1 softirq1 steal1 _ _ < <(grep '^cpu ' /proc/stat)
    total1=$((user1 + nice1 + system1 + idle1 + iowait1 + irq1 + softirq1 + steal1))

    sleep "$INTERVALO_MUESTREO_CPU"

    read -r _ user2 nice2 system2 idle2 iowait2 irq2 softirq2 steal2 _ _ < <(grep '^cpu ' /proc/stat)
    total2=$((user2 + nice2 + system2 + idle2 + iowait2 + irq2 + softirq2 + steal2))

    diff_idle=$((idle2 - idle1))
    diff_total=$((total2 - total1))

    if [ "$diff_total" -eq 0 ]; then
        uso_pct="0.00"
    else
        uso_pct=$(awk -v dt="$diff_total" -v di="$diff_idle" 'BEGIN { printf "%.2f", (1 - di/dt) * 100 }')
    fi

    echo "$uso_pct"
}

# ------------------------------------------------------------------------
# Función: obtener_metricas_memoria
# Usa `free -m` para obtener memoria total, usada y disponible en MB,
# y calcula el % disponible.
# ------------------------------------------------------------------------
obtener_metricas_memoria() {
    local linea_mem total usada disponible disponible_pct

    linea_mem=$(free -m | awk '/^Mem:/ {print $2, $3, $7}')
    total=$(echo "$linea_mem" | awk '{print $1}')
    usada=$(echo "$linea_mem" | awk '{print $2}')
    disponible=$(echo "$linea_mem" | awk '{print $3}')

    if [ "$total" -eq 0 ]; then
        disponible_pct="0.00"
    else
        disponible_pct=$(awk -v d="$disponible" -v t="$total" 'BEGIN { printf "%.2f", (d/t) * 100 }')
    fi

    echo "$total,$usada,$disponible,$disponible_pct"
}

# ------------------------------------------------------------------------
# Función: obtener_metricas_disco
# Usa `df` sobre la partición configurada para obtener espacio total,
# usado, disponible (en GB) y % usado.
# ------------------------------------------------------------------------
obtener_metricas_disco() {
    local linea_disco total usado disponible usado_pct

    linea_disco=$(df -BG "$PARTICION_A_MONITOREAR" | awk 'NR==2 {print $2, $3, $4, $5}')
    total=$(echo "$linea_disco" | awk '{print $1}' | tr -d 'G')
    usado=$(echo "$linea_disco" | awk '{print $2}' | tr -d 'G')
    disponible=$(echo "$linea_disco" | awk '{print $3}' | tr -d 'G')
    usado_pct=$(echo "$linea_disco" | awk '{print $4}' | tr -d '%')

    echo "$total,$usado,$disponible,$usado_pct"
}

obtener_ultima_linea_syslog() {
    if [[ ! -r "$SYSLOG_ARCHIVO" ]]; then
        mostrar_error "No se puede leer $SYSLOG_ARCHIVO. Ejecuta primero el script del profesor o revisa permisos."
        return 1
    fi

    awk -v tag="$SYSLOG_TAG" '$0 ~ tag { linea = $0 } END { if (linea) print linea }' "$SYSLOG_ARCHIVO"
}

obtener_timestamp_syslog() {
    local linea="$1"

    if [[ "$linea" =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2})T([0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
    else
        obtener_timestamp
    fi
}

construir_fila_desde_sistema() {
    local timestamp hostname_equipo cpu_pct mem_datos disco_datos

    timestamp=$(obtener_timestamp)
    hostname_equipo=$(hostname)
    cpu_pct=$(obtener_uso_cpu)
    mem_datos=$(obtener_metricas_memoria)
    disco_datos=$(obtener_metricas_disco)

    echo "${timestamp},${hostname_equipo},${cpu_pct},${mem_datos},${disco_datos}"
}

construir_fila_desde_syslog() {
    local linea timestamp hostname_equipo
    local cpu_pct disco_usado_pct ram_disponible_mb
    local mem_total_mb mem_usada_mb mem_disponible_pct
    local disco_total_gb disco_usado_gb disco_disponible_gb

    linea=$(obtener_ultima_linea_syslog)
    if [[ -z "$linea" ]]; then
        mostrar_error "No se encontraron eventos $SYSLOG_TAG en $SYSLOG_ARCHIVO."
        exit 1
    fi

    cpu_pct=$(echo "$linea" | sed -n 's/.*CPU_USAGE=\([0-9][0-9]*\)%.*/\1/p')
    disco_usado_pct=$(echo "$linea" | sed -n 's/.*DISK_USAGE=\([0-9][0-9]*\)%.*/\1/p')
    ram_disponible_mb=$(echo "$linea" | sed -n 's/.*RAM_FREE=\([0-9][0-9]*\)MB.*/\1/p')

    if [[ -z "$cpu_pct" || -z "$disco_usado_pct" || -z "$ram_disponible_mb" ]]; then
        mostrar_error "El ultimo evento $SYSLOG_TAG no tiene el formato esperado."
        echo "Evento: $linea" >&2
        exit 1
    fi

    timestamp=$(obtener_timestamp_syslog "$linea")
    hostname_equipo=$(hostname)

    mem_total_mb=$(free -m | awk '/^Mem:/ {print $2}')
    if [[ "$ram_disponible_mb" -gt "$mem_total_mb" ]]; then
        ram_disponible_mb="$mem_total_mb"
    fi
    mem_usada_mb=$((mem_total_mb - ram_disponible_mb))
    mem_disponible_pct=$(awk -v disponible="$ram_disponible_mb" -v total="$mem_total_mb" 'BEGIN { printf "%.2f", (disponible / total) * 100 }')

    disco_total_gb=$(df -BG "$PARTICION_A_MONITOREAR" | awk 'NR==2 {gsub("G", "", $2); print $2}')
    disco_usado_gb=$(awk -v total="$disco_total_gb" -v pct="$disco_usado_pct" 'BEGIN { printf "%.2f", total * pct / 100 }')
    disco_disponible_gb=$(awk -v total="$disco_total_gb" -v usado="$disco_usado_gb" 'BEGIN { printf "%.2f", total - usado }')

    echo "${timestamp},${hostname_equipo},${cpu_pct},${mem_total_mb},${mem_usada_mb},${ram_disponible_mb},${mem_disponible_pct},${disco_total_gb},${disco_usado_gb},${disco_disponible_gb},${disco_usado_pct}"
}

# ------------------------------------------------------------------------
# Programa principal
# ------------------------------------------------------------------------
main() {
    local fila
    local encabezado="timestamp,hostname,cpu_uso_pct,mem_total_mb,mem_usada_mb,mem_disponible_mb,mem_disponible_pct,disco_total_gb,disco_usado_gb,disco_disponible_gb,disco_usado_pct"

    # Si el archivo no existe, escribir encabezado
    if [ ! -f "$ARCHIVO_SALIDA" ]; then
        echo "$encabezado" > "$ARCHIVO_SALIDA"
    fi

    case "$FUENTE_METRICAS" in
        real)
            fila=$(construir_fila_desde_sistema)
            ;;
        syslog)
            fila=$(construir_fila_desde_syslog)
            ;;
    esac

    echo "$fila" >> "$ARCHIVO_SALIDA"

    echo "[OK] Métricas recolectadas y guardadas en: $ARCHIVO_SALIDA"
    echo "     Fuente: $FUENTE_METRICAS"
    echo "     $fila"
}

main "$@"
