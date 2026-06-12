# Plan de Verificación con Hardware — Red 5G SA
# Notas basadas en sesión de depuración previa

---

## PASO 1 - Verificar detección del B200

```bash
uhd_find_devices
uhd_usrp_probe
```

**NOTA (sesión previa):** El B200 inicia en USB 2.0 la primera vez que se conecta tras
un reboot porque el firmware FPGA aún no está cargado. Cuando el gNB lo inicializa,
recarga el firmware y reconecta a USB 3.0 automáticamente. Es normal ver el mensaje:
"Operating over USB 2." la primera vez. Al segundo arranque del gNB ya dice USB 3.

Si el B200 no cambia a USB 3.0: el cable es el problema (necesita cable USB 3.0
Micro-B específico, no el estándar).

---

## PASO 2 - Arrancar el gNB

```bash
sudo bash ~/start_5g.sh gnb
```

O manualmente con monitoreo de errores RF:
```bash
sudo taskset -c 4,6,8,10 chrt -f 99 gnb -c ~/gnb_b200.yaml
```

**NOTA (sesión previa):** Los warnings de "Real-time failure in RF: underflow" son
normales en pequeñas ráfagas ocasionales con el kernel lowlatency + isolcpus.
Si son continuos (más de 5 por segundo), indica problema real de rendimiento.
El gnb_b200.yaml usa 15 MHz (srate=15.36) en lugar de 20 MHz por estabilidad con USB.
Para usar 20 MHz con cable USB 3.0 bueno: cambiar srate a 23.04 y channel_bandwidth_MHz a 20
y eliminar la sección pucch del config.

---

## PASO 3 - Verificar registro del gNB en AMF

```bash
sudo tail -f /var/log/open5gs/amf.log
```

**Mensajes esperados:**
```
gNB-N2 accepted[127.0.0.1] in master_sm module
[Added] Number of gNBs is now 1
gNB-N2[127.0.0.1] max_num_of_ostreams : 30
```

**NOTA (sesión previa):** El gNB_b200.yaml ya tiene PLMN 00101 y el AMF/NRF
también están configurados con PLMN 001/01. Esta fue la causa principal de
fallo de autenticación descubierta durante la sesión — ya está corregida.

---

## PASO 4 - Conectar el teléfono

**Secuencia esperada en amf.log si el teléfono soporta 5G SA:**
```
InitialUEMessage
Registration request
[SUCI decoded → IMSI: 001010123456789]
Authentication Request/Response
Security Mode Command/Complete
Registration Accept
PDU Session Establishment Accept
```

**NOTA CRÍTICA (sesión previa):** Con el OnePlus Nord CE 2 Lite 5G nunca se
observó ningún mensaje en los logs — ni siquiera InitialUEMessage. El teléfono
mostraba la red en el escaneo pero no enviaba PRACH. Diagnóstico: probable soporte
solo 5G NSA (no SA). Para confirmar SA en cualquier teléfono Android:
   - Marcar *#*#4636#*#* → Phone Information → "Set preferred network type"
   - Buscar opción "NR ONLY" o "5G SA" explícitamente en el dropdown

**Si falla Authentication:** verificar en MongoDB que el suscriptor tiene todos los campos:
```bash
mongosh open5gs --eval "printjson(db.subscribers.findOne({imsi:'001010123456789'}).security)"
```
Debe tener: k, amf, opc, sqn (todos presentes). Si falta sqn:
```bash
mongosh open5gs --eval "db.subscribers.updateOne({imsi:'001010123456789'}, {\$set: {'security.sqn': '000000000000'}})"
```

---

## PASO 5 - Verificar conectividad de datos

```bash
# IP asignada al UE:
sudo journalctl -u open5gs-smfd | grep "UE IP"

# Ping desde PC al UE:
ping <IP_UE>

# iperf3 en PC:
iperf3 -s
```

**NOTA:** El throughput esperado con 15 MHz y B200 en lab es 15-25 Mbps DL.
Con 20 MHz (cable USB 3.0 correcto) puede llegar a 40-50 Mbps.

---

## PASO 6 - Métricas de radio en gNB

La tabla de métricas de srsRAN aparece en stdout del gNB cada segundo **solo cuando
hay un UE conectado**. Ejemplo de salida normal:

```
          -----------------DL----------------|-----UL----
pci rnti  cqi  ri  mcs  brate   ok  nok  (%) | pusch  rsrp
  1 4601   15   1   27   25Mbps 143    0   0% |  27.1   -70
```

Valores de referencia para entorno de laboratorio (distancia < 2m):
- cqi: 12-15 (excelente señal)
- mcs: > 20 (modulación alta)
- nok%: < 5% (pocos errores)
- rsrp: -60 a -80 dBm (señal fuerte)

Si cqi < 7: aumentar tx_gain hasta 70 en gnb_b200.yaml.
Si nok% > 20%: reducir distancia al B200 o bajar tx_gain (saturación por cercanía).

---

## PASO 7 - Captura Wireshark

```bash
# Iniciar antes de conectar el teléfono:
sudo tcpdump -i any -w captura_hardware.pcap \
  "sctp or udp port 2152 or udp port 8805"
```

**Filtros útiles en Wireshark para el análisis:**
- `ngap`          → mensajes N2 entre gNB y AMF (registro, autenticación)
- `nas-5gs`       → mensajes NAS del UE (Registration Request/Accept)
- `pfcp`          → sesiones entre SMF y UPF (establecimiento PDU session)
- `gtp`           → tráfico de usuario encapsulado en GTP-U (datos reales)

**Evidencia mínima para proyecto universitario:**
1. NAS Registration Request (del UE)
2. NAS Authentication Request/Response
3. NAS Registration Accept
4. PFCP Session Establishment
5. GTP-U con tráfico real (ping o HTTP)

---

## Comandos de inicio/parada rápida

```bash
# Arrancar todo (con B200 conectado):
sudo bash ~/start_5g.sh gnb

# Arrancar simulación software (sin B200):
sudo bash ~/start_5g.sh ueransim

# Detener todo:
sudo bash ~/stop_5g.sh
```
