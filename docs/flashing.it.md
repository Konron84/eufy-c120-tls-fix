# Dump e flash della C120 (T8400X)

[English](flashing.md) | **Italiano**

## Hardware

- Board: `T8400-Main`, 2021-01-26
- SoC: Ingenic **T31X**
- Flash: **Winbond W25Q256JVEQ**, 32 MiB (256 Mbit), 3,3 V, SOP-8
- Wi-Fi: Broadcom/Synaptics (`bcmdhd.ko`), es. SYN4343

La flash è da 32 MiB. Un dump da 16 MiB è troncato e non va usato.

## Entrare in USB boot mode

Il boot ROM Ingenic espone una modalità di recupero USB permanente. Il dispositivo si enumera come:

```
USB ID a108:c309   Ingenic USB Boot Device
```

### Metodo A — adattatore OTG (senza smontare nulla)

È l'unico metodo che **non richiede di smontare nulla**: dump, flash e ripristino si possono fare tutti dalla porta micro-USB della cam senza aprirla. La cam riparata non è stata flashata così (ha usato il metodo B), ma la C120 supporta la USB boot mode OTG.

Servono un **adattatore micro-USB OTG** e un **cavo USB-A to USB-A**.

1. Collega l'adattatore OTG alla porta micro-USB della cam.
2. Collega il cavo USB-A to USB-A tra adattatore e PC.
3. La cam si alimenta ed entra in USB boot mode.

Un normale cavo USB-A to micro-USB **non** funziona per questo metodo: l'adattatore OTG mette a massa il pin ID, ed è quello che seleziona la boot mode.

### Metodo B — corto sui pin della flash (cam aperta)

Funziona con un normale cavo micro-USB e non richiede l'adattatore OTG. **È il metodo usato sulla C120 riparata**: normale cavo micro-USB e corto tra i pin 5–6 con una pinzetta, nessuna saldatura, nessun adattatore OTG.

1. Cam scollegata.
2. Inserisci il cavo micro-USB nella cam, lasciando scollegato il lato PC.
3. Corto tra **pin 5 e 6** della flash SPI con una pinzetta.
4. Tenendo il corto, collega il cavo USB al PC.
5. Aspetta 1–2 secondi, poi rilascia il corto.

Pinout SOP-8 (pin 1 = pallino, numerazione antioraria):

```
        ┌──U──┐
  CS# 1 │•    │ 8  VCC 3.3V
  DO  2 │     │ 7  HOLD#/RESET#
  WP# 3 │     │ 6  CLK
  GND 4 │     │ 5  DI (MOSI)
        └─────┘
```

I pin 5 e 6 sono i due pin nell'angolo diagonalmente opposto al pallino (in basso a destra quando il pallino è in alto a sinistra). Foto annotata della board C120 reale: [`img/flash-pins-annotated.jpg`](img/flash-pins-annotated.jpg).

Cortocircuita **solo** i pin 5 e 6 della flash. Non cortocircuitare il SoC o altri chip e non cortocircuitare mai 5 V con GND.

### Se la porta fosse solo di alimentazione

Alcune cam hanno una porta micro-USB che porta solo alimentazione. La porta della C120 è nota per funzionare con il metodo OTG, quindi le linee dati sono collegate. Se la tua unità non viene comunque enumerata, salda sui pad di test etichettati sulla main board:

```
5V   DP   DM   GND   BOOT0
```

- `5V`  ← USB VBUS (rosso)
- `GND` ← USB GND (nero)
- `DP`  ← USB D+ (verde)
- `DM`  ← USB D− (bianco)

Poi usa il metodo B (corto pin 5–6) per forzare la boot mode. `BOOT0` è uno strap di boot; si può provare a portarlo a GND all'accensione, ma non è documentato e non è necessario.

## Leggi prima la flash

Fai sempre un backup completo prima di scrivere qualsiasi cosa.

