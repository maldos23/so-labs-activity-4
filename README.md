# SO-ACT-4 — Laboratorio Cloud / DevOps / Ciberseguridad

**Objetivo:** Simular una red de dos nodos Ubuntu con Docker y Docker Compose, cubriendo diseño de red, seguridad, sistemas distribuidos y documentación.

---

## Estructura del proyecto

```
so-act-4/
├── Dockerfile                  # Imagen base Ubuntu compartida
├── docker-compose.yml          # Infraestructura: 2 nodos + red + volúmenes
├── nginx/
│   ├── nodo1-http.conf         # Nginx HTTP nodo-1
│   └── nodo1-https.conf        # Nginx HTTPS nodo-1 (cert autofirmado)
├── samba/
│   └── smb.conf                # Configuración Samba (Parte 3)
├── scripts/
│   ├── entrypoint.sh           # Entrypoint universal
│   ├── setup-nodo1.sh          # Configura nodo-1 (Partes 1-2-3)
│   ├── setup-nodo2.sh          # Configura nodo-2 (Partes 1-2-3)
│   └── extract-evidence.sh     # Extrae logs al directorio evidence/
├── ssh-keys/                   # Volumen compartido para claves SSH
├── torrent/                    # Directorio P2P aria2c
├── logs/
│   ├── nodo-1/                 # ← /var/log del contenedor nodo-1 (HOST)
│   └── nodo-2/                 # ← /var/log del contenedor nodo-2 (HOST)
└── evidence/                   # Generado por extract-evidence.sh
```

**Credenciales de acceso:**
- Root SSH: `root` / `Lab@2026!`
- Usuario Samba: `labuser` / `Lab@2026!`

---

## Inicio rápido

```bash
# 1. Dar permisos de ejecución a los scripts
chmod +x scripts/*.sh

# 2. Construir y levantar los contenedores
docker compose up --build -d

# 3. Seguir los logs de configuración en tiempo real
docker logs -f nodo-1
docker logs -f nodo-2

# 4. Verificar que los contenedores están activos
docker compose ps

# 5. Una vez listos (~60s), extraer evidencias al host
bash scripts/extract-evidence.sh
```

---

## ════════════════════════════════════════════════════════
## PARTE 1 — Diseño y Configuración de Red
## ════════════════════════════════════════════════════════

### 1.1 Infraestructura Docker

| Nodo    | IP Estática      | Puertos Host          | Rol principal          |
|---------|------------------|-----------------------|------------------------|
| nodo-1  | 192.168.100.10   | 2221(SSH), 8080(HTTP), 8443(HTTPS), 4451(Samba) | Servidor |
| nodo-2  | 192.168.100.20   | 2222(SSH), 8081(HTTP) | Cliente / Auditor      |

**Red Docker:** `lab-network` (bridge, subnet `192.168.100.0/24`, gateway `192.168.100.1`)

### 1.2 Teoría — Modelo OSI en contenedores Docker

En esta arquitectura de contenedores, cada capa del modelo OSI tiene una correspondencia directa:

| Capa OSI | Num. | Implementación en Docker | Rol en este lab |
|----------|------|--------------------------|-----------------|
| **Física**       | 1 | Interfaz virtual `veth` (par de tubos) creada por el driver bridge. El host conecta el par `veth` al bridge `lab-network` | Transmisión de bits entre el espacio de red del contenedor y el bridge del host |
| **Enlace de datos** | 2 | Bridge Linux (`docker0` o bridge personalizado) + direcciones MAC virtuales asignadas por Docker a cada interfaz `eth0` del contenedor | Control de acceso al medio, tramas Ethernet internas entre contenedores en la misma subnet |
| **Red**          | 3 | IPs estáticas asignadas vía IPAM en `docker-compose.yml` (`192.168.100.10/20`). Enrutamiento gestionado por el kernel Linux del host a través de las reglas de `iptables` y el bridge | Encaminamiento de paquetes IP entre nodo-1 y nodo-2 |
| **Transporte**   | 4 | Kernel Linux del host/contenedor (TCP/UDP). `iptables` opera aquí: filtra por puerto, protocolo y estado de conexión (`ESTABLISHED`, `NEW`) | Control de flujo, segmentación TCP para SSH y HTTP; reglas de firewall por puerto |
| **Sesión**       | 5 | Sesiones SSH (`sshd`), sesiones HTTP keep-alive, negociación TLS para HTTPS | Establecimiento, mantenimiento y cierre de conexiones SSH y HTTPS |
| **Presentación** | 6 | TLS 1.2/1.3 cifra los datos HTTP → HTTPS. Nginx maneja la desencriptación y la codificación de respuestas | Cifrado/descifrado, compresión, codificación de datos |
| **Aplicación**   | 7 | SSH (puerto 22), HTTP (puerto 80), HTTPS (puerto 443), SMB/Samba (puerto 445), aria2c (P2P HTTP) | Servicios que generan y consumen los datos del lab |

