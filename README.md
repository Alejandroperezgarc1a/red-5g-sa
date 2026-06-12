# Red 5G SA — Proyecto Universitario

Implementación de una red 5G Standalone (SA) completa usando hardware SDR real.  
**Stack:** Open5GS 2.7.7 (Core) + srsRAN Project release_25_10 (gNB) + USRP B200 (SDR)

---

## Arquitectura

```
┌─────────────────────────────────────────────────────────────┐
│                     PC (Ryzen 7 7435HS)                     │
│                  Linux Mint — kernel 6.11.0-lowlatency      │
│                                                             │
│  ┌───────────────────────────┐   ┌────────────────────────┐ │
│  │       Open5GS Core        │   │   srsRAN Project gNB   │ │
│  │                           │   │   CPUs 4,6,8,10 (ISO)  │ │
│  │  NRF · SCP · AMF · SMF   │N2 │                        │ │
│  │  UPF · AUSF · UDM · UDR  │◄──│   Band n3 (FDD)        │ │
│  │  PCF · NSSF · BSF        │   │   1842.5 MHz DL        │ │
│  │                           │   │   1747.5 MHz UL        │ │
│  │  MongoDB (suscriptores)   │   │   5 MHz BW / 15kHz SCS │ │
│  └───────────────────────────┘   └──────────┬─────────────┘ │
│           ogstun (10.45.0.1/16)             │ USB 3.0       │
└─────────────────────────────────────────────┼───────────────┘
                                              │
                                    ┌─────────▼─────────┐
                                    │    USRP B200       │
                                    │  RF @ 1842.5 MHz   │
                                    └─────────┬──────────┘
                                              │ Radio
                                    ┌─────────▼──────────┐
                                    │ OnePlus Nord CE 2  │
                                    │ Lite 5G (UE)       │
                                    │ IP: 10.45.0.2      │
                                    └────────────────────┘
```

---

## Parámetros de la celda

| Parámetro | Valor |
|---|---|
| PLMN | 00101 (MCC: 001, MNC: 01) |
| Banda | n3 (FDD) |
| Frecuencia DL | 1842.5 MHz (ARFCN 368500) |
| Frecuencia UL | 1747.5 MHz |
| Ancho de banda | 5 MHz |
| SCS | 15 kHz |
| TAC | 1 |
| PCI | 1 |
| tx_gain | 76 dB |
| rx_gain | 40 dB |
| Aislamiento CPU | 4, 6, 8, 10 (isolcpus + nohz_full) |

---

## Flujo de registro 5G SA

El proceso completo desde que el teléfono busca la red hasta que tiene datos:

```
UE (Teléfono)          gNB (srsRAN)              Core (Open5GS)
     │                      │                          │
     │──── SSB / MIB ───────│                          │  gNB transmite beacon
     │──── SIB1 ────────────│                          │  UE lee parámetros de celda
     │                      │                          │
     │══ PRACH (Msg1) ══════│                          │  Random Access
     │◄═ RAR   (Msg2) ══════│                          │  gNB responde
     │══ RRC Setup Req ═════│                          │
     │◄═ RRC Setup    ══════│                          │
     │                      │                          │
     │── NAS: Registration Request ──────────────────►│  AMF
     │◄─ NAS: Identity Request ──────────────────────-│
     │── NAS: Identity Response (SUCI) ──────────────►│
     │                      │                ┌────────►│  AUSF / UDM
     │                      │                │ Auth    │
     │◄─ NAS: Authentication Request ────────┘────────│
     │── NAS: Authentication Response ───────────────►│  (SQN resync en 1er intento)
     │◄─ NAS: Security Mode Command ─────────────────-│
     │── NAS: Security Mode Complete ────────────────►│
     │◄─ NAS: Registration Accept ───────────────────-│
     │── NAS: Registration Complete ─────────────────►│
     │                      │                          │
     │── NAS: PDU Session Establishment Request ──────►│  SMF
     │                      │                ┌────────►│  UPF (PFCP)
     │                      │                │ Túnel   │
     │◄─ NAS: PDU Session Establishment Accept ────────│
     │                      │                          │
     │  IP: 10.45.0.2       │   GTP-U tunnel activo   │  Datos cursando
```

