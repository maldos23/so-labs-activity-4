#!/bin/bash
# ============================================================
#  setup-nodo1.sh
#  Configura nodo-1 completo cubriendo Partes 1, 2 y 3
#  IP: 192.168.100.10
# ============================================================
set -euo pipefail

# ── Colores para salida ──────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

# ── Función de log unificada ─────────────────────────────────
MASTER_LOG="/var/log/nodo1-master.log"
mkdir -p /var/log
touch "$MASTER_LOG"

log()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO]  $*" | tee -a "$MASTER_LOG"; }
warn() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [WARN]  $*" | tee -a "$MASTER_LOG"; }
err()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] $*" | tee -a "$MASTER_LOG"; }

log "╔══════════════════════════════════════════════════╗"
log "║        NODO-1  |  SO-ACT-4  LAB SETUP           ║"
log "╚══════════════════════════════════════════════════╝"

# ════════════════════════════════════════════════════════════
#  PARTE 1 — Red y conectividad
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 1] Configuración de red ..."

# Registro de interfaces y direcciones IP
NETLOG="/var/log/Part-1-network-setup.log"
{
  echo "=========================================="
  echo "  NODO-1 | Asignación de red"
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

# Agregar entradas /etc/hosts para resolución sencilla
grep -q "nodo-2" /etc/hosts || echo "192.168.100.20  nodo-2" >> /etc/hosts
grep -q "nodo-1" /etc/hosts || echo "192.168.100.10  nodo-1" >> /etc/hosts
log "Entradas /etc/hosts configuradas"

# ── Nginx HTTP (Parte 1) ────────────────────────────────────
log ">>> [PARTE 1] Iniciando Nginx (HTTP) ..."
mkdir -p /var/www/html /var/log/nginx

# Página de prueba
cat > /var/www/html/index.html << 'EOF'
<!DOCTYPE html>
<html>
<head><title>Nodo-1 | SO-ACT-4 Lab</title></head>
<body>
  <h1>Nodo-1 activo</h1>
  <p>Servidor HTTP operativo — SO-ACT-4 Lab</p>
  <p>IP: 192.168.100.10</p>
</body>
</html>
EOF

# Activar sitio HTTP
if [ -f /etc/nginx/sites-available/default ]; then
    ln -sf /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default 2>/dev/null || true
fi

nginx -t >> "$MASTER_LOG" 2>&1 && nginx >> "$MASTER_LOG" 2>&1 || warn "Nginx ya estaba corriendo o falló: revisar master.log"
log "Nginx HTTP iniciado en puerto 80"

# ── SSH (Parte 1) ────────────────────────────────────────────
log ">>> [PARTE 1] Iniciando OpenSSH Server ..."
mkdir -p /var/run/sshd /var/log
# Generar claves del host si no existen
for key_type in rsa ecdsa ed25519; do
  [ -f "/etc/ssh/ssh_host_${key_type}_key" ] || \
    ssh-keygen -t "$key_type" -N "" -f "/etc/ssh/ssh_host_${key_type}_key" >> "$MASTER_LOG" 2>&1
done

/usr/sbin/sshd >> "$MASTER_LOG" 2>&1 || warn "SSHd ya estaba corriendo"
log "SSH iniciado en puerto 22 (host: 2221)"

# ════════════════════════════════════════════════════════════
#  PARTE 2A — Firewall (iptables con LOG)
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Configurando reglas de firewall iptables ..."
FWLOG="/var/log/Part-2-firewall-rules.log"

{
  echo "=========================================="
  echo "  NODO-1 | Configuración Firewall iptables"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""

  # Limpiar reglas existentes
  iptables -F
  iptables -X
  iptables -Z

  # ── Política por defecto ──────────────────────────────────
  iptables -P INPUT   DROP
  iptables -P FORWARD DROP
  iptables -P OUTPUT  ACCEPT

  # ── Permitir loopback ────────────────────────────────────
  iptables -A INPUT -i lo -j ACCEPT

  # ── Conexiones establecidas / relacionadas ────────────────
  iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

  # ── Permitir SSH desde red lab ────────────────────────────
  iptables -A INPUT -s 192.168.100.0/24 -p tcp --dport 22 \
    -m state --state NEW -j ACCEPT

  # ── Permitir HTTP ─────────────────────────────────────────
  iptables -A INPUT -p tcp --dport 80 \
    -m state --state NEW -j ACCEPT

  # ── Permitir HTTPS ────────────────────────────────────────
  iptables -A INPUT -p tcp --dport 443 \
    -m state --state NEW -j ACCEPT

  # ── Permitir Samba (solo desde red lab) ──────────────────
  iptables -A INPUT -s 192.168.100.0/24 -p tcp --dport 445 -j ACCEPT
  iptables -A INPUT -s 192.168.100.0/24 -p tcp --dport 139 -j ACCEPT

  # ── ICMP (ping) — permitir desde red lab ─────────────────
  iptables -A INPUT -s 192.168.100.0/24 -p icmp \
    --icmp-type echo-request -j ACCEPT

  # ── REGLA LOG: registrar paquetes BLOQUEADOS (antes de DROP)
  iptables -A INPUT -j LOG \
    --log-prefix "IPTABLES-DROP: " \
    --log-level 4

  # ── DROP final para todo lo demás ────────────────────────
  iptables -A INPUT -j DROP

  echo "--- Reglas de iptables aplicadas ---"
  iptables -L -v -n --line-numbers
  echo ""
  echo "--- Políticas por defecto ---"
  iptables -L FORWARD -v -n
  iptables -L OUTPUT  -v -n
} 2>&1 | tee "$FWLOG"

log "Reglas de firewall registradas en $FWLOG"

# Rsyslog: dirigir los mensajes del kernel (LOG de iptables) a un archivo
cat > /etc/rsyslog.d/10-iptables.conf << 'EOF'
:msg, contains, "IPTABLES-DROP" /var/log/Part-2-firewall-rules.log
& stop
EOF

# Iniciar rsyslog para capturar logs del firewall
rsyslogd >> "$MASTER_LOG" 2>&1 || warn "rsyslogd ya corre o no disponible"
log "rsyslog configurado para capturar logs iptables"

# ════════════════════════════════════════════════════════════
#  PARTE 2B — SSH seguro con clave pública
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Generando par de claves SSH para nodo-1 ..."

mkdir -p /root/.ssh
chmod 700 /root/.ssh

if [ ! -f /root/.ssh/id_ed25519 ]; then
  ssh-keygen -t ed25519 -N "" -C "nodo-1@lab-so-act-4" \
    -f /root/.ssh/id_ed25519 >> "$MASTER_LOG" 2>&1
  log "Par de claves ED25519 generado: /root/.ssh/id_ed25519"
else
  log "Claves SSH existentes — omitiendo generación"
fi

# Copiar clave pública al directorio compartido (ssh-keys volume)
if [ -d /root/ssh-keys ]; then
  cp /root/.ssh/id_ed25519.pub /root/ssh-keys/nodo1.pub 2>/dev/null || true
  log "Clave pública copiada a /root/ssh-keys/nodo1.pub"
fi

# Añadir la propia clave como authorized (base)
cat /root/.ssh/id_ed25519.pub >> /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys

# ════════════════════════════════════════════════════════════
#  PARTE 2C — HTTPS con certificado autofirmado (OpenSSL)
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 2] Generando certificado SSL autofirmado ..."

