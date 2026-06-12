#!/bin/bash
# Script de parada completa de la red 5G SA

echo "[1/4] Deteniendo procesos radio..."
killall -9 nr-gnb nr-ue gnb 2>/dev/null && echo "   Procesos radio detenidos" || echo "   No había procesos radio"

echo "[2/4] Deteniendo Open5GS..."
systemctl stop open5gs-amfd open5gs-smfd open5gs-upfd open5gs-nrfd \
  open5gs-scpd open5gs-ausfd open5gs-udmd open5gs-udrd open5gs-pcfd \
  open5gs-nssfd open5gs-bsfd open5gs-webui open5gs-hssd open5gs-mmed \
  open5gs-pcrfd open5gs-seppd open5gs-sgwcd open5gs-sgwud 2>/dev/null
echo "   Open5GS detenido"

echo "[3/4] Limpiando red..."
for iface in $(ip link show | grep uesimtun | awk -F: '{print $2}' | tr -d ' '); do
  ip link delete "$iface" 2>/dev/null
done
ip link delete ogstun 2>/dev/null || true
ip rule list | grep rt_uesimtun | awk '{print $1}' | tr -d ':' | while read pref; do
  ip rule del pref $pref 2>/dev/null
done
iptables -t nat -D POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE 2>/dev/null || true
iptables -D FORWARD -s 10.45.0.0/16 -j ACCEPT 2>/dev/null || true
iptables -D FORWARD -d 10.45.0.0/16 -j ACCEPT 2>/dev/null || true
echo "   Red limpia"

echo "[4/4] Restaurando CPU governor..."
for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
  echo powersave | tee "$cpu" > /dev/null 2>&1
done
echo "   CPU powersave restaurado"

echo ""
echo "Sistema completamente detenido ✓"