**Flujo de un paquete `ping` de nodo-2 a nodo-1:**
```
nodo-2 (192.168.100.20)
  └─ eth0 (veth) → Capa 2: trama Ethernet al bridge lab-network
     └─ bridge Linux → Capa 3: IP routing → 192.168.100.10
        └─ iptables FORWARD: revisa reglas NET_ADMIN → ACCEPT
           └─ eth0 del contenedor nodo-1 recibe el paquete
              └─ Capa 3/4: respuesta ICMP echo-reply
```

### 1.3 Log de red — Parte 1

El script `setup-nodo1.sh` y `setup-nodo2.sh` generan automáticamente:

```
/var/log/Part-1-network-setup.log   ← ip a + ip route + /etc/hosts
```

**Verificación desde el host:**
```bash
cat ./logs/nodo-1/Part-1-network-setup.log
cat ./logs/nodo-2/Part-1-network-setup.log
```

### 1.4 Instalar y levantar servicios (comandos manuales)

Si necesitas instalar/reiniciar manualmente:

```bash
# Acceder a nodo-1
docker exec -it nodo-1 bash

# Dentro del contenedor — Nginx
nginx -t                    # verificar config
nginx                       # iniciar
nginx -s reload             # recargar
nginx -s quit               # detener
curl -s http://localhost    # probar

# Dentro del contenedor — SSH
/usr/sbin/sshd              # iniciar
ps aux | grep sshd          # verificar
```

### 1.5 Pruebas de conectividad con log de evidencia

**Desde nodo-2 hacia nodo-1** (se ejecutan automáticamente en `setup-nodo2.sh`):

```bash
docker exec -it nodo-2 bash

# Ping — resultados se añaden a Part-1-test-connectivity.log
ping -c 5 192.168.100.10 | tee -a /var/log/Part-1-test-connectivity.log

# curl HTTP — resultado guardado
curl -v http://192.168.100.10 2>&1 | tee -a /var/log/Part-1-test-connectivity.log

# Comprobar puertos abiertos
nc -zv 192.168.100.10 22  2>&1 | tee -a /var/log/Part-1-test-connectivity.log
nc -zv 192.168.100.10 80  2>&1 | tee -a /var/log/Part-1-test-connectivity.log
nc -zv 192.168.100.10 443 2>&1 | tee -a /var/log/Part-1-test-connectivity.log
```

Verifica el log desde el host:
```bash
cat ./logs/nodo-2/Part-1-test-connectivity.log
```

---

## ════════════════════════════════════════════════════════
## PARTE 2 — Aplicación de Medidas de Seguridad
## ════════════════════════════════════════════════════════

### 2.1 Firewall con iptables (NET_ADMIN capability)

El `docker-compose.yml` incluye:
```yaml
cap_add:
  - NET_ADMIN   # permite manipular iptables dentro del contenedor
  - NET_RAW     # necesario para nmap y ping raw
```

**Reglas aplicadas automáticamente por `setup-nodo1.sh`:**

