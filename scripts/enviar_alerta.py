#!/usr/bin/env python3
"""
enviar_alerta.py

FASE 3 - NOTIFICACION (Python)
System Health Pipeline - Proyecto Final IRSI (Scripting)

Descripcion:
    Lee el reporte JSON generado por la Fase 2 (PowerShell), interpreta el
    nivel de criticidad general y envia una alerta formateada a un chat de
    Telegram mediante la API de un bot, usando unicamente la libreria
    estandar de Python (urllib), sin dependencias externas.

Uso:
    python3 scripts/enviar_alerta.py [ruta_reporte.json]
    python3 scripts/enviar_alerta.py [ruta_reporte.json] --dry-run
    python3 scripts/enviar_alerta.py --help

Configuracion:
    TELEGRAM_BOT_TOKEN   Token del bot de Telegram.
    TELEGRAM_CHAT_ID     ID del chat o canal destino.

Notas:
    - Las credenciales se cargan desde variables de entorno.
    - El modo --dry-run imprime el mensaje sin enviarlo a Telegram.
    - No se deben guardar tokens reales en archivos que se entreguen o suban.
"""

import argparse
import json
import os
import sys
import urllib.request
import urllib.parse
import urllib.error
from datetime import datetime

# ------------------------------------------------------------------------
# Configuración
# ------------------------------------------------------------------------
RUTA_JSON_DEFECTO = "./data/reporte.json"
TELEGRAM_API_URL = "https://api.telegram.org/bot{token}/sendMessage"

# Etiquetas por nivel de criticidad (informativo, advertencia, crítico)
ETIQUETAS_NIVEL = {
    "INFORMATIVO": {"texto": "INFORMATIVO"},
    "ADVERTENCIA": {"texto": "ADVERTENCIA"},
    "CRITICO": {"texto": "CRITICO"},
}


def cargar_configuracion():
    """
    Carga el token del bot y el chat_id desde variables de entorno.
    Retorna (token, chat_id) o (None, None) si no están definidas.
    """
    token = os.environ.get("TELEGRAM_BOT_TOKEN")
    chat_id = os.environ.get("TELEGRAM_CHAT_ID")
    return token, chat_id


def leer_reporte(ruta_json):
    """Lee e interpreta el reporte JSON generado por la Fase 2."""
    if not os.path.isfile(ruta_json):
        print(f"[ERROR] No se encontró el archivo de reporte: {ruta_json}", file=sys.stderr)
        sys.exit(1)

    with open(ruta_json, "r", encoding="utf-8") as f:
        try:
            return json.load(f)
        except json.JSONDecodeError as e:
            print(f"[ERROR] El archivo JSON no es válido: {e}", file=sys.stderr)
            sys.exit(1)


def construir_mensaje(reporte):
    """
    Construye el texto de la alerta a partir del reporte, incluyendo el
    detalle de cada métrica y resaltando las que están en advertencia
    o estado crítico.
    """
    nivel = reporte.get("nivel_alerta_general", "INFORMATIVO")
    etiqueta = ETIQUETAS_NIVEL.get(nivel, ETIQUETAS_NIVEL["INFORMATIVO"])
    metricas = reporte.get("metricas", {})

    lineas = []
    lineas.append(f"*Alerta de Sistema - Nivel {etiqueta['texto']}*")
    lineas.append(f"Host: `{reporte.get('hostname', 'desconocido')}`")
    lineas.append(f"Fecha: `{reporte.get('timestamp', datetime.now().isoformat())}`")
    lineas.append("")

    cpu = metricas.get("cpu", {})
    mem = metricas.get("memoria", {})
    disco = metricas.get("disco", {})

    lineas.append(f"*CPU*: {cpu.get('valor')}% - estado: {cpu.get('estado')}")
    lineas.append(
        f"*Memoria*: {mem.get('disponible_pct')}% disponible "
        f"({mem.get('disponible_mb')} MB de {mem.get('total_mb')} MB) - estado: {mem.get('estado')}"
    )
    lineas.append(
        f"*Disco*: {disco.get('usado_pct')}% usado "
        f"({disco.get('usado_gb')} GB de {disco.get('total_gb')} GB) - estado: {disco.get('estado')}"
    )

    # Resaltar qué métricas específicas dispararon la alerta

    problemas = [
        nombre for nombre, datos in (("CPU", cpu), ("Memoria", mem), ("Disco", disco))
        if datos.get("estado") in ("ADVERTENCIA", "CRITICO")
    ]
    if problemas:
        lineas.append("")
        lineas.append(f"Métrica(s) que originaron la alerta: {', '.join(problemas)}")

    return "\n".join(lineas)


def enviar_mensaje_telegram(token, chat_id, mensaje):
    """
    Envía el mensaje al chat de Telegram configurado usando la API HTTP
    del bot (sendMessage), vía urllib (sin dependencias externas).
    """
    url = TELEGRAM_API_URL.format(token=token)
    payload = urllib.parse.urlencode({
        "chat_id": chat_id,
        "text": mensaje,
        "parse_mode": "Markdown",
    }).encode("utf-8")

    peticion = urllib.request.Request(url, data=payload, method="POST")

    try:
        with urllib.request.urlopen(peticion, timeout=10) as respuesta:
            cuerpo = json.loads(respuesta.read().decode("utf-8"))
            if cuerpo.get("ok"):
                print("[OK] Alerta enviada exitosamente a Telegram.")
                return True
            else:
                print(f"[ERROR] Telegram respondió con error: {cuerpo}", file=sys.stderr)
                return False
    except urllib.error.HTTPError as e:
        print(f"[ERROR] HTTPError al contactar Telegram: {e.code} {e.reason}", file=sys.stderr)
        print(e.read().decode("utf-8"), file=sys.stderr)
        return False
    except urllib.error.URLError as e:
        print(f"[ERROR] No se pudo contactar la API de Telegram: {e.reason}", file=sys.stderr)
        return False


def parsear_argumentos():
    """Define y procesa los argumentos de linea de comandos."""
    parser = argparse.ArgumentParser(
        description="Envia a Telegram el reporte JSON generado por la Fase 2.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "Ejemplos:\n"
            "  python3 scripts/enviar_alerta.py data/reporte.json --dry-run\n"
            "  source config/telegram_config.env && python3 scripts/enviar_alerta.py data/reporte.json"
        ),
    )
    parser.add_argument(
        "ruta_json",
        nargs="?",
        default=RUTA_JSON_DEFECTO,
        help=f"Ruta del reporte JSON de entrada. Por defecto: {RUTA_JSON_DEFECTO}",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Genera e imprime el mensaje sin enviarlo a Telegram.",
    )
    return parser.parse_args()


def main():
    args = parsear_argumentos()

    reporte = leer_reporte(args.ruta_json)
    mensaje = construir_mensaje(reporte)

    print("----- Mensaje de alerta generado -----")
    print(mensaje)
    print("---------------------------------------")

    if args.dry_run:
        print("[INFO] Modo --dry-run: el mensaje NO fue enviado a Telegram.")
        return

    token, chat_id = cargar_configuracion()
    if not token or not chat_id:
        print(
            "[ERROR] Faltan credenciales de Telegram. Define las variables de entorno "
            "TELEGRAM_BOT_TOKEN y TELEGRAM_CHAT_ID (ver config/telegram_config.example.env).",
            file=sys.stderr,
        )
        sys.exit(1)

    enviar_mensaje_telegram(token, chat_id, mensaje)


if __name__ == "__main__":
    main()
