# eufy Indoor Cam 2K C120 (T8400X) — fix TLS `unknown_ca`

[English](README.md) | **Italiano**

**Stato: confermato funzionante su hardware reale.** Una eufy Indoor Cam 2K C120 (T8400X, firmware 3.1.9.7) è stata dumpata e flashata con un **normale cavo micro-USB** facendo un **corto tra i pin 5–6 della flash SPI** (board aperta, nessun adattatore OTG, nessuna saldatura). Dopo il flash dell'immagine patchata la cam funziona di nuovo e si registra nell'app eufy. La stessa USB boot mode si può attivare **senza aprire la cam** usando un adattatore micro-USB OTG.

**Non è garantito che duri:** vedi [Il fix sopravvive a un aggiornamento del firmware?](#il-fix-sopravvive-a-un-aggiornamento-del-firmware).

> **Nota sull'IA:** questo progetto è stato sviluppato **con il supporto di un'IA**. Reverse engineering, patch, script e documentazione sono stati prodotti da un agente di coding IA (OpenCode) insieme a una persona, che ha fornito hardware e dump, ha flashato il firmware patchato e lo ha testato su una cam reale. I contenuti generati dall'IA possono comunque contenere errori: leggi gli script prima di eseguirli e conserva sempre il backup. Dettagli nella sezione [Nota sull'IA](#nota-sullia).

Dopo un reset di fabbrica, alcune **eufy Indoor Cam 2K C120 (T8400X)** si collegano al Wi-Fi ma non riescono più a registrarsi nell'app. Le catture di rete e i log mostrano un alert TLS **`unknown_ca`** verso `security-app-eu.eufylife.com`.

**Causa:** eufy ha cambiato i certificati HTTPS da GoDaddy ad Amazon Trust Services. Il firmware blocca la vecchia catena GoDaddy in `/system/etc/eufy.crt` e non conosce la root Amazon.

**Correzione:** aggiungere **Amazon Root CA 1** a `/system/etc/eufy.crt` (e a `/system/etc/cert.pem`) nella partizione `appfs` della cam.

Questo repository contiene:

- i bundle CA originali e patchati (`stock/`, `patched/`)
- la root pubblica di Amazon (`certs/`)
- un manifest di riferimento per il firmware 3.1.9.7 (`stock/T8400X-3.1.9.7-manifest.txt`)
- uno script che ispeziona un dump e stampa un riepilogo condivisibile senza dati personali (`scripts/inspect_dump.sh`)
- uno script che patcha un dump stock da 32 MiB (`scripts/patch_firmware.sh`)
- uno script che verifica la catena live di eufy (`scripts/verify_chain.sh`)
- note tecniche in inglese (`docs/`) e in italiano (`docs/*.it.md`), compresa la pagina [cosa viene pubblicato e cosa no](docs/privacy.it.md)

Il dump completo **non** viene pubblicato e non va pubblicato: vedi [`docs/privacy.it.md`](docs/privacy.it.md).

---

## Sintomo

- La cam è resettata / nuova, si associa all'access point e riceve un lease DHCP.
- L'app eufy non completa mai la configurazione.
- L'handshake TLS della cam verso `security-app-eu.eufylife.com` (o `security-app.eufylife.com`) fallisce con alert **48 `unknown_ca`**.
- Possono fallire anche altri endpoint (il dispositivo parla anche con AWS KVS).

## Causa

Gli endpoint HTTPS di eufy hanno cambiato catena intorno al **27 ottobre 2026**:

| | Catena |
|---|---|
| Vecchia (fino al 2026) | `*.eufylife.com` ← `Go Daddy Secure Certificate Authority - G2` ← `Go Daddy Root Certificate Authority - G2` ← `Go Daddy Class 2 CA` |
| Nuova (2026+) | `*.eufylife.com` ← `Amazon RSA 2048 M01` (o `M04`) ← `Amazon Root CA 1` (cross-signed da `Starfield Services Root Certificate Authority - G2`) |

Il firmware (versione **3.1.9.7**) contiene un bundle fissato in `/system/etc/eufy.crt` con **solo la vecchia catena GoDaddy**. L'app principale (`home_security`) passa quel file a libcurl così:

```c
curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, 2);   /* 81   */
curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 1);   /* 64   */
curl_easy_setopt(curl, CURLOPT_CAINFO, "/system/etc/eufy.crt"); /* 10065 */
```

Con sole root GoDaddy, la costruzione di una catena verso la root Amazon fallisce con `X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY` (errore 20), che OpenSSL traduce nell'alert TLS **`unknown_ca`**.

Riproduzione:

```bash
# catena attuale dal server
openssl s_client -connect security-app-eu.eufylife.com:443 \
  -servername security-app-eu.eufylife.com -showcerts </dev/null 2>/dev/null \
  | sed -n '/BEGIN CERT/,/END CERT/p' > chain.pem

# bundle originale del firmware
openssl verify -CAfile eufy.crt -untrusted chain.pem chain.pem
# -> error 20 at 2 depth lookup: unable to get local issuer certificate

# bundle patchato
cat eufy.crt AmazonRootCA1.pem > eufy_fixed.crt
openssl verify -CAfile eufy_fixed.crt -untrusted chain.pem chain.pem
# -> chain.pem: OK
```

Analisi completa: [`docs/diagnosis.it.md`](docs/diagnosis.it.md) ([English](docs/diagnosis.md)).

## Firmware interessato

Verificato su:

- eufy Indoor Cam 2K **C120 / T8400X**
- firmware **3.1.9.7** (data build 2023-09-16)
- flash: **Winbond W25Q256JVEQ**, 32 MiB, 3,3 V, SOP-8
- board: `T8400-Main`, 2021-01-26

Altri modelli eufy che usano `/system/etc/eufy.crt` possono essere affetti dallo stesso problema. Controlla il file nel tuo dump: se non contiene `Amazon Root CA 1`, questa correzione vale anche per te.

## La correzione

Nella partizione `appfs` (`/system`):

| File | Modifica |
|---|---|
| `etc/eufy.crt` | aggiunta di `Amazon Root CA 1` (da 4 a 5 certificati) |
| `etc/cert.pem` | aggiunta di `Amazon Root CA 1` (da 1 a 2 certificati) |

`etc/cert.pem` è usato da `kvsServer` e `webrtc_client` (AWS KVS). `/system/bin/cert.pem` è un **certificato locale del server WebRTC** e **non** va modificato.

Tutto il resto è intatto: bootloader, kernel, rootfs e il resto della flash restano identici byte per byte.

Bundle pronti:

- `patched/eufy.crt` — sha256 `4ca5f6f029a4c5531aa121ad304f1dd3bf62f7509a43455b59e663cfc47cd081`
- `patched/cert.pem` — sha256 `32fcdf918ee23e6e4160334d059469ce9e2391a9a112a25bcb27e2309a154561`

## Layout del firmware (C120, 32 MiB)

```
offset        size       partizione
0x000000       256 KiB   boot
0x040000      2560 KiB   kernel
0x2C0000      4096 KiB   root        (squashfs 4.0, xz, blocchi 128K)
0x6C0000     14336 KiB   appfs       (/system, squashfs 4.0, xz, blocchi 128K)
0x14C000      6912 KiB   recovery
0x1B8000      2816 KiB   data
0x1E4000       512 KiB   userdata
0x1EC000       512 KiB   userdatabak
0x1F4000       256 KiB   nv
0x1F8000       256 KiB   nvbak
0x1FC000      1024 KiB   recoverydata
```

Totale: 32 MiB. La stringa `mtdparts` in `bootargs` lo conferma:

```
mtdparts=jz_sfc:256k(boot),2560k(kernel),4096k(root),14336k(appfs),
                6912k(recovery),2816k(data),512k(userdata),512k(userdatabak),
                256k(nv),256k(nvbak),-(recoverydata)
```

`appfs` parte da **0x6C0000 (6912 KiB)** ed è lunga **14336 KiB**. È un normale squashfs: il bootloader non verifica firme e il kernel non usa dm-verity.

## Requisiti

- un **dump completo da 32 MiB** della tua cam (vedi [`docs/flashing.it.md`](docs/flashing.it.md))
- `squashfs-tools` con supporto xz (`unsquashfs`, `mksquashfs`)
- `openssl` (per la verifica)

Su macOS `squashfs-tools` si può compilare dai sorgenti o installare con MacPorts/Homebrew. Su Linux: `apt install squashfs-tools`.

## Avvio rapido

```bash
git clone https://github.com/Konron84/eufy-c120-tls-fix.git
cd eufy-c120-tls-fix

# 1. ispeziona il dump (dettagli locali + riepilogo condivisibile)
./scripts/inspect_dump.sh stock_dump.bin
./scripts/inspect_dump.sh --manifest stock_dump.bin

# 2. costruisci l'immagine patchata
./scripts/patch_firmware.sh stock_dump.bin patched.bin
```

`inspect_dump.sh` controlla dimensione e layout, rileva versione del firmware, parametri squashfs e stato dei certificati (stock o patchato). Con `--manifest` stampa solo la versione del firmware, gli hash delle partizioni generiche e le impronte dei certificati: sicuro da incollare in una issue, nessuna partizione specifica del dispositivo viene hashata o stampata. Confrontalo con `stock/T8400X-3.1.9.7-manifest.txt` per verificare di avere lo stesso firmware stock.

Lo script:

1. controlla che il dump sia esattamente di 33.554.432 byte e che gli offset squashfs siano quelli attesi;
2. estrae `appfs` e aggiunge `Amazon Root CA 1` a `etc/eufy.crt` e `etc/cert.pem` (idempotente);
3. ricostruisce lo squashfs con i parametri originali (`xz`, blocchi da 128 KiB, exportable, senza xattr, uid/gid 0);
4. ricostruisce l'immagine completa e verifica che tutto ciò che sta fuori da `appfs` sia identico byte per byte;
5. stampa lo sha256 del risultato.

L'output è deterministico per un dato dump e una data build di `squashfs-tools` (mtime originali dei file e creation time del superblock vengono preservati) e lo script è idempotente: eseguito su un'immagine già patchata la copia senza modificarla.

Poi flasha `patched.bin` (vedi sotto).

## Flashing

Il boot ROM dell'Ingenic T31 ha una **USB boot mode** permanente (USB ID `a108:c309`). Non serve saldare nulla se la porta micro-USB della cam ha le linee dati.

1. Fai prima un **backup completo** (lo stesso tool sa leggere la flash).
2. Entra in USB boot mode:
   - **metodo flash (testato):** con la board aperta, corto sui **pin 5 e 6** della flash SPI con una pinzetta mentre colleghi un normale cavo micro-USB al PC;
   - **metodo OTG (senza smontare nulla):** adattatore micro-USB OTG + cavo USB-A to USB-A. Tutto — dump, flash e ripristino — si può fare così senza aprire la cam.
3. Usa [webflash.thingino.com](https://webflash.thingino.com/) o [thingino-dfu](https://github.com/wltechblog/thingino-dfu) per scrivere `patched.bin`.
4. Se il tool lo permette, rileggi e confronta lo sha256.

La cam riparata è stata dumpata e flashata con il metodo flash (normale cavo micro-USB + corto sui pin 5–6). Dettagli e pinout: [`docs/flashing.it.md`](docs/flashing.it.md) ([English](docs/flashing.md)).

## Verifica

```bash
./scripts/verify_chain.sh patched/eufy.crt
```

Risultato atteso: `chain.pem: OK`.

La catena live può cambiare di nuovo. Se succede, la procedura è la stessa: aggiungi la nuova root CA a `eufy.crt`.

## Il fix sopravvive a un aggiornamento del firmware?

**Non lo sappiamo.** La patch sta nella partizione `appfs` (`/system`). Un aggiornamento firmware di eufy può riscrivere `appfs` — o l'intera flash — ripristinando il bundle stock senza `Amazon Root CA 1`. Allo stesso modo, eufy potrebbe cambiare di nuovo i certificati con una root non presente nel bundle. Nessun aggiornamento firmware è stato testato con questa patch, quindi non c'è garanzia che il fix duri o sopravviva a un update.

**Stato del firmware (dicembre 2026):** per la C120 con T31X/SC3235 il firmware ufficiale più recente pubblicamente noto è **3.1.9.7** (build 2023-09-16, distribuito intorno al 3 ottobre 2023) e la cam non offre aggiornamenti. eufy non pubblica un changelog per modello e distribuisce gli OTA a ondate (l'assistenza può forzare un update con il numero di serie), quindi non è una prova assoluta che non esista una build più nuova — ma è la versione più recente vista in pubblico. Esiste un ramo diverso `2.2.0.0` per unità costruite con chip differenti durante la carenza di chip: è una revisione hardware diversa, non un 3.x più nuovo. La C120 risulta anche fuori produzione. In pratica ora non c'è un aggiornamento in arrivo che possa sovrascrivere la patch; questo non protegge da un futuro cambio dei certificati.

- Non dare per scontato che il fix sia permanente.
- Dopo qualsiasi aggiornamento firmware ricontrolla la cam: se non si registra più, dumpa la flash ed esegui `./scripts/inspect_dump.sh dump.bin`; se lo stato è `stock`, riapplica la patch. Se il nuovo firmware di eufy contiene già la root Amazon, non serve fare nulla.
- Se vuoi decidere tu quando cambia il firmware della cam, evita gli aggiornamenti automatici.

## Recupero

Conserva il dump originale. Per tornare indietro, riflasha con la stessa procedura in USB boot mode. Il bootloader non controlla le firme, quindi un'immagine stock parte sempre.

## Non pubblicare il tuo dump

Un dump completo della flash contiene:

- indirizzo MAC Wi-Fi e MAC Bluetooth
- numero di serie del dispositivo
- chiavi del dispositivo / dati `nv`
- credenziali Wi-Fi e dati di associazione dell'account

**Non pubblicare mai un dump completo, lo sha256 del dump completo né `appfs`/`rootfs` estratti.** Il firmware generico è codice proprietario di eufy e `appfs` contiene anche una chiave privata inclusa (`/system/bin/priv.key`), quindi nemmeno il firmware viene ridistribuito qui.

Per condividere qualcosa di utile sulla tua cam esegui:

```bash
./scripts/inspect_dump.sh --manifest dump.bin
```

e pubblica quell'output. Contiene solo la versione del firmware, gli hash delle partizioni generiche (`boot`, `kernel`, `root`, `appfs`, `recovery`), i metadati squashfs e le impronte dei certificati. Dettagli completi: [`docs/privacy.it.md`](docs/privacy.it.md).

## Alternativa: Thingino

Se non ti serve il cloud/app eufy, [Thingino](https://thingino.com/) supporta la C120 (T8400X) e ti dà RTSP/ONVIF e controllo locale. Il Wi-Fi della cam è un modulo Broadcom/Synaptics (`bcmdhd`), quindi valgono le immagini `syn4343`. Con Thingino l'app eufy stock non funziona.

## Nota sull'IA

Questo progetto è **assistito da IA**:

- Il reverse engineering del dump, la patch, gli script, la documentazione e le traduzioni sono stati generati da un **agente di coding IA** ([OpenCode](https://opencode.ai/)) in una sessione guidata da una persona.
- La persona ha fornito la cam fisica, prodotto il dump della flash, flashato l'immagine patchata in USB boot mode e **confermato che la correzione funziona su hardware reale**.
- Le affermazioni tecniche in `docs/diagnosis.it.md` sono supportate da comandi riproducibili (`openssl verify`, `strings`, disassemblaggio), quindi chiunque può verificarle in modo indipendente.
- L'output dell'IA può contenere errori. Controlla gli script prima di eseguirli, verifica gli sha256 e conserva una copia del dump originale.

## Disclaimer

Ricerca non ufficiale, fatta dalla community. Nessuna affiliazione con eufy/Anker.

Questo repository e i suoi contenuti sono forniti **"così come sono", senza alcuna garanzia**, esplicita o implicita, con licenza MIT. Gli autori e i contributori **declinano ogni responsabilità** per qualsiasi danno, cam brickata, perdita di dati, perdita di registrazioni, problema di sicurezza, garanzia invalidata, problema legale o altra conseguenza diretta o indiretta derivante dall'uso di queste informazioni, degli script o del firmware patchato.

Flashare firmware è rischioso, può brickare il dispositivo e invalida la garanzia. Lo fai a tuo rischio. Non c'è alcuna garanzia che il fix funzioni sulla tua unità, su altre versioni di firmware o altri modelli, né che continui a funzionare dopo un aggiornamento del firmware o un futuro cambio dei certificati. I certificati sono materiale pubblico; script e documentazione sono distribuiti con licenza MIT.

## Crediti

- [Thingino USB Boot Mode wiki](https://github.com/themactep/thingino-firmware/wiki/USB-Boot-Mode)
- [thingino-dfu](https://github.com/wltechblog/thingino-dfu) e [webflash.thingino.com](https://webflash.thingino.com/)
- Dump pubblico della piattaforma [`verbage/ipc-firmware`](https://github.com/verbage/ipc-firmware) (usato per validare il layout T31X)
- [Reverse Engineering the Eufy Ecosystem (USENIX WOOT '24)](https://www.usenix.org/conference/woot24/presentation/goeman) per il contesto sull'ecosistema eufy