```bash
# Ver reglas activas dentro del contenedor
docker exec -it nodo-1 iptables -L -v -n --line-numbers

# Re-aplicar manualmente si es necesario
docker exec -it nodo-1 bash -c "
  iptables -F
  iptables -P INPUT DROP
  iptables -P FORWARD DROP
  iptables -P OUTPUT ACCEPT
  iptables -A INPUT -i lo -j ACCEPT
  iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
  iptables -A INPUT -s 192.168.100.0/24 -p tcp --dport 22 -j ACCEPT
  iptables -A INPUT -p tcp --dport 80 -j ACCEPT
  iptables -A INPUT -p tcp --dport 443 -j ACCEPT
  iptables -A INPUT -s 192.168.100.0/24 -p icmp --icmp-type echo-request -j ACCEPT
  # Regla LOG: registra paquetes bloqueados en /var/log/kern.log
  iptables -A INPUT -j LOG --log-prefix 'IPTABLES-DROP: ' --log-level 4
  iptables -A INPUT -j DROP
  # Guardar al log de evidencia
  iptables -L -v -n >> /var/log/Part-2-firewall-rules.log 2>&1
  echo 'Reglas guardadas: ' \$(date) >> /var/log/Part-2-firewall-rules.log
"
```

**Extraer paquetes bloqueados al log de evidencia:**
```bash
docker exec nodo-1 bash -c "
  grep 'IPTABLES-DROP' /var/log/kern.log >> /var/log/Part-2-firewall-rules.log 2>/dev/null
  dmesg | grep 'IPTABLES-DROP' >> /var/log/Part-2-firewall-rules.log 2>/dev/null
  echo 'Extracción realizada: '\$(date) >> /var/log/Part-2-firewall-rules.log
"
cat ./logs/nodo-1/Part-2-firewall-rules.log
```

### 2.2 SSH seguro con autenticación por clave pública

**Paso 1: Generar claves (automático en setup)**
```bash
# Ya generadas en /root/.ssh/id_ed25519 por setup-nodo1.sh y setup-nodo2.sh
# Verificar:
docker exec nodo-1 cat /root/.ssh/id_ed25519.pub
docker exec nodo-2 cat /root/.ssh/id_ed25519.pub
```

**Paso 2: Intercambiar claves entre nodos**
```bash
# Añadir clave de nodo-2 en nodo-1
docker exec nodo-1 bash -c "
  cat /root/ssh-keys/nodo2.pub >> /root/.ssh/authorized_keys
  chmod 600 /root/.ssh/authorized_keys
  echo 'Clave nodo-2 añadida: ' \$(date) >> /var/log/Part-2-ssh-login.log
"

# Añadir clave de nodo-1 en nodo-2
docker exec nodo-2 bash -c "
  cat /root/ssh-keys/nodo1.pub >> /root/.ssh/authorized_keys
  chmod 600 /root/.ssh/authorized_keys
  echo 'Clave nodo-1 añadida: ' \$(date) >> /var/log/Part-2-ssh-login.log
"
```

**Paso 3: Deshabilitar autenticación por contraseña**
```bash
docker exec nodo-1 bash -c "
  sed -i 's/^PasswordAuthentication yes/PasswordAuthentication no/' /etc/ssh/sshd_config
  sed -i 's/^#PasswordAuthentication yes/PasswordAuthentication no/' /etc/ssh/sshd_config
  grep -q 'LogLevel VERBOSE' /etc/ssh/sshd_config || echo 'LogLevel VERBOSE' >> /etc/ssh/sshd_config
  grep -q 'PubkeyAuthentication yes' /etc/ssh/sshd_config || echo 'PubkeyAuthentication yes' >> /etc/ssh/sshd_config
  kill -HUP \$(cat /var/run/sshd.pid 2>/dev/null) 2>/dev/null || pkill -HUP sshd
  echo 'sshd_config endurecido: ' \$(date) >> /var/log/Part-2-ssh-login.log
"
```

**Paso 4: Test de conexión SSH por clave**
```bash
# Desde el host, usando puerto 2221 (nodo-1)
ssh -i ./ssh-keys/nodo1_key -o StrictHostKeyChecking=no \
    -p 2221 root@localhost \
    "echo 'SSH con clave exitoso desde host' >> /var/log/Part-2-ssh-login.log && date"

# Desde nodo-2 hacia nodo-1 (conexión interna)
docker exec nodo-2 bash -c "
  ssh -i /root/.ssh/id_ed25519 \
      -o StrictHostKeyChecking=no \
      root@192.168.100.10 \
      'echo SSH-KEY-LOGIN-SUCCESS-\$(date) >> /var/log/Part-2-ssh-login.log'
"
```

