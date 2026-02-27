#!/bin/bash
# ============================================================
#  setup-nodo2.sh
#  Configura nodo-2 completo cubriendo Partes 1, 2 y 3
#  IP: 192.168.100.20
# ============================================================
set -euo pipefail

MASTER_LOG="/var/log/nodo2-master.log"
mkdir -p /var/log
touch "$MASTER_LOG"

log()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO]  $*" | tee -a "$MASTER_LOG"; }
warn() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [WARN]  $*" | tee -a "$MASTER_LOG"; }

log "╔══════════════════════════════════════════════════╗"
log "║        NODO-2  |  SO-ACT-4  LAB SETUP           ║"
log "╚══════════════════════════════════════════════════╝"

# ════════════════════════════════════════════════════════════
#  PARTE 1 — Red y conectividad
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 1] Configuración de red ..."

NETLOG="/var/log/Part-1-network-setup.log"
{
  echo "=========================================="
  echo "  NODO-2 | Asignación de red"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""
  echo "--- ip address show ---"
  ip a
  echo ""
  echo "--- ip route show ---"
  ip route
  echo ""
  echo "--- /etc/hosts ---"
  cat /etc/hosts
  echo ""
  echo "--- Hostname ---"
  hostname -f 2>/dev/null || hostname
  echo ""
} > "$NETLOG" 2>&1
log "Red registrada en $NETLOG"

# Resolver nodos por nombre
grep -q "nodo-1" /etc/hosts || echo "192.168.100.10  nodo-1" >> /etc/hosts
grep -q "nodo-2" /etc/hosts || echo "192.168.100.20  nodo-2" >> /etc/hosts

# ── SSH (nodo-2 también tiene sshd) ─────────────────────────
log ">>> [PARTE 1] Iniciando OpenSSH Server ..."
mkdir -p /var/run/sshd
for key_type in rsa ecdsa ed25519; do
  [ -f "/etc/ssh/ssh_host_${key_type}_key" ] || \
    ssh-keygen -t "$key_type" -N "" -f "/etc/ssh/ssh_host_${key_type}_key" >> "$MASTER_LOG" 2>&1
done
/usr/sbin/sshd >> "$MASTER_LOG" 2>&1 || warn "SSHd ya corriendo"
log "SSH iniciado en puerto 22 (host: 2222)"

# ── Nginx básico en nodo-2 ───────────────────────────────────
log ">>> [PARTE 1] Iniciando Nginx en nodo-2 ..."
mkdir -p /var/www/html /var/log/nginx
cat > /var/www/html/index.html << 'EOF'
<!DOCTYPE html>
<html>
<head><title>Nodo-2 | SO-ACT-4 Lab</title></head>
<body>
  <h1>Nodo-2 activo</h1>
  <p>Servidor HTTP operativo — SO-ACT-4 Lab</p>
  <p>IP: 192.168.100.20</p>
</body>
</html>
EOF
nginx >> "$MASTER_LOG" 2>&1 || warn "Nginx ya corriendo"
log "Nginx HTTP iniciado en puerto 80"

# ── Esperar que nodo-1 esté disponible ─────────────────────
log ">>> Esperando que nodo-1 (192.168.100.10) esté disponible ..."
MAX_WAIT=60
WAITED=0
until curl -sf http://192.168.100.10 > /dev/null 2>&1; do
  sleep 3
  WAITED=$((WAITED+3))
  if [ "$WAITED" -ge "$MAX_WAIT" ]; then
    warn "nodo-1 no respondió en ${MAX_WAIT}s — continuando de todas formas"
    break
  fi
done
log "nodo-1 disponible (o timeout alcanzado)"

# ── Test de conectividad — Parte 1 ──────────────────────────
log ">>> [PARTE 1] Ejecutando pruebas de conectividad ..."
CONNLOG="/var/log/Part-1-test-connectivity.log"

{
  echo "=========================================="
  echo "  NODO-2 → NODO-1 | Test de Conectividad"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  echo "--- [1] Ping ICMP a nodo-1 (192.168.100.10) ---"
  ping -c 5 -W 2 192.168.100.10 || echo "PING FALLIDO"
  echo ""

  echo "--- [2] Ping a nodo-1 por nombre ---"
  ping -c 3 -W 2 nodo-1 || echo "PING POR NOMBRE FALLIDO"
  echo ""

  echo "--- [3] curl HTTP a nodo-1 ---"
  curl -v --max-time 10 http://192.168.100.10 || echo "HTTP FALLIDO"
  echo ""

  echo "--- [4] curl HTTP a nodo-1 (cabeceras) ---"
  curl -I --max-time 10 http://192.168.100.10 || echo "HTTP HEAD FALLIDO"
  echo ""

  echo "--- [5] Test de puerto SSH (22) en nodo-1 ---"
  nc -zv -w 5 192.168.100.10 22 || echo "SSH PORT CHECK FALLIDO"
  echo ""

  echo "--- [6] Test de puerto HTTP (80) en nodo-1 ---"
  nc -zv -w 5 192.168.100.10 80 || echo "HTTP PORT CHECK FALLIDO"
  echo ""

  echo "=========================================="
  echo "  Test de conectividad COMPLETADO"
  echo "  Fecha fin: $(date)"
  echo "=========================================="
} 2>&1 | tee "$CONNLOG"
log "Pruebas de conectividad registradas en $CONNLOG"