---

## Verificación en logs

### 1. gNB conectó al AMF (N2/NGAP)

```bash
sudo journalctl -u open5gs-amfd --no-pager | grep "gNB-N2"
```
Salida esperada:
```
[amf] INFO: gNB-N2 accepted[127.0.0.1] in master_sm module
[amf] INFO: [Added] Number of gNBs is now 1
[amf] INFO: gNB-N2[127.0.0.1] max_num_of_ostreams : 30
```

### 2. PRACH recibido — UE inició registro

```bash
sudo journalctl -u open5gs-amfd --no-pager | grep "InitialUEMessage"
```
Salida esperada:
```
[amf] INFO: InitialUEMessage
[amf] INFO: [Added] Number of gNB-UEs is now 1
[amf] INFO: RAN_UE_NGAP_ID[0] AMF_UE_NGAP_ID[1] TAC[1]
```

### 3. Autenticación e identidad

```bash
sudo journalctl -u open5gs-amfd --no-pager | grep -E "suci|SUCI|Authentication|Identity"
```
Salida esperada:
```
[gmm] INFO: [suci-0-001-01-0-0-0-0123456789] SUCI
[gmm] WARNING: Authentication failure [21]           ← Normal: resync SQN primer intento
[gmm] INFO: [imsi-001010123456789] Registration complete
```
> El WARNING de Authentication failure [21] es **normal**: el primer intento dispara una resincronización del SQN (Sequence Number) entre la SIM y el UDM. El segundo intento se completa exitosamente de forma automática.

### 4. Registro completo

```bash
sudo journalctl -u open5gs-amfd --no-pager | grep "Registration complete"
```
Salida esperada:
```
[gmm] INFO: [imsi-001010123456789] Registration complete
```

### 5. Sesión PDU — IP asignada al UE

```bash
sudo journalctl -u open5gs-smfd --no-pager | grep "IPv4"
```
Salida esperada:
```
[smf] INFO: UE SUPI[imsi-001010123456789] DNN[internet] IPv4[10.45.0.2]
```

### 6. Túnel GTP-U activo (plano de usuario)

```bash
sudo journalctl -u open5gs-upfd --no-pager | grep "UPF-Sessions\|IPv4"
```
Salida esperada:
```
[upf] INFO: [Added] Number of UPF-Sessions is now 1
[upf] INFO: UE F-SEID[...] APN[internet] IPv4[10.45.0.2]
```

### 7. Verificar conectividad desde el PC

```bash
# Ping al UE
ping 10.45.0.2

# Test de throughput (desde PC como servidor, UE como cliente)
iperf3 -s
```

---

## Resultados de rendimiento (nperf desde UE)

Medición realizada con la app **nPerf** sobre la sesión 5G SA establecida:

| Métrica | Resultado |
|---|---|
| Throughput DL | **19.77 Mbps** |
| Throughput UL | **23.50 Mbps** |
| Latencia | **28 ms** |

Estos valores son consistentes con lo esperado para una celda 5G SA FDD n3 de 5 MHz de ancho de banda con el USRP B200 conectado por USB 3.0.

Para reproducir la medición desde el PC:

```bash
# Throughput DL (PC → UE): en el PC lanzar servidor, en el UE ejecutar cliente
iperf3 -s -B 10.45.0.1

# Latencia
ping 10.45.0.2 -c 20
```

---

## Errores encontrados y soluciones

### Error 1 — Banda n78 (3.5 GHz TDD): el teléfono no mandaba PRACH

**Síntoma:** El teléfono aparecía en el escaneo manual de redes pero nunca enviaba PRACH. Los logs del AMF no registraban ningún `InitialUEMessage`.

**Causa:** La banda n78 es TDD y opera a 3.5 GHz. El oscilador interno del USRP B200 tiene mayor deriva de frecuencia a esa frecuencia, y la sincronización TDD (timing de slots UL/DL) es más exigente. Adicionalmente, el espectro n78 está ocupado por operadoras comerciales en el entorno del laboratorio, generando interferencia.