**Extraer log de SSH exitosos:**
```bash
docker exec nodo-1 bash -c "
  {
    echo '=== Logins SSH exitosos === '
    echo 'Fecha: ' \$(date)
    grep -i 'Accepted\|session opened' /var/log/auth.log 2>/dev/null || \
    grep -i 'Accepted\|session opened' /var/log/Part-2-ssh-login.log 2>/dev/null || \
    echo '(sin registros todavía)'
  } >> /var/log/Part-2-ssh-login.log
"
cat ./logs/nodo-1/Part-2-ssh-login.log
```

### 2.3 HTTPS con certificado autofirmado

El certificado se genera en `setup-nodo1.sh`. Si necesitas regenerarlo:

```bash
docker exec nodo-1 bash -c "
  openssl req -x509 -nodes -days 365 \
    -newkey rsa:2048 \
    -keyout /etc/ssl/lab/nodo1.key \
    -out    /etc/ssl/lab/nodo1.crt \
    -subj '/C=MX/ST=Lab/L=SO-ACT-4/O=LabOrg/CN=nodo-1'
  echo 'Certificado regenerado: ' \$(date) >> /var/log/Part-2-https-access.log
  nginx -s reload
"
```

**Verificar HTTPS desde el host:**
```bash
# Acceder ignorando cert autofirmado
curl -vk https://localhost:8443 2>&1 | tee -a ./logs/nodo-1/Part-2-https-access.log

# Ver detalles del certificado
curl -vk --tls-max 1.2 https://localhost:8443 2>&1 | grep -A5 "SSL connection"

# Inspeccionar certificado
echo | openssl s_client -connect localhost:8443 2>&1 | openssl x509 -noout -text
```

**Verificar HTTPS desde nodo-2 (interno):**
```bash
docker exec nodo-2 bash -c "
  {
    echo '=== Test HTTPS desde nodo-2 === '
    echo 'Fecha: ' \$(date)
    curl -vk https://192.168.100.10 2>&1
  } >> /var/log/Part-2-https-access.log
"
cat ./logs/nodo-2/Part-2-https-access.log
```

**Nginx registra automáticamente los accesos HTTPS en:**
```
/var/log/Part-2-https-access.log    (definido en nginx/nodo1-https.conf)
```

### 2.4 Escaneo Nmap y vulnerabilidades

```bash
# Escaneo ejecutado automáticamente en setup-nodo2.sh
# Para re-ejecutar manualmente:
docker exec nodo-2 bash -c "
  {
    echo '=== Escaneo nmap nodo-2 → nodo-1 ==='
    echo 'Fecha: ' \$(date)
    nmap -sV -sC -T4 -O 192.168.100.10
  } 2>&1 > /var/log/Part-2-nmap-scan.log
"
cat ./logs/nodo-2/Part-2-nmap-scan.log
```

### 2.5 Vulnerabilidades teóricas y mitigaciones

