#!/bin/bash
# Script de arranque completo de la red 5G SA
# Uso: sudo bash start_5g.sh [gnb|ueransim|all]
# - gnb:       arranca Open5GS + gNB real con B200 (requiere SDR conectado)
# - ueransim:  arranca Open5GS + UERANSIM (sin SDR, para pruebas)
# - all:       igual que gnb (defecto)

set -e
MODE=${1:-gnb}

# --- Configuración de rendimiento ---
echo "[1/5] Configurando CPU y sistema..."
for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
  echo performance | tee "$cpu" > /dev/null 2>&1
done
for cpu in /sys/devices/system/cpu/cpu*/cpuidle/; do
  echo 1 | tee "${cpu}state2/disable" > /dev/null 2>&1
  echo 1 | tee "${cpu}state3/disable" > /dev/null 2>&1
done
bash -c 'echo 0 > /sys/module/drm_kms_helper/parameters/poll' 2>/dev/null || true
# Mover IRQ USB a CPU1
bash -c 'echo 2 > /proc/irq/41/smp_affinity' 2>/dev/null || true
echo "   CPU performance governor activado, C-states deshabilitados"

# --- Open5GS Core ---
echo "[2/5] Arrancando Open5GS Core..."
systemctl start open5gs-nrfd open5gs-scpd
sleep 3
systemctl start open5gs-ausfd open5gs-udmd open5gs-udrd \
            open5gs-pcfd open5gs-nssfd open5gs-bsfd
sleep 2
systemctl start open5gs-amfd open5gs-smfd open5gs-upfd
sleep 3

# Verificar UDR (a veces falla si MongoDB tarda)
if ! systemctl is-active --quiet open5gs-udrd; then
  echo "   UDR no arrancó, reintentando..."
  systemctl restart open5gs-udrd
  sleep 3
fi

echo "   Open5GS activo: $(systemctl is-active open5gs-amfd)"

# --- Red: ogstun + NAT ---
echo "[3/5] Configurando red (ogstun + NAT)..."
ip tuntap add name ogstun mode tun 2>/dev/null || true
ip addr add 10.45.0.1/16 dev ogstun 2>/dev/null || true
ip addr add 2001:db8:cafe::1/48 dev ogstun 2>/dev/null || true
ip link set ogstun up
sysctl -qw net.ipv4.ip_forward=1
iptables -t nat -C POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE 2>/dev/null || \
  iptables -t nat -A POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE
echo "   ogstun UP, NAT activo"

# --- Radio ---
echo "[4/5] Arrancando radio ($MODE)..."
if [ "$MODE" = "ueransim" ]; then
  killall -9 nr-gnb nr-ue 2>/dev/null; sleep 2
  ~/UERANSIM/build/nr-gnb -c ~/UERANSIM/config/open5gs-gnb.yaml > /tmp/ueransim-gnb.log 2>&1 &
  echo "   UERANSIM gNB arrancado (PID $!)"
  sleep 3
  ~/UERANSIM/build/nr-ue -c ~/UERANSIM/config/open5gs-ue.yaml > /tmp/ueransim-ue.log 2>&1 &
  UE_PID=$!
  echo "   UERANSIM UE arrancado (PID $UE_PID)"
  sleep 8
  if grep -q 'Registration is successful' /tmp/ueransim-ue.log 2>/dev/null; then
    IP=$(grep 'TUN interface' /tmp/ueransim-ue.log | grep -o '10\.45\.[0-9.]*')
    echo "   ✓ UE REGISTRADO — IP: $IP"
  else
    echo "   ✗ Registro fallido — revisa: tail /tmp/ueransim-ue.log"
  fi
else
  # gNB real con B200
  if ! uhd_find_devices 2>/dev/null | grep -q 'B200'; then
    echo "   ERROR: B200 no detectado. Conecta el SDR y reintenta."
    exit 1
  fi
  echo "   B200 detectado"
  taskset -c 4,6,8,10 chrt -f 99 gnb -c /home/alejo/gnb_b200.yaml &
  GNB_PID=$!
  echo "   srsRAN gNB arrancado (PID $GNB_PID)"
  sleep 8
  if grep -q 'Connected to AMF' /tmp/gnb.log 2>/dev/null; then
    echo "   ✓ gNB conectado al AMF"
  else
    echo "   ✗ gNB no conectó — revisa: tail /tmp/gnb.log"
  fi
fi

echo "[5/5] Sistema listo."
echo ""
echo "  Logs Open5GS:  sudo journalctl -fu open5gs-amfd"
echo "  Log gNB:       tail -f /tmp/gnb.log"
if [ "$MODE" = "ueransim" ]; then
  echo "  Log UE:        tail -f /tmp/ueransim-ue.log"
  echo "  Test internet: ping 8.8.8.8"
fi
