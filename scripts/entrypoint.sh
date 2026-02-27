#!/bin/bash
# ============================================================
#  entrypoint.sh — Punto de entrada universal para ambos nodos
#  Garantiza que el log directory existe y lanza el script
#  específico del nodo.
# ============================================================
set -e

LOG=/var/log/entrypoint.log
mkdir -p /var/log
touch "$LOG"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ENTRYPOINT] $*" | tee -a "$LOG"; }

log "=========================================="
log "  Iniciando contenedor: $(hostname)"
log "  Rol: ${NODE_ROLE:-desconocido}"
log "  IP del par: ${PEER_IP:-N/A}"
log "=========================================="

# Lanzar el script específico del nodo si existe y es ejecutable
if [ -x "$1" ]; then
    log "Ejecutando script de nodo: $1"
    exec "$@"
else
    log "No se encontró script específico. Modo interactivo (sleep infinity)."
    exec sleep infinity
fi