| # | Vulnerabilidad | Descripción | Mitigación |
|---|----------------|-------------|------------|
| 1 | **SSH con contraseña habilitada** | Un atacante puede realizar brute-force sobre el puerto 22 si `PasswordAuthentication yes` está activo. En esta arquitectura, nodo-2 puede intentar miles de contraseñas contra nodo-1. | Deshabilitar `PasswordAuthentication no` en `sshd_config` (Parte 2B), usar solo claves ED25519, instalar `fail2ban` para bloquear IPs tras N intentos. |
| 2 | **Certificado autofirmado en HTTPS** | Un atacante en la red `lab-network` puede realizar un ataque MitM porque el cliente no puede verificar la identidad del servidor (no hay CA de confianza). `curl -k` indica que el cliente **ignora** la validación del certificado. | En producción: obtener certificado de una CA reconocida (Let's Encrypt via Certbot). En el lab: crear una CA local con `openssl ca` y distribuir el cert raíz a ambos nodos. |
| 3 | **Samba expuesto sin cifrado** | SMBv1/v2 sin cifrado transmite credenciales y datos en texto plano por la red. Un `tcpdump` desde cualquier contenedor podría capturar la contraseña de `labuser`. | Forzar SMB3 (`min protocol = SMB3`) en `smb.conf`, habilitar `smb encrypt = required`, restringir el share solo a la IP de nodo-2 con `hosts allow = 192.168.100.20`. |

---

## ════════════════════════════════════════════════════════
## PARTE 3 — Sistemas Distribuidos y P2P
## ════════════════════════════════════════════════════════

### 3.1 Samba: Sistema de Archivos Distribuido

**Transparencia en sistemas distribuidos:** En el contexto de Samba, la "transparencia" significa que nodo-2 puede **acceder y modificar archivos** ubicados físicamente en nodo-1 **sin saber** que están en otra máquina. El sistema de archivos distribuido oculta la ubicación real (transparencia de ubicación), el acceso a través de la red (transparencia de acceso) y la posible replicación de datos (transparencia de concurrencia).

**Comandos Samba en nodo-2:**
```bash
docker exec -it nodo-2 bash

# Listar recursos compartidos
smbclient -L //192.168.100.10 -U labuser%Lab@2026! 2>&1 | \
  tee -a /var/log/Part-3-samba-audit.log

# Acceder al share y descargar archivo
smbclient //192.168.100.10/lab-share -U labuser%Lab@2026! \
  -c "ls; get README-LAB.txt /tmp/README-descargado.txt; put /etc/hostname nodo2-hostname.txt; quit" \
  2>&1 | tee -a /var/log/Part-3-samba-audit.log

# Verificar descarga
cat /tmp/README-descargado.txt | tee -a /var/log/Part-3-samba-audit.log
```

**Montar el share via CIFS (persistente):**
```bash
docker exec nodo-2 bash -c "
  apt-get install -y cifs-utils -qq
  mkdir -p /mnt/samba-nodo1
  mount -t cifs //192.168.100.10/lab-share /mnt/samba-nodo1 \
    -o username=labuser,password=Lab@2026!,vers=3.0
  ls -la /mnt/samba-nodo1 | tee -a /var/log/Part-3-samba-audit.log
  echo 'Mount CIFS exitoso: ' \$(date) >> /var/log/Part-3-samba-audit.log
"
```

**Verificar auditoría Samba en nodo-1:**
```bash
cat ./logs/nodo-1/Part-3-samba-audit.log
# Los logs de acceso VFS aparecen en:
cat ./logs/nodo-1/samba/log.* 2>/dev/null || ls ./logs/nodo-1/samba/
```

### 3.2 P2P con aria2c

**aria2c** es un cliente de descarga multi-protocolo que soporta HTTP, FTP, BitTorrent y Metalink. En este lab simula un nodo P2P descargando desde nodo-1.

```bash
docker exec -it nodo-2 bash

# Descarga básica desde nodo-1 (HTTP como transporte P2P)
aria2c \
  --dir=/srv/torrent \
  --out=pagina-nodo1.html \
  --log=/var/log/Part-3-p2p-transfer.log \
  --log-level=info \
  --max-connection-per-server=4 \
  http://192.168.100.10/index.html 2>&1 | tee -a /var/log/Part-3-p2p-transfer.log

# Descarga múltiple (simula multiparte P2P)
aria2c \
  --dir=/srv/torrent \
  --log=/var/log/Part-3-p2p-transfer.log \
  --split=2 \
  --min-split-size=1K \
  http://192.168.100.10/index.html \
  http://192.168.100.10/health 2>&1 | tee -a /var/log/Part-3-p2p-transfer.log

# Verificar archivos descargados
ls -lh /srv/torrent/ | tee -a /var/log/Part-3-p2p-transfer.log
```

Verificar log desde host:
```bash
cat ./logs/nodo-2/Part-3-p2p-transfer.log
```

### 3.3 Reflexión: ventajas y desventajas

| Aspecto | Samba (Centralizado) | P2P (aria2c multi-fuente) |
|---------|----------------------|---------------------------|
| **Ventaja 1** | Administración centralizada: un solo `smb.conf` controla permisos y auditoría | Resistencia a fallos: si un nodo cae, la descarga continúa desde otros |
| **Ventaja 2** | Auditoría completa con VFS full_audit: queda registro de quién leyó/escribió qué | Escalabilidad: más nodos = más ancho de banda disponible |
| **Ventaja 3** | Integración nativa con permisos Unix/ACLs del sistema | Sin punto único de fallo: no depende de un servidor central |
| **Desventaja 1** | Punto único de fallo: si nodo-1 cae, nodo-2 pierde acceso al share | Difícil auditoría: rastrear qué nodo proveyó qué parte del archivo |
| **Desventaja 2** | Escalabilidad limitada: la capacidad máxima es la del servidor Samba | Consistencia: en P2P, garantizar integridad requiere checksums (hash) |
| **Observación en Docker** | Los volúmenes Docker añaden una capa extra de "transparencia": el host ve los archivos como suyos en `./logs/`, los contenedores los ven como `/var/log/` | En este lab, aria2c descarga desde un único nodo HTTP, pero su arquitectura multi-conexión ya muestra el principio de paralelismo P2P |

---

## ════════════════════════════════════════════════════════
## PARTE 4 — Documentación y Entrega
## ════════════════════════════════════════════════════════

### 4.1 Estructura del Informe Final

```
INFORME SO-ACT-4
├── 1. Introducción
│   ├── 1.1 Objetivo del laboratorio
│   ├── 1.2 Justificación del uso de Docker vs VMs
│   └── 1.3 Descripción de la topología
│
├── 2. Desarrollo
│   ├── 2.1 Parte 1: Red y conectividad
│   │   ├── Topología implementada (diagrama)
│   │   ├── docker-compose.yml comentado
│   │   └── Evidencia: Part-1-network-setup.log / Part-1-test-connectivity.log
│   ├── 2.2 Parte 2: Medidas de seguridad
│   │   ├── Reglas iptables aplicadas
│   │   ├── Configuración SSH endurecida
│   │   ├── Certificado SSL y HTTPS
│   │   └── Evidencias: Part-2-*.log
│   ├── 2.3 Parte 3: Sistemas distribuidos y P2P
│   │   ├── Configuración Samba y acceso
│   │   ├── Demo P2P con aria2c
│   │   └── Evidencias: Part-3-*.log
│   └── 2.4 Parte 4: Documentación
│
├── 3. Análisis
│   ├── 3.1 Análisis de red (Wireshark/tcpdump opcional)
│   ├── 3.2 Análisis de seguridad (resultados nmap)
│   ├── 3.3 Análisis de rendimiento distribuido
│   └── 3.4 Vulnerabilidades identificadas y mitigaciones
│
└── 4. Conclusiones
    ├── 4.1 Logros del laboratorio
    ├── 4.2 Docker vs VMs para laboratorios de seguridad
    └── 4.3 Aprendizajes y próximos pasos
```

### 4.2 Borrador de contenido por sección

#### 1. Introducción

> "El presente laboratorio implementa un entorno de red simulado mediante Docker y Docker Compose, reemplazando el uso de Máquinas Virtuales con el objetivo de reducir el consumo de recursos del host sin sacrificar la fidelidad de la simulación. Se desplegaron dos contenedores Ubuntu 22.04 (`nodo-1` y `nodo-2`) en una red bridge personalizada con IPs estáticas, diseñada para emular una subred LAN privada `192.168.100.0/24`. La elección de Docker se justifica por su capacidad de aislar procesos mediante namespaces de red, emular capabilities de red (`NET_ADMIN`, `NET_RAW`) necesarias para firewalls, y persistir todos los logs en el sistema de archivos del host mediante volúmenes."

#### 3. Análisis (fragmento)

> "El escaneo nmap ejecutado desde nodo-2 reveló los puertos 22 (SSH), 80 (HTTP) y 443 (HTTPS) abiertos en nodo-1, confirmando que las reglas de iptables permiten solo los servicios necesarios. Los intentos de conexión a puertos no habilitados (ej. 8080, 3306) fueron registrados por la regla `LOG` de iptables con el prefijo `IPTABLES-DROP`, visible en `/var/log/kern.log` y extraído a `Part-2-firewall-rules.log`. Esto demuestra el principio de *mínimo privilegio* aplicado a la capa de red."

#### 4. Conclusiones

> "Docker resultó ser una plataforma eficiente para laboratorios de redes y seguridad. La capacidad de usar `cap_add: NET_ADMIN` permite manipular iptables dentro del contenedor, replicando el comportamiento de un firewall en una VM. Los volúmenes de Docker garantizaron la persistencia de evidencias incluso después de reiniciar los contenedores, siendo esta característica crítica para la auditoría y la documentación del laboratorio."

### 4.3 Cómo extraer las evidencias para el informe

```bash
# 1. Ejecutar extractor de evidencias
bash scripts/extract-evidence.sh

# 2. Ver todos los logs disponibles
find ./logs -name "Part-*.log" | sort

# 3. Ver log específico
cat ./logs/nodo-1/Part-1-network-setup.log
cat ./logs/nodo-2/Part-1-test-connectivity.log
cat ./logs/nodo-1/Part-2-firewall-rules.log
cat ./logs/nodo-1/Part-2-https-access.log
cat ./logs/nodo-1/Part-2-ssh-login.log    # generado por extract-evidence.sh
cat ./logs/nodo-2/Part-2-nmap-scan.log
cat ./logs/nodo-1/Part-3-samba-audit.log
cat ./logs/nodo-2/Part-3-p2p-transfer.log

# 4. Ver todos los logs de un nodo en orden
for f in ./logs/nodo-1/Part-*.log; do
  echo ""; echo "══════════ $f ══════════"
  cat "$f"
done

# 5. Copiar evidencias a otro directorio para el informe
cp -r ./evidence/ ~/Desktop/SO-ACT-4-evidencias/
```

---

## Comandos de diagnóstico útiles

```bash
# Estado de los contenedores
docker compose ps
docker stats --no-stream

# Logs del sistema Docker (build, errores)
docker compose logs --tail=50 nodo-1
docker compose logs --tail=50 nodo-2

# Acceso interactivo
docker exec -it nodo-1 bash
docker exec -it nodo-2 bash

# Ver configuración de red Docker
docker network inspect so-act-4_lab-network

# Reiniciar desde cero (borra logs en contenedores, NO en host)
docker compose down
docker compose up --build -d

# tcpdump desde nodo-2 (monitoreo de red en tiempo real)
docker exec nodo-2 tcpdump -i eth0 -n -w /var/log/capture.pcap &
# Luego copiar al host:
cp ./logs/nodo-2/capture.pcap ~/Desktop/
```

---

## Tabla de archivos de evidencia

| Archivo | Nodo | Parte | Contenido |
|---------|------|-------|-----------|
| `Part-1-network-setup.log` | nodo-1, nodo-2 | 1 | `ip a`, `ip route`, `/etc/hosts` |
| `Part-1-test-connectivity.log` | nodo-2 | 1 | ping, curl, nc a nodo-1 |
| `Part-2-firewall-rules.log` | nodo-1, nodo-2 | 2 | reglas iptables + paquetes bloqueados |
| `Part-2-ssh-login.log` | nodo-1 | 2 | intentos SSH exitosos y fallidos |
| `Part-2-https-access.log` | nodo-1 | 2 | accessos HTTPS (nginx access_log) |
| `Part-2-nmap-scan.log` | nodo-2 | 2 | resultado del escaneo nmap |
| `Part-3-samba-audit.log` | nodo-1, nodo-2 | 3 | operaciones Samba (VFS audit) |
| `Part-3-p2p-transfer.log` | nodo-2 | 3 | log de descarga aria2c |
| `nodo1-master.log` | nodo-1 | todos | log maestro de setup nodo-1 |
| `nodo2-master.log` | nodo-2 | todos | log maestro de setup nodo-2 |