# ════════════════════════════════════════════════════════════
#  PARTE 2A — Firewall en nodo-2
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Configurando firewall iptables en nodo-2 ..."
FWLOG="/var/log/Part-2-firewall-rules.log"

{
  echo "=========================================="
  echo "  NODO-2 | Configuración Firewall iptables"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  iptables -F && iptables -X && iptables -Z

  # Política restrictiva
  iptables -P INPUT   DROP
  iptables -P FORWARD DROP
  iptables -P OUTPUT  ACCEPT

  iptables -A INPUT -i lo -j ACCEPT
  iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

  # SSH desde la red lab
  iptables -A INPUT -s 192.168.100.0/24 -p tcp --dport 22 \
    -m state --state NEW -j ACCEPT

  # HTTP
  iptables -A INPUT -p tcp --dport 80 -m state --state NEW -j ACCEPT

  # ICMP
  iptables -A INPUT -s 192.168.100.0/24 -p icmp \
    --icmp-type echo-request -j ACCEPT

  # LOG paquetes bloqueados
  iptables -A INPUT -j LOG \
    --log-prefix "IPTABLES-DROP: " \
    --log-level 4

  iptables -A INPUT -j DROP

  echo "--- Reglas de iptables aplicadas en nodo-2 ---"
  iptables -L -v -n --line-numbers
  echo ""
} 2>&1 | tee "$FWLOG"
log "Firewall nodo-2 registrado en $FWLOG"

# rsyslog para capturar drops de iptables
cat > /etc/rsyslog.d/10-iptables.conf << 'EOF'
:msg, contains, "IPTABLES-DROP" /var/log/Part-2-firewall-rules.log
& stop
EOF
rsyslogd >> "$MASTER_LOG" 2>&1 || warn "rsyslogd ya corriendo"

# ════════════════════════════════════════════════════════════
#  PARTE 2B — SSH con clave pública
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Generando par de claves SSH para nodo-2 ..."

mkdir -p /root/.ssh
chmod 700 /root/.ssh

if [ ! -f /root/.ssh/id_ed25519 ]; then
  ssh-keygen -t ed25519 -N "" -C "nodo-2@lab-so-act-4" \
    -f /root/.ssh/id_ed25519 >> "$MASTER_LOG" 2>&1
  log "Claves ED25519 generadas en /root/.ssh/id_ed25519"
fi

# Exportar clave pública al volumen compartido
if [ -d /root/ssh-keys ]; then
  cp /root/.ssh/id_ed25519.pub /root/ssh-keys/nodo2.pub 2>/dev/null || true
  log "Clave pública exportada a /root/ssh-keys/nodo2.pub"
fi

# Añadir clave de nodo-1 como autorizada (cuando esté disponible)
NODO1_PUBKEY="/root/ssh-keys/nodo1.pub"
MAX_KEY_WAIT=30
KEY_WAITED=0
while [ ! -f "$NODO1_PUBKEY" ]; do
  sleep 2
  KEY_WAITED=$((KEY_WAITED+2))
  [ "$KEY_WAITED" -ge "$MAX_KEY_WAIT" ] && warn "Clave de nodo-1 no encontrada en ${MAX_KEY_WAIT}s" && break
done

if [ -f "$NODO1_PUBKEY" ]; then
  cat "$NODO1_PUBKEY" >> /root/.ssh/authorized_keys
  chmod 600 /root/.ssh/authorized_keys
  log "Clave pública de nodo-1 añadida a authorized_keys"
fi

# ════════════════════════════════════════════════════════════
#  PARTE 2C — HTTPS: verificar acceso a nodo-1
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Verificando HTTPS en nodo-1 desde nodo-2 ..."
HTTPSLOG="/var/log/Part-2-https-access.log"

{
  echo "=========================================="
  echo "  NODO-2 → NODO-1 | Test HTTPS"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  echo "--- curl HTTPS (ignorar cert autofirmado) ---"
  curl -vk --max-time 15 https://192.168.100.10 2>&1 || echo "HTTPS aún no disponible"
  echo ""

  echo "--- Verificar certificado SSL ---"
  echo | openssl s_client -connect 192.168.100.10:443 \
    -showcerts 2>&1 || echo "SSL check fallido (nodo-1 puede no tener HTTPS aún)"
  echo ""
} 2>&1 | tee "$HTTPSLOG"
log "Test HTTPS registrado en $HTTPSLOG"

# ════════════════════════════════════════════════════════════
#  PARTE 2D — Escaneo Nmap nodo-2 → nodo-1
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Ejecutando escaneo nmap contra nodo-1 ..."
NMAPLOG="/var/log/Part-2-nmap-scan.log"