SSL_DIR="/etc/ssl/lab"
mkdir -p "$SSL_DIR"

openssl req -x509 -nodes -days 365 \
  -newkey rsa:2048 \
  -keyout  "$SSL_DIR/nodo1.key" \
  -out     "$SSL_DIR/nodo1.crt" \
  -subj "/C=MX/ST=Lab/L=SO-ACT-4/O=LabOrg/CN=nodo-1" \
  >> "$MASTER_LOG" 2>&1

log "Certificado generado: $SSL_DIR/nodo1.crt | Clave: $SSL_DIR/nodo1.key"

# Activar sitio HTTPS en Nginx
ln -sf /etc/nginx/sites-available/https /etc/nginx/sites-enabled/https 2>/dev/null || true

nginx -s reload >> "$MASTER_LOG" 2>&1 || warn "No se pudo recargar nginx (puede ser la primera ejecución)"
log "Nginx recargado con config HTTPS"

# ════════════════════════════════════════════════════════════
#  PARTE 3 — Samba (sistema de archivos distribuido)
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 3] Configurando Samba ..."

# Crear directorio compartido
mkdir -p /srv/samba/share
chmod 0777 /srv/samba/share

# Crear archivo de prueba en el share
cat > /srv/samba/share/README-LAB.txt << 'EOF'
===========================================
  Archivo compartido de prueba — SO-ACT-4
  Nodo-1 → Nodo-2 via Samba (SMB)
  Fecha: $(date)
