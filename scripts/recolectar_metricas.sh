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
Recolecta metricas reales de CPU, memoria RAM y disco en Linux, y agrega
una nueva fila a un archivo CSV.

USO:
  ./scripts/recolectar_metricas.sh [ruta_salida.csv]
  ./scripts/recolectar_metricas.sh --help

ARGUMENTOS:
  ruta_salida.csv   Ruta donde se guardaran las metricas.
                    Valor por defecto: ./data/metricas.csv

SALIDA CSV:
  timestamp,hostname,cpu_uso_pct,mem_total_mb,mem_usada_mb,
  mem_disponible_mb,mem_disponible_pct,disco_total_gb,
  disco_usado_gb,disco_disponible_gb,disco_usado_pct

EJEMPLOS:
  ./scripts/recolectar_metricas.sh data/metricas.csv
  ./scripts/recolectar_metricas.sh
AYUDA
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || "${1:-}" == "help" ]]; then
    mostrar_ayuda
    exit 0
fi

# ------------------------------------------------------------------------
# Configuración
# ------------------------------------------------------------------------
ARCHIVO_SALIDA="${1:-./data/metricas.csv}"
PARTICION_A_MONITOREAR="/"          # Partición de disco a monitorear
INTERVALO_MUESTREO_CPU=1            # Segundos entre muestras para calcular %CPU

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

# ------------------------------------------------------------------------
# Programa principal
# ------------------------------------------------------------------------
main() {
    local timestamp hostname cpu_pct mem_datos disco_datos
    local encabezado="timestamp,hostname,cpu_uso_pct,mem_total_mb,mem_usada_mb,mem_disponible_mb,mem_disponible_pct,disco_total_gb,disco_usado_gb,disco_disponible_gb,disco_usado_pct"

    # Si el archivo no existe, escribir encabezado
    if [ ! -f "$ARCHIVO_SALIDA" ]; then
        echo "$encabezado" > "$ARCHIVO_SALIDA"
    fi

    timestamp=$(obtener_timestamp)
    hostname=$(hostname)
    cpu_pct=$(obtener_uso_cpu)
    mem_datos=$(obtener_metricas_memoria)
    disco_datos=$(obtener_metricas_disco)

    local fila="${timestamp},${hostname},${cpu_pct},${mem_datos},${disco_datos}"
    echo "$fila" >> "$ARCHIVO_SALIDA"

    echo "[OK] Métricas recolectadas y guardadas en: $ARCHIVO_SALIDA"
    echo "     $fila"
}

main "$@"