**Solución:** Cambiar a banda **n3 FDD (1842.5 MHz)** con 15 kHz SCS. FDD no requiere sincronización de slots, el oscilador del B200 es más estable a 1.8 GHz, y la separación DL/UL de 95 MHz reduce la auto-interferencia.

---

### Error 2 — El teléfono no encontraba la red en el escaneo manual

**Síntoma:** La búsqueda manual de operadoras en el teléfono mostraba solo redes LTE/2G comerciales con etiqueta "Prohibido" y no aparecía la red propia.

**Causa (parte 1):** El escaneo manual de Android busca celdas GSM/WCDMA/LTE, no celdas 5G SA. Para que el teléfono se conecte a 5G SA debe hacerlo de forma **automática**, no manual.

**Causa (parte 2):** Las redes comerciales marcadas como "Prohibido" son comportamiento normal con una SIM de prueba (IMSI 00101...) — las operadoras reales rechazan esa SIM porque no es suscriptora de ellas.

**Solución:** Configurar el modo de red en el teléfono a **NR Only** (app Force 5G) y dejar que el teléfono busque automáticamente. No usar el escáner manual.

---

### Error 3 — Authentication failure [21] (Synch failure)

**Síntoma:** En los logs del AMF aparece:
```
[gmm] WARNING: Authentication failure [21]
[gmm] WARNING: Authentication failure(Synch failure[count=0])
```

**Causa:** El SQN (Sequence Number) de la SIM no estaba sincronizado con el almacenado en el UDR de Open5GS. Esto ocurre habitualmente en el primer intento de registro tras un reseteo del core.

**Solución:** Es automática — el protocolo 5G NAS incluye un mecanismo de resincronización. El AMF reintenta la autenticación con el SQN correcto y el registro completa exitosamente. No requiere intervención manual.

Si persiste, resetear manualmente el SQN:
```bash
mongosh open5gs --eval "db.subscribers.updateOne(
  {imsi:'001010123456789'},
  {\$set: {'security.sqn': '000000000000'}}
)"
```

---

### Error 4 — Ganancia de transmisión insuficiente

**Síntoma:** El teléfono no decodificaba el SSB/SIB1 de la celda con `tx_gain: 50`.

**Solución:** Aumentar `tx_gain` a **76** en `gnb_b200.yaml`. Con ganancia baja la potencia de la señal no era suficiente para que el teléfono sincronizase el SSB en el entorno del laboratorio.

---

## Scripts de operación

```bash
# Arrancar toda la red (requiere B200 conectado)
sudo bash ~/start_5g.sh gnb

# Detener todo y limpiar
sudo bash ~/stop_5g.sh

# Monitoreo en tiempo real
sudo journalctl -fu open5gs-amfd          # Registro de UEs
sudo journalctl -fu open5gs-smfd          # Sesiones PDU
tail -f /tmp/gnb.log                      # Radio (gNB)

# Captura Wireshark para evidencia
sudo tcpdump -i any -w captura.pcap \
  "sctp or udp port 2152 or udp port 8805"
```

---

## Aislamiento de CPUs

El sistema tiene los CPUs 4, 6, 8 y 10 aislados del scheduler del kernel para uso exclusivo del gNB:

```
GRUB: isolcpus=4,6,8,10  nohz_full=4,6,8,10
tuned: preempt=full  rcu_nocbs=all
```

El gNB se lanza con:
```bash
taskset -c 4,6,8,10 chrt -f 98 gnb -c ~/gnb_b200.yaml
```

Los CPUs 0-3 están reservados para Open5GS (configurado vía `CPUAffinity` en systemd).

---

## Referencias

- [Open5GS Documentation](https://open5gs.org/open5gs/docs/)
- [srsRAN Project — COTS UE Tutorial](https://docs.srsran.com/projects/project/en/latest/tutorials/source/cotsUE/source/index.html)
- [srsRAN Project — COTS UE Knowledge Base](https://docs.srsran.com/projects/project/en/latest/knowledge_base/source/cots_ues/source/index.html)
- [5G SA COTS UE — srsRAN 4G Documentation](https://docs.srsran.com/projects/4g/en/latest/app_notes/source/5g_sa_COTS/source/)
