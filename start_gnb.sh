#!/bin/bash
# Lanzador del gNB — Ryzen 7 7435HS (laptop)
#
# Partición de CPUs:
#   0-3   → Open5GS NFs (systemd CPUAffinity=0-3)
#   4,6,8,10 → gNB exclusivo (isolcpus + nohz_full desde GRUB)
#   5,7,9,11-15 → kernel/IRQs/sistema

# Aplicar governor y EPP performance
echo performance | tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor > /dev/null
echo performance | tee /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference > /dev/null 2>&1
echo 1000 > /sys/module/usbcore/parameters/usbfs_memory_mb 2>/dev/null || true

# Lanzar gNB en los CPUs aislados (4,6,8,10)
# isolcpus garantiza que el kernel no pone nada más ahí
# nohz_full elimina los timer ticks cuando hay una sola tarea
exec chrt -f 98 taskset -c 4,6,8,10 gnb -c /home/alejo/gnb_b200.yaml
