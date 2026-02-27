#!/bin/bash
# ============================================================
#  extract-evidence.sh
#  Extrae todos los archivos Part-X-*.log de los contenedores
#  y los organiza en ./evidence/ para el informe final.
# ============================================================
set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOGS_N1="$BASE_DIR/logs/nodo-1"
LOGS_N2="$BASE_DIR/logs/nodo-2"
EVIDENCE_DIR="$BASE_DIR/evidence"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')

# Colores
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

echo -e "${CYAN}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   SO-ACT-4 | Extractor de Evidencias de Lab     ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════════════╝${NC}"
echo ""

# Crear directorio de evidencia con timestamp
mkdir -p "$EVIDENCE_DIR/nodo-1" "$EVIDENCE_DIR/nodo-2"

# ── Función: copiar con reporte ──────────────────────────────
copy_log() {
  local SRC="$1"
  local DST_DIR="$2"
  local NAME
  NAME=$(basename "$SRC")
  if [ -f "$SRC" ]; then
    cp "$SRC" "$DST_DIR/$NAME"
    SIZE=$(wc -c < "$SRC")
    LINES=$(wc -l < "$SRC")
    echo -e "  ${GREEN}[OK]${NC} $NAME  (${SIZE} bytes, ${LINES} líneas)"
  else
    echo -e "  ${YELLOW}[--]${NC} $NAME  — NO ENCONTRADO (el paso puede no haberse ejecutado aún)"
  fi
}

# ════════════════════════════════════════════════════════════
#  NODO-1
# ════════════════════════════════════════════════════════════
echo -e "${CYAN}► Extrayendo evidencias de NODO-1 ($LOGS_N1)${NC}"
echo "----------------------------------------------------"

copy_log "$LOGS_N1/Part-1-network-setup.log"       "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/Part-2-firewall-rules.log"      "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/Part-2-https-access.log"        "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/Part-3-samba-audit.log"         "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/nodo1-master.log"               "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/nginx/access.log"               "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/nginx/error.log"                "$EVIDENCE_DIR/nodo-1"
copy_log "$LOGS_N1/auth.log"                       "$EVIDENCE_DIR/nodo-1"
echo ""

# ════════════════════════════════════════════════════════════
#  NODO-2
# ════════════════════════════════════════════════════════════
echo -e "${CYAN}► Extrayendo evidencias de NODO-2 ($LOGS_N2)${NC}"
echo "----------------------------------------------------"

copy_log "$LOGS_N2/Part-1-network-setup.log"       "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/Part-1-test-connectivity.log"   "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/Part-2-firewall-rules.log"      "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/Part-2-https-access.log"        "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/Part-2-nmap-scan.log"           "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/Part-3-samba-audit.log"         "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/Part-3-p2p-transfer.log"        "$EVIDENCE_DIR/nodo-2"
copy_log "$LOGS_N2/nodo2-master.log"               "$EVIDENCE_DIR/nodo-2"
echo ""

# ════════════════════════════════════════════════════════════
#  LOGS SSH — Extraer intentos de login exitosos (Parte 2)
# ════════════════════════════════════════════════════════════
echo -e "${CYAN}► Extrayendo logs SSH (Parte 2)${NC}"
echo "----------------------------------------------------"

SSH2LOG="$EVIDENCE_DIR/nodo-1/Part-2-ssh-login.log"
if [ -f "$LOGS_N1/auth.log" ]; then
  {
    echo "=========================================="
    echo "  NODO-1 | SSH Login Log — Parte 2"
    echo "  Extraído: $(date)"
    echo "=========================================="
    echo ""
    echo "--- Intentos de login exitosos ---"
    grep -i "accepted\|sshd" "$LOGS_N1/auth.log" 2>/dev/null || echo "(sin entradas aún)"
    echo ""
    echo "--- Intentos fallidos ---"
    grep -i "failed\|invalid\|refused" "$LOGS_N1/auth.log" 2>/dev/null || echo "(sin entradas aún)"
  } > "$SSH2LOG"
  echo -e "  ${GREEN}[OK]${NC} Part-2-ssh-login.log generado desde auth.log"
else
  echo -e "  ${YELLOW}[--]${NC} auth.log no encontrado — SSH puede no haberse usado aún"
fi
echo ""

# ════════════════════════════════════════════════════════════
#  GENERAR ÍNDICE DE EVIDENCIAS
# ════════════════════════════════════════════════════════════
INDEX="$EVIDENCE_DIR/INDICE-EVIDENCIAS.txt"
{
  echo "============================================================"
  echo "  ÍNDICE DE EVIDENCIAS — SO-ACT-4 Lab"
  echo "  Generado: $(date)"
  echo "============================================================"
  echo ""
  echo "NODO-1 (192.168.100.10):"
  echo "  Mapeo:  ./logs/nodo-1/  →  /var/log/ (dentro del contenedor)"
  echo ""
  ls -lh "$EVIDENCE_DIR/nodo-1/" 2>/dev/null || echo "  (vacío)"
  echo ""
  echo "NODO-2 (192.168.100.20):"
  echo "  Mapeo:  ./logs/nodo-2/  →  /var/log/ (dentro del contenedor)"
  echo ""
  ls -lh "$EVIDENCE_DIR/nodo-2/" 2>/dev/null || echo "  (vacío)"
  echo ""
  echo "LEYENDA:"
  echo "  Part-1-* = Evidencias Parte 1 (Red y Conectividad)"
  echo "  Part-2-* = Evidencias Parte 2 (Seguridad)"
  echo "  Part-3-* = Evidencias Parte 3 (Sistemas Distribuidos)"
} > "$INDEX"

echo -e "${GREEN}► Índice generado: $INDEX${NC}"
echo ""

# ════════════════════════════════════════════════════════════
#  RESUMEN
# ════════════════════════════════════════════════════════════
echo -e "${CYAN}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║  EXTRACCIÓN COMPLETADA                           ║${NC}"
echo -e "${CYAN}║  Evidencias disponibles en:                      ║${NC}"
echo -e "${CYAN}║    $EVIDENCE_DIR/${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════════════╝${NC}"
echo ""
echo "Para ver los logs directamente desde el host:"
echo "  cat ./logs/nodo-1/Part-1-network-setup.log"
echo "  cat ./logs/nodo-2/Part-2-nmap-scan.log"
echo "  cat ./logs/nodo-1/Part-2-https-access.log"
echo "  cat ./logs/nodo-2/Part-3-samba-audit.log"
echo ""
echo "Para acceder interactivamente al contenedor:"
echo "  docker exec -it nodo-1 bash"
echo "  docker exec -it nodo-2 bash"
echo ""
echo "Para ver logs en tiempo real:"
echo "  docker logs -f nodo-1"
echo "  docker logs -f nodo-2"
