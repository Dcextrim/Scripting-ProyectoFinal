#!/usr/bin/env bash
#
# ==============================================================================
# run_pipeline.sh
# ------------------------------------------------------------------------------
# ORQUESTADOR - System Health Pipeline
# Ejecuta las 3 fases en secuencia: Bash -> PowerShell (pwsh) -> Python
#
# Uso:
#   ./run_pipeline.sh
#   ./run_pipeline.sh --help
#
# Requisitos previos:
#   - Haber cargado las credenciales de Telegram:
#       source config/telegram_config.env
#   - Tener pwsh instalado (pipeline diseñado para correr sobre Debian).
#
# Este script se puede programar en cron para monitoreo periódico, por ejemplo
# cada 5 minutos:
#   */5 * * * * cd /ruta/al/proyecto && ./scripts/run_pipeline.sh >> logs/pipeline.log 2>&1
# ==============================================================================

set -euo pipefail

mostrar_ayuda() {
    cat <<'AYUDA'
run_pipeline.sh

ORQUESTADOR - System Health Pipeline
Ejecuta las tres fases del proyecto en orden:
  1. Bash recolecta metricas del sistema.
  2. PowerShell procesa el CSV y genera el JSON.
  3. Python envia la alerta a Telegram.

USO:
  ./scripts/run_pipeline.sh
  ./scripts/run_pipeline.sh --help

REQUISITOS:
  - Ejecutar en Linux o WSL con Bash disponible.
  - Tener PowerShell instalado como comando pwsh.
  - Tener Python 3 instalado.
  - Cargar credenciales antes de enviar alertas reales:
      source config/telegram_config.env

ARCHIVOS GENERADOS:
  data/metricas.csv
  data/reporte.json

EJEMPLO:
  cd ~/Proyecto-Scripting
  source config/telegram_config.env
  ./scripts/run_pipeline.sh
AYUDA
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || "${1:-}" == "help" ]]; then
    mostrar_ayuda
    exit 0
fi

DIR_BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CSV_METRICAS="$DIR_BASE/data/metricas.csv"
JSON_REPORTE="$DIR_BASE/data/reporte.json"

echo "===================================================="
echo " System Health Pipeline - Ejecución $(date '+%Y-%m-%d %H:%M:%S')"
echo "===================================================="

echo ""
echo ">> FASE 1: Recolección (Bash)"
bash "$DIR_BASE/scripts/recolectar_metricas.sh" "$CSV_METRICAS"

echo ""
echo ">> FASE 2: Procesamiento y Análisis (PowerShell/pwsh)"
pwsh "$DIR_BASE/scripts/procesar_metricas.ps1" -RutaCsv "$CSV_METRICAS" -RutaJson "$JSON_REPORTE"

echo ""
echo ">> FASE 3: Notificación (Python)"
python3 "$DIR_BASE/scripts/enviar_alerta.py" "$JSON_REPORTE"

echo ""
echo "===================================================="
echo " Pipeline finalizado."
echo "===================================================="
