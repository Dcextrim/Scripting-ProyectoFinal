#!/usr/bin/env pwsh
<#
.SYNOPSIS
Procesa metricas de salud del sistema y genera un reporte JSON.

.DESCRIPTION
FASE 2 - PROCESAMIENTO Y ANALISIS (PowerShell / pwsh sobre Debian).

Lee el CSV generado por la Fase 1 (Bash), limpia y normaliza los datos,
evalua umbrales de riesgo para CPU, memoria y disco, y genera un reporte
estructurado en JSON con el estado de cada metrica y el nivel de criticidad
general del sistema.

El JSON generado es el contrato de datos que consume la Fase 3 (Python).

.PARAMETER RutaCsv
Ruta del CSV de entrada generado por recolectar_metricas.sh.
Valor por defecto: ./data/metricas.csv

.PARAMETER RutaJson
Ruta del JSON de salida que sera consumido por enviar_alerta.py.
Valor por defecto: ./data/reporte.json

.PARAMETER Ayuda
Muestra la ayuda completa del script y finaliza sin procesar archivos.

.EXAMPLE
pwsh scripts/procesar_metricas.ps1 -RutaCsv data/metricas.csv -RutaJson data/reporte.json

Procesa el CSV real del pipeline y escribe el reporte JSON.

.EXAMPLE
pwsh scripts/procesar_metricas.ps1 -RutaCsv examples/metricas_ejemplo.csv -RutaJson data/reporte.json

Procesa el archivo de ejemplo incluido en el proyecto.

.EXAMPLE
pwsh scripts/procesar_metricas.ps1 -Ayuda

Muestra la ayuda completa usando Get-Help.

.NOTES
Autor: Chet
#>

param(
    [string]$RutaCsv  = "./data/metricas.csv",
    [string]$RutaJson = "./data/reporte.json",
    [Alias("h", "help")]
    [switch]$Ayuda
)

$ErrorActionPreference = "Stop"

function Mostrar-Ayuda {
    @"
procesar_metricas.ps1

FASE 2 - PROCESAMIENTO Y ANALISIS (PowerShell / pwsh)
Lee un CSV de metricas, evalua umbrales de CPU, memoria y disco, y genera
un reporte JSON para la fase de notificacion.

USO:
  pwsh scripts/procesar_metricas.ps1 -RutaCsv data/metricas.csv -RutaJson data/reporte.json
  pwsh scripts/procesar_metricas.ps1 -RutaCsv examples/metricas_ejemplo.csv -RutaJson data/reporte.json
  pwsh scripts/procesar_metricas.ps1 -Ayuda
  pwsh scripts/procesar_metricas.ps1 -help

PARAMETROS:
  -RutaCsv    Ruta del CSV de entrada.
              Valor por defecto: ./data/metricas.csv

  -RutaJson   Ruta del JSON de salida.
              Valor por defecto: ./data/reporte.json

  -Ayuda      Muestra esta ayuda y finaliza sin procesar archivos.

UMBRALES:
  CPU:                 ADVERTENCIA >= 70%, CRITICO >= 90%
  Memoria disponible:  ADVERTENCIA <= 20%, CRITICO <= 10%
  Disco usado:         ADVERTENCIA >= 80%, CRITICO >= 90%
"@ | Write-Host
}

if ($Ayuda) {
    Mostrar-Ayuda
    exit 0
}

# ------------------------------------------------------------------------
# Umbrales de riesgo (documentados también en el informe del proyecto)
# ------------------------------------------------------------------------
$UMBRAL_CPU_ADVERTENCIA        = 70   # % uso de CPU
$UMBRAL_CPU_CRITICO            = 90   # % uso de CPU

$UMBRAL_MEM_DISPONIBLE_ADVERTENCIA = 20   # % memoria disponible (por debajo de esto = advertencia)
$UMBRAL_MEM_DISPONIBLE_CRITICO     = 10   # % memoria disponible (por debajo de esto = crítico)

$UMBRAL_DISCO_ADVERTENCIA      = 80   # % uso de disco
$UMBRAL_DISCO_CRITICO          = 90   # % uso de disco

# ------------------------------------------------------------------------
# Función: Obtener-EstadoMetrica
# Evalúa un valor contra sus umbrales. El parámetro -Invertido se usa para
# métricas donde un valor BAJO es riesgoso (ej. memoria disponible), en vez
# de un valor ALTO (ej. CPU, disco).
# ------------------------------------------------------------------------
function Obtener-EstadoMetrica {
    param(
        [double]$Valor,
        [double]$UmbralAdvertencia,
        [double]$UmbralCritico,
        [switch]$Invertido
    )

    if (-not $Invertido) {
        if ($Valor -ge $UmbralCritico)      { return "CRITICO" }
        elseif ($Valor -ge $UmbralAdvertencia) { return "ADVERTENCIA" }
        else                                  { return "OK" }
    }
    else {
        if ($Valor -le $UmbralCritico)      { return "CRITICO" }
        elseif ($Valor -le $UmbralAdvertencia) { return "ADVERTENCIA" }
        else                                  { return "OK" }
    }
}

