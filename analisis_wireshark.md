# Análisis de Tramas Wireshark — Red 5G SA

Captura realizada sobre la sesión 5G SA activa con el UE (OnePlus Nord CE 2 Lite) conectado.  
Archivo: `/tmp/captura_5g.pcap` | Duración: 139.9 segundos | Filtro: SCTP, GTP-U (UDP/2152), PFCP (UDP/8805), ICMP

---

## 1. Resumen de la captura

| Métrica | Valor |
|---|---|
| Duración total | 139.9 segundos |
| Frames totales capturados | 1,914 |
| Bytes totales | 608,231 bytes (594 KB) |
| Tramas plano de usuario (GTP-U) | 1,378 frames / 554,955 bytes |
| Tramas plano de control (SCTP) | 342 frames |
| Tramas gestión de sesión (PFCP) | 152 frames |

---

## 2. Distribución de protocolos

```
Capa de transporte:
  ┌─────────────────────────────────────────────────────────────┐
  │  UDP    80.0%  (1530 frames)  → GTP-U + PFCP               │
  │  SCTP   17.9%  ( 342 frames)  → NGAP (N2) + Diameter        │
  │  ICMP    2.2%  (  42 frames)  → Ping al UE                  │
  └─────────────────────────────────────────────────────────────┘

Dentro de GTP-U (plano de usuario, tráfico real del UE):
  ┌─────────────────────────────────────────────────────────────┐
  │  TCP/TLS  94.5%  (1302 frames)  → HTTPS navegación          │
  │  UDP/QUIC  2.6%  (  36 frames)  → QUIC (Google services)    │
  │  ICMP      2.9%  (  40 frames)  → Ping test PC→UE           │
  └─────────────────────────────────────────────────────────────┘
```

---

## 3. Interfaces de red 5G en la captura

La arquitectura 5G SA define interfaces específicas entre las funciones de red. Cada una tiene su propio protocolo de transporte visible en la captura:

```
                   [Teléfono]
                       │ RF (no capturable — aire)
                       │
              [srsRAN gNB :127.0.0.1]
                       │
           ┌───────────┴───────────┐
           │ N2 (NGAP/SCTP)        │ N3 (GTP-U/UDP 2152)
           │ Control               │ Datos de usuario
           ▼                       ▼
    [AMF :127.0.0.5]        [UPF :127.0.0.7]
           │                       │
           │ SBI (HTTP/TCP)        │ N4 (PFCP/UDP 8805)
           │ N11, N12, N15...      │ Gestión de sesión
           ▼                       ▼
    [SMF, AUSF, UDM...]     [SMF :127.0.0.4]
```

### Conversaciones observadas en el pcap

| Interfaz | Endpoints | Frames | Bytes | Propósito |
|---|---|---|---|---|
| **N3** (GTP-U) | 127.0.0.7:2152 ↔ 127.0.0.1:2152 | 950 | 349 KB | Tráfico de usuario UE↔Internet |
| **N4** (PFCP) | 127.0.0.7:8805 ↔ 127.0.0.4:8805 | 52 | 3.3 KB | Gestión sesión UPF↔SMF |
| **N4** (PFCP-2) | 127.0.0.3:8805 ↔ 127.0.0.6:8805 | 52 | 3.3 KB | Heartbeat secundario |
| **N2** (NGAP) | 127.0.0.1 ↔ 127.0.0.5 (SCTP) | 342 | 39 KB | Control gNB↔AMF |

---

## 4. Plano de control — PFCP (N4: SMF ↔ UPF)

PFCP (Packet Forwarding Control Protocol) gestiona las sesiones entre el SMF y el UPF. En la captura se observan intercambios de **Heartbeat** periódicos que confirman la sesión activa:

```
t=2.406s    127.0.0.7 → 127.0.0.4    PFCP Heartbeat Request
t=2.406s    127.0.0.4 → 127.0.0.7    PFCP Heartbeat Response    ← RTT < 1ms
t=2.406s    127.0.0.4 → 127.0.0.7    PFCP Heartbeat Request
t=2.406s    127.0.0.7 → 127.0.0.4    PFCP Heartbeat Response

t=13.41s    [ciclo repetido cada ~11 segundos]
t=24.42s    [ciclo repetido]
```

> Los Heartbeat bidireccionales cada ~11 segundos confirman que el túnel N4 entre SMF (127.0.0.4) y UPF (127.0.0.7) está activo durante toda la sesión.

---

## 5. Plano de usuario — GTP-U (N3: gNB ↔ UPF)

GTP-U (GPRS Tunneling Protocol - User plane) encapsula todo el tráfico IP del UE entre el gNB y el UPF. Cada paquete del teléfono viaja dentro de un frame GTP-U.

### Estadísticas del túnel GTP-U

| Métrica | Valor |
|---|---|
| Total frames GTP-U | 1,378 |
| Bytes totales encapsulados | 554,955 bytes |
| Tamaño promedio de frame | 402 bytes |
| Frames PC → UE (downlink) | 454 frames / 133 KB |
| Frames UE → PC (uplink) | 496 frames / 216 KB |

### Estructura de un frame GTP-U capturado