===========================================

Este archivo demuestra que el sistema de archivos
distribuido Samba está funcionando correctamente.

Accede desde nodo-2 con:
  smbclient //192.168.100.10/lab-share -U labuser%Lab@2026!
EOF

# Usuario de Samba
id labuser &>/dev/null || useradd -m -s /bin/bash labuser
echo "labuser:Lab@2026!" | chpasswd
(echo "Lab@2026!"; echo "Lab@2026!") | smbpasswd -s -a labuser >> "$MASTER_LOG" 2>&1 || warn "smbpasswd falló"

# Iniciar Samba
service smbd start >> "$MASTER_LOG" 2>&1 || nmbd >> "$MASTER_LOG" 2>/dev/null &
smbd --daemon >> "$MASTER_LOG" 2>&1 || warn "smbd ya corre"
nmbd --daemon >> "$MASTER_LOG" 2>&1 || warn "nmbd ya corre"

# Registro de auditoría de Samba → Part-3 
SAMBALOG="/var/log/Part-3-samba-audit.log"
{
  echo "=========================================="
  echo "  NODO-1 | Samba Audit Log"
  echo "  Fecha: $(date)"
  echo "=========================================="
  echo ""
  echo "--- Configuración activa de Samba ---"
  testparm -s 2>&1
  echo ""
  echo "--- Estado del servicio smbd ---"
  pidof smbd && echo "smbd: CORRIENDO" || echo "smbd: DETENIDO"
  echo ""
} > "$SAMBALOG" 2>&1
log "Configuración Samba registrada en $SAMBALOG"

# ════════════════════════════════════════════════════════════
#  PARTE 3B — Archivo .torrent de prueba (P2P)
# ════════════════════════════════════════════════════════════
log ">>> [PARTE 3] Preparando archivo P2P de prueba ..."

mkdir -p /srv/torrent
cat > /srv/torrent/test-data.txt << 'EOF'
========================================
  Datos de prueba P2P — SO-ACT-4 Lab
  Nodo origen: nodo-1 (192.168.100.10)
  Fecha: generado al inicio del contenedor
========================================

Este archivo simula datos compartidos en un sistema P2P.
Distribuido via aria2c.
EOF

log "Archivo de prueba P2P creado en /srv/torrent/test-data.txt"

# ════════════════════════════════════════════════════════════
#  RESUMEN FINAL
# ════════════════════════════════════════════════════════════
log "=========================================="
log "  NODO-1 CONFIGURADO COMPLETAMENTE"
log "  Servicios activos:"
log "    - SSH   :22  (host: 2221)"
log "    - HTTP  :80  (host: 8080)"
log "    - HTTPS :443 (host: 8443)"
log "    - Samba :445 (host: 4451)"
log "  Logs disponibles en /var/log/"
log "=========================================="

# Mantener contenedor vivo
log "Contenedor activo. Entrando en modo supervisión..."
exec /bin/bash -c "
  while true; do
    # Supervisar y restartar servicios si mueren
    pidof nginx   > /dev/null 2>&1 || nginx   >> $MASTER_LOG 2>&1
    pidof sshd    > /dev/null 2>&1 || /usr/sbin/sshd >> $MASTER_LOG 2>&1
    pidof smbd    > /dev/null 2>&1 || smbd --daemon >> $MASTER_LOG 2>&1
    sleep 30
  done
"