# ------------------------------------------------------------------------
# Función: Obtener-NivelGeneral
# El nivel general del pipeline es el peor (más crítico) de los estados
# individuales.
# ------------------------------------------------------------------------
function Obtener-NivelGeneral {
    param([string[]]$Estados)

    if ($Estados -contains "CRITICO")      { return "CRITICO" }
    elseif ($Estados -contains "ADVERTENCIA") { return "ADVERTENCIA" }
    else                                     { return "INFORMATIVO" }
}

# ------------------------------------------------------------------------
# 1. Lectura del archivo generado por Bash
# ------------------------------------------------------------------------
if (-not (Test-Path $RutaCsv)) {
    Write-Error "No se encontró el archivo CSV de entrada: $RutaCsv"
    exit 1
}

$filas = Import-Csv -Path $RutaCsv

if ($filas.Count -eq 0) {
    Write-Error "El archivo CSV no contiene datos: $RutaCsv"
    exit 1
}

# Tomamos la lectura más reciente (última fila) para generar el reporte actual
$ultima = $filas[$filas.Count - 1]

# ------------------------------------------------------------------------
# 2. Limpieza y normalización
#    Import-Csv trae todo como texto; convertimos explícitamente a tipos
#    numéricos y removemos espacios/valores inválidos.
# ------------------------------------------------------------------------
try {
    $cpuPct           = [double]($ultima.cpu_uso_pct.Trim())
    $memTotalMb       = [double]($ultima.mem_total_mb.Trim())
    $memUsadaMb       = [double]($ultima.mem_usada_mb.Trim())
    $memDisponibleMb  = [double]($ultima.mem_disponible_mb.Trim())
    $memDisponiblePct = [double]($ultima.mem_disponible_pct.Trim())
    $discoTotalGb     = [double]($ultima.disco_total_gb.Trim())
    $discoUsadoGb     = [double]($ultima.disco_usado_gb.Trim())
    $discoDisponibleGb= [double]($ultima.disco_disponible_gb.Trim())
    $discoUsadoPct    = [double]($ultima.disco_usado_pct.Trim())
}
catch {
    Write-Error "Error al normalizar los datos numéricos del CSV: $_"
    exit 1
}

$timestamp = $ultima.timestamp.Trim()
$hostnameEquipo = $ultima.hostname.Trim()

# ------------------------------------------------------------------------
# 3. Evaluación de umbrales de riesgo
# ------------------------------------------------------------------------
$estadoCpu = Obtener-EstadoMetrica -Valor $cpuPct `
                -UmbralAdvertencia $UMBRAL_CPU_ADVERTENCIA `
                -UmbralCritico $UMBRAL_CPU_CRITICO

$estadoMemoria = Obtener-EstadoMetrica -Valor $memDisponiblePct `
                -UmbralAdvertencia $UMBRAL_MEM_DISPONIBLE_ADVERTENCIA `
                -UmbralCritico $UMBRAL_MEM_DISPONIBLE_CRITICO `
                -Invertido

$estadoDisco = Obtener-EstadoMetrica -Valor $discoUsadoPct `
                -UmbralAdvertencia $UMBRAL_DISCO_ADVERTENCIA `
                -UmbralCritico $UMBRAL_DISCO_CRITICO

$nivelGeneral = Obtener-NivelGeneral -Estados @($estadoCpu, $estadoMemoria, $estadoDisco)

# ------------------------------------------------------------------------
# 4. Generación del reporte estructurado en JSON
# ------------------------------------------------------------------------
$reporte = [ordered]@{
    timestamp           = $timestamp
    hostname            = $hostnameEquipo
    nivel_alerta_general = $nivelGeneral
    metricas = [ordered]@{
        cpu = [ordered]@{
            valor               = $cpuPct
            unidad              = "%"
            estado              = $estadoCpu
            umbral_advertencia  = $UMBRAL_CPU_ADVERTENCIA
            umbral_critico      = $UMBRAL_CPU_CRITICO
        }
        memoria = [ordered]@{
            total_mb            = $memTotalMb
            usada_mb            = $memUsadaMb
            disponible_mb       = $memDisponibleMb
            disponible_pct      = $memDisponiblePct
            estado              = $estadoMemoria
            umbral_advertencia_pct = $UMBRAL_MEM_DISPONIBLE_ADVERTENCIA
            umbral_critico_pct     = $UMBRAL_MEM_DISPONIBLE_CRITICO
        }
        disco = [ordered]@{
            total_gb            = $discoTotalGb
            usado_gb            = $discoUsadoGb
            disponible_gb       = $discoDisponibleGb
            usado_pct           = $discoUsadoPct
            estado              = $estadoDisco
            umbral_advertencia_pct = $UMBRAL_DISCO_ADVERTENCIA
            umbral_critico_pct     = $UMBRAL_DISCO_CRITICO
        }
    }
}

# Crear carpeta de salida si no existe
$carpetaSalida = Split-Path -Path $RutaJson -Parent
if ($carpetaSalida -and -not (Test-Path $carpetaSalida)) {
    New-Item -ItemType Directory -Path $carpetaSalida -Force | Out-Null
}

$reporte | ConvertTo-Json -Depth 5 | Out-File -FilePath $RutaJson -Encoding utf8

Write-Host "[OK] Reporte generado en: $RutaJson"
Write-Host "     Nivel de alerta general: $nivelGeneral"
