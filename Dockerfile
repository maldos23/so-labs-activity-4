# ============================================================
#  Imagen base compartida para nodo-1 y nodo-2
#  SO-ACT-4 | Cloud/DevOps/Cybersecurity Lab
# ============================================================
FROM ubuntu:22.04

LABEL maintainer="lab-so-act-4"

# Evitar prompts interactivos durante instalación
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=America/Mexico_City

# ── Actualización y paquetes esenciales ─────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    # Red
    iproute2 \
    iputils-ping \
    net-tools \
    curl \
    wget \
    nmap \
    netcat-openbsd \
    # Servicios
    openssh-server \
    nginx \
    openssl \
    # Firewall
    iptables \
    iptables-persistent \
    ufw \
    # Sistema distribuido
    samba \
    samba-common-bin \
    nfs-kernel-server \
    nfs-common \
    # P2P
    aria2 \
    transmission-cli \
    # Utilidades
    vim \
    nano \
    less \
    htop \
    rsyslog \
    logrotate \
    sudo \
    gnupg \
    lsof \
    procps \
    tzdata \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# ── Directorio de logs garantizado ──────────────────────────
RUN mkdir -p /var/log /var/run/sshd /root/.ssh

# ── SSH: configuración base segura ──────────────────────────
RUN echo "PermitRootLogin yes" >> /etc/ssh/sshd_config && \
    echo "PasswordAuthentication yes"  >> /etc/ssh/sshd_config && \
    echo "LogLevel VERBOSE"            >> /etc/ssh/sshd_config && \
    echo "SyslogFacility AUTH"         >> /etc/ssh/sshd_config && \
    echo "UsePrivilegeSeparation yes"  >> /etc/ssh/sshd_config

# Contrasena root para acceso inicial (se deshabilita en Parte 2)
RUN echo "root:Lab@2026!" | chpasswd

# ── Rsyslog: habilitar para capturar logs del kernel ─────────
RUN sed -i 's/#module(load="imklog")/module(load="imklog")/' /etc/rsyslog.conf || true

# ── Scripts de configuración ────────────────────────────────
COPY scripts/entrypoint.sh    /usr/local/bin/entrypoint.sh
COPY scripts/setup-nodo1.sh   /usr/local/bin/setup-nodo1.sh
COPY scripts/setup-nodo2.sh   /usr/local/bin/setup-nodo2.sh
COPY scripts/extract-evidence.sh /usr/local/bin/extract-evidence.sh
RUN chmod +x /usr/local/bin/entrypoint.sh \
             /usr/local/bin/setup-nodo1.sh \
             /usr/local/bin/setup-nodo2.sh \
             /usr/local/bin/extract-evidence.sh

EXPOSE 22 80 443 445 139

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