- [webflash.thingino.com](https://webflash.thingino.com/) (Chrome/Edge) — riconosce il SoC e sa leggere/scrivere.
- [thingino-dfu](https://github.com/wltechblog/thingino-dfu) — da riga di comando, Linux/macOS/Windows/Android.

Controlla il risultato:

```bash
ls -l dump.bin        # deve essere di 33554432 byte
shasum -a 256 dump.bin
```

## Scrivi l'immagine patchata

Scrivi l'intera immagine `patched.bin` da 32 MiB prodotta da `scripts/patch_firmware.sh`.

L'immagine è identica al tuo dump byte per byte tranne che per la partizione `appfs`, quindi indirizzi MAC, numero di serie e dati `nv` vengono preservati.

Se il tool sa scrivere una singola partizione, `appfs` parte da **0x6C0000** ed è lunga **14336 KiB**. Scrivere solo quella regione è equivalente e leggermente più sicuro.

## Verifica dopo il flash

- Lascia partire la cam e prova a registrarla nell'app eufy. Sulla C120 riparata, dopo il flash dell'immagine patchata con il metodo B, la cam si è registrata ed è tornata a funzionare normalmente.
- Se fallisce ancora, controlla l'orologio: il certificato leaf Amazon attuale è valido dal **27 ottobre 2026**. Una cam con orologio sbagliato fallisce con un alert diverso (`bad_certificate` / `certificate_expired`).
- Se hai accesso UART, la console del kernel è disabilitata (`console=null`), quindi vedi solo l'output di u-boot. I log dell'app finiscono su file nel dispositivo.

## Aggiornamenti del firmware e durata del fix

La patch sta nella partizione `appfs`. Un aggiornamento firmware di eufy può riscrivere `appfs` (o l'intera flash) e ripristinare il bundle stock senza `Amazon Root CA 1`; eufy potrebbe anche cambiare di nuovo i certificati. **Non sappiamo se il fix sopravviverà a un futuro aggiornamento, né per quanto** — nessun aggiornamento firmware è stato testato con questa patch.

A dicembre 2026 il firmware ufficiale più recente pubblicamente noto per la C120 con T31X/SC3235 è **3.1.9.7** (build 2023-09-16, distribuito intorno al 3 ottobre 2023) e la cam non offre aggiornamenti. eufy non pubblica un changelog per modello e distribuisce gli OTA a ondate, quindi non è una prova assoluta che non esista una build più nuova. Il ramo `2.2.0.0` appartiene a unità con chip diversi (carenza di chip), cioè a una revisione hardware diversa. La C120 risulta anche fuori produzione.

- Non dare per scontato che il fix sia permanente.
- Dopo qualsiasi aggiornamento firmware, se la cam non si registra più, dumpa di nuovo la flash ed esegui `./scripts/inspect_dump.sh dump.bin`. Se riporta `stock`, riapplica la patch; se il nuovo firmware contiene già la root Amazon, non serve nulla.
- Se vuoi decidere tu quando cambia il firmware della cam, evita gli aggiornamenti automatici.

## Recupero

Riflasha il dump originale da 32 MiB con la stessa procedura. Il bootloader non verifica le firme, quindi un'immagine stock parte sempre.

## UART (opzionale)

La board espone la UART sul retro (TX/RX/GND). È utile per i log di u-boot ma **non** per dumpare la flash: la console del kernel è disabilitata e trasferire 32 MiB su seriale è poco pratico.

Se la usi:

- livelli 3,3 V, 115200 8N1
- TX cam → RX adattatore
- RX cam → TX adattatore
- GND comune
- non collegare mai un adattatore a 5 V

## Avvertenze

- Se leggi la flash direttamente usa un programmatore/clip SPI a 3,3 V (la W25Q256 non tollera 5 V; alcuni cloni CH341A mettono 5 V sulle linee dati).
- La lettura SPI in-circuit spesso fallisce perché il SoC tiene il bus; tieni il SoC in reset o dissalda.
- Non alimentare la cam da due fonti contemporaneamente.
- Tieni una copia del dump originale in più di un posto.
- Nessuna garanzia e nessuna responsabilità: flashare è a tuo rischio, vedi il disclaimer nel [README](../README.it.md#disclaimer).

---

**Nota sull'IA:** questo documento è stato prodotto con il supporto di un agente di coding IA (OpenCode); vedi la sezione "Nota sull'IA" nel [README](../README.it.md#nota-sullia).
