# System Health Pipeline

Proyecto final del curso de Scripting. Implementa un pipeline de monitoreo de
salud del sistema dividido en tres fases:

1. Recoleccion de metricas con Bash.
2. Procesamiento y evaluacion de umbrales con PowerShell.
3. Envio de alertas a Telegram con Python.

## Estructura

```text
.
├── config/
│   └── telegram_config.example.env
├── examples/
│   ├── metricas_ejemplo.csv
│   └── reporte_ejemplo.json
├── scripts/
│   ├── enviar_alerta.py
│   ├── procesar_metricas.ps1
│   ├── recolectar_metricas.sh
│   └── run_pipeline.sh
└── Proyecto_System_Health_Pipeline_Chet_Delgado.pdf
```

## Requisitos

- Debian GNU/Linux o WSL2 con Debian.
- Bash.
- Python 3.
- PowerShell 7 (`pwsh`).
- Bot de Telegram y `chat_id` del destino.

## Ejecucion paso a paso

```bash
./scripts/recolectar_metricas.sh data/metricas.csv
pwsh scripts/procesar_metricas.ps1 -RutaCsv data/metricas.csv -RutaJson data/reporte.json
python3 scripts/enviar_alerta.py data/reporte.json --dry-run
```

Para usar los eventos simulados `SystemHealthMonitor` generados en
`/var/log/syslog` por el script del profesor:

```bash
./scripts/recolectar_metricas.sh data/metricas.csv --source syslog
pwsh scripts/procesar_metricas.ps1 -RutaCsv data/metricas.csv -RutaJson data/reporte.json
python3 scripts/enviar_alerta.py data/reporte.json --dry-run
```

## Configuracion de Telegram

```bash
cp config/telegram_config.example.env config/telegram_config.env
nano config/telegram_config.env
source config/telegram_config.env
python3 scripts/enviar_alerta.py data/reporte.json
```

El archivo `config/telegram_config.env` contiene credenciales reales y no debe
subirse al repositorio.

## Ejecucion completa

```bash
source config/telegram_config.env
./scripts/run_pipeline.sh
```

Para ejecutar el pipeline completo usando los eventos simulados del syslog:

```bash
source config/telegram_config.env
./scripts/run_pipeline.sh --source syslog
```

## Ayuda

```bash
./scripts/recolectar_metricas.sh --help
pwsh scripts/procesar_metricas.ps1 -Ayuda
python3 scripts/enviar_alerta.py --help
./scripts/run_pipeline.sh --help
```