{
  echo "=========================================="
  echo "  NODO-2 → NODO-1 | Escaneo nmap"
  echo "  Objetivo: 192.168.100.10"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  echo "--- [1] Escaneo básico de puertos abiertos ---"
  nmap -sV -O --osscan-guess -T4 192.168.100.10 2>&1

  echo ""
  echo "--- [2] Escaneo de scripts de detección ---"
  nmap -sC -sV 192.168.100.10 2>&1

  echo ""
  echo "--- [3] Escaneo UDP de puertos comunes ---"
  nmap -sU --top-ports 20 192.168.100.10 2>&1 || echo "UDP scan requiere privilegios (puede fallar en contenedor)"

  echo ""
  echo "=========================================="
  echo "  Escaneo nmap COMPLETADO"
  echo "  Fecha fin: $(date)"
  echo "=========================================="
} 2>&1 | tee "$NMAPLOG"
log "Escaneo nmap registrado en $NMAPLOG"

# ════════════════════════════════════════════════════════════
#  PARTE 3A — Samba: montar share de nodo-1
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 3] Configurando cliente Samba ..."
SAMBALOG="/var/log/Part-3-samba-audit.log"

mkdir -p /mnt/samba-nodo1

{
  echo "=========================================="
  echo "  NODO-2 | Cliente Samba — Acceso a nodo-1"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  echo "--- Listado de shares en nodo-1 ---"
  smbclient -L //192.168.100.10 -U labuser%Lab@2026! -N 2>&1 || \
    echo "No se pudo listar shares (smbd puede estar iniciando)"

  echo ""
  echo "--- Acceder al share y listar archivos ---"
  smbclient //192.168.100.10/lab-share -U labuser%Lab@2026! \
    -c "ls; get README-LAB.txt /tmp/README-LAB-descargado.txt; quit" \
    2>&1 || echo "Acceso a share fallido (intentar después de que smbd esté activo en nodo-1)"

  echo ""
  if [ -f "/tmp/README-LAB-descargado.txt" ]; then
    echo "--- Contenido del archivo descargado ---"
    cat /tmp/README-LAB-descargado.txt
    echo ""
    echo "[OK] Descarga de archivo desde nodo-1 EXITOSA"
  else
    echo "[WARN] Archivo no descargado — smbd puede estar iniciando en nodo-1"
  fi

  echo ""
  echo "=========================================="
  echo "  Auditoría Samba cliente COMPLETADA"
  echo "  Fecha fin: $(date)"
  echo "=========================================="
} 2>&1 | tee "$SAMBALOG"
log "Auditoría Samba registrada en $SAMBALOG"

# ════════════════════════════════════════════════════════════
#  PARTE 3B — P2P con aria2c
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 3] Demo P2P con aria2c ..."
P2PLOG="/var/log/Part-3-p2p-transfer.log"

mkdir -p /srv/torrent /var/log

{
  echo "=========================================="
  echo "  NODO-2 | Transferencia P2P con aria2c"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  # Crear archivo de prueba local en nodo-2
  echo "Datos P2P — Nodo-2 — $(date)" > /srv/torrent/nodo2-data.txt

  echo "--- Simulación: descarga HTTP directa como protocolo P2P ---"
  echo "(aria2c puede descargar desde HTTP, FTP, y Magnet links)"
  echo ""

  echo "--- Descargando archivo desde nodo-1 via HTTP (simulando P2P) ---"
  aria2c \
    --dir=/srv/torrent \
    --out=downloaded-from-nodo1.html \
    --log=/var/log/Part-3-p2p-transfer.log \
    --log-level=info \
    http://192.168.100.10/index.html 2>&1 || {
      echo "[WARN] aria2c falló — intentando con curl como fallback"
      curl -v -o /srv/torrent/downloaded-from-nodo1.html \
        http://192.168.100.10/index.html 2>&1
    }

  echo ""
  echo "--- Archivos en /srv/torrent ---"
  ls -lh /srv/torrent/

  echo ""
  echo "=========================================="
  echo "  Transferencia P2P COMPLETADA"
  echo "  Fecha fin: $(date)"
  echo "=========================================="
} 2>&1 >> "$P2PLOG"

log "Transferencia P2P registrada en $P2PLOG"

# ════════════════════════════════════════════════════════════
#  RESUMEN FINAL en master log
# ════════════════════════════════════════════════════════════
log "=========================================="
log "  NODO-2 CONFIGURADO COMPLETAMENTE"
log "  Servicios activos:"
log "    - SSH :22 (host: 2222)"
log "    - HTTP :80 (host: 8081)"
log "  Logs generados:"
log "    /var/log/Part-1-network-setup.log"
log "    /var/log/Part-1-test-connectivity.log"
log "    /var/log/Part-2-firewall-rules.log"
log "    /var/log/Part-2-https-access.log"
log "    /var/log/Part-2-nmap-scan.log"
log "    /var/log/Part-3-samba-audit.log"
log "    /var/log/Part-3-p2p-transfer.log"
log "=========================================="

log "Contenedor activo. Entrando en modo supervisión..."
exec /bin/bash -c "
  MLOG=$MASTER_LOG
  while true; do
    pidof nginx > /dev/null 2>&1 || nginx >> \$MLOG 2>&1
    pidof sshd  > /dev/null 2>&1 || /usr/sbin/sshd >> \$MLOG 2>&1
    sleep 30
  done
"