```
Frame GTP-U (148 bytes):
┌──────────────────────────────────────────┐
│  Ethernet (14 bytes)                     │
│  IP outer: 127.0.0.7 → 127.0.0.1 (20b)  │  UPF → gNB
│  UDP: src=2152 dst=2152 (8 bytes)        │  Puerto GTP-U
│  GTP-U header (8 bytes)                  │
│  ├── Flags: 0x30 (PT=1, E=0, S=0)       │
│  ├── Message Type: 0xFF (G-PDU)          │
│  └── TEID: [identificador del túnel]     │
│  ─────────────── PAYLOAD ─────────────── │
│  IP inner: 10.45.0.1 → 10.45.0.2 (20b) │  PC → UE (real)
│  ICMP Echo Request (64 bytes)            │  Ping encapsulado
└──────────────────────────────────────────┘
```

### Tráfico real del UE encapsulado en GTP-U

El UE generó tráfico real de internet durante la prueba. Destinos observados dentro del túnel:

| IP Destino | Servicio | Frames | Tamaño prom. |
|---|---|---|---|
| 216.239.32.223 | Google (HTTPS/QUIC) | 175 | 1,464 bytes (datos) |
| 142.251.155.119 | Google APIs | 135 | 1,464 bytes (datos) |
| 8.8.4.4 | Google DNS | 79 | 116 bytes (consultas) |
| 172.217.28.106 | Google services | 24 | 116 bytes |
| 10.45.0.1 | PC (ping test) | 80 | 148 bytes |

> Todo este tráfico viaja **encapsulado dentro de GTP-U**. El UPF desencapsula los paquetes y los reenvía a internet a través del NAT configurado en `ogstun`.

---

## 6. Métricas de latencia (ICMP sobre 5G SA)

Test: 40 pings desde el PC (10.45.0.1) al UE (10.45.0.2), con respuesta encapsulada en GTP-U.

### Estadísticas completas (tshark ICMP SRT)

| Métrica | Valor |
|---|---|
| Requests enviados | 40 |
| Replies recibidos | 40 |
| Pérdida de paquetes | **0.0%** |
| Latencia mínima | **16.620 ms** |
| Latencia máxima | **36.737 ms** |
| **Latencia media** | **27.148 ms** |
| Latencia mediana | 27.233 ms |
| Desviación estándar | 5.925 ms |

### Serie temporal de latencia (ping 20 paquetes)

```
ms
40 │                                   ●●●●
35 │                               ●●●●    ●●●
30 │                           ●●●●           ●●●
27 │──────────────────────── MEDIA ─────────────────────
25 │                       ●●                       ●●
22 │               ●●●●●●●●                           ●
19 │           ●●●●
17 │       ●●●●
   └──────────────────────────────────────────────────→ paquetes
      1   2   3   4   5   6   7   8   9  10  11  12 ...20
```

> La variación de latencia (jitter de ±5.9ms) es típica de un enlace radio 5G SA con OFDM scheduling dinámico. Los valores son consistentes con los 28ms medidos en nperf.

---

## 7. Comparación: medición de red (nperf vs. captura)

| Métrica | nperf (desde UE) | Captura tshark (desde PC) |
|---|---|---|
| Latencia media | 28 ms | 27.1 ms |
| Pérdida de paquetes | — | 0.0% |
| Throughput DL | 19.77 Mbps | — |
| Throughput UL | 23.50 Mbps | — |

> La latencia de ~27-28ms corresponde al tiempo de procesamiento radio (scheduling OFDM, HARQ) + procesamiento en el stack de Open5GS. Es un valor excelente para 5G SA en entorno de laboratorio con USB SDR.

---

## 8. Comandos de análisis tshark (referencia)

```bash
# Ver todos los protocolos en el pcap
tshark -r captura_5g.pcap -q -z io,phs

# Ver tráfico GTP-U (plano de usuario)
tshark -r captura_5g.pcap -Y "udp.port==2152" -T fields \
  -e frame.time_relative -e ip.src -e ip.dst -e frame.len

# Ver mensajes PFCP (gestión de sesión SMF-UPF)
tshark -r captura_5g.pcap -Y "pfcp"

# Estadísticas de latencia ICMP
tshark -r captura_5g.pcap -q -z icmp,srt

# Estadísticas de conversaciones UDP
tshark -r captura_5g.pcap -q -z conv,udp

# Throughput GTP-U por segundo
tshark -r captura_5g.pcap -q -Y "udp.port==2152" -z io,stat,1,"udp.port==2152"

# Ver tráfico real del UE (IP 10.45.0.2) dentro del túnel
tshark -r captura_5g.pcap -Y "ip.src==10.45.0.2 or ip.dst==10.45.0.2"
```

---

## 9. Filtros Wireshark GUI recomendados

Para abrir el pcap en Wireshark y reproducir el análisis:

```bash
wireshark /tmp/captura_5g.pcap
```

| Filtro | Muestra |
|---|---|
| `ngap` | Mensajes N2: registro, autenticación del UE |
| `nas-5gs` | Mensajes NAS del UE (Registration, PDU Session) |
| `pfcp` | Gestión de sesión SMF↔UPF |
| `gtp` | Todo el plano de usuario encapsulado |
| `ip.addr==10.45.0.2` | Solo tráfico del UE |
| `icmp` | Pings PC↔UE (dentro y fuera de GTP-U) |
| `tls` | HTTPS dentro del túnel GTP-U |
| `quic` | QUIC/HTTP3 del UE hacia Google |
