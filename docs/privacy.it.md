# Privacy: cosa viene pubblicato e cosa no

[English](privacy.md) | **Italiano**

**In breve: il dump completo non viene pubblicato, e non dovrebbe pubblicarlo nessuno.** In questo repository c'è invece tutto ciò che è utile e non contiene dati personali.

## Perché non pubblicare il dump completo

Un dump da 32 MiB è una fotografia completa di una cam specifica, non solo del firmware. Il firmware generico sta in `boot`, `kernel`, `root`, `appfs` e `recovery`, ma le altre partizioni contengono dati che identificano il dispositivo e il suo proprietario:

| Partizione | Offset | Dimensione | Cosa può contenere |
|---|---|---|---|
| `nv` | 0x1F40000 | 256 KiB | identità del dispositivo: MAC Wi-Fi/Bluetooth, numero di serie, calibrazione RF, chiavi |
| `nvbak` | 0x1F80000 | 256 KiB | copia di backup di `nv` |
| `data` | 0x1B80000 | 2816 KiB | stato dell'app: impostazioni, log, token di associazione account/dispositivo, snapshot |
| `userdata` | 0x1E40000 | 512 KiB | impostazioni utente, configurazione Wi-Fi, log |
| `userdatabak` | 0x1EC0000 | 512 KiB | copia di backup di `userdata` |
| `recoverydata` | 0x1FC0000 | 1024 KiB | stato/dati di recovery (vuota in un dump fresco) |

Pubblicare un dump significherebbe far uscire tutto questo. **Anche lo sha256 del dump completo non viene pubblicato:** è un hash deterministico di quei byte, quindi un segreto a bassa entropia al loro interno (come la password del Wi-Fi) potrebbe essere verificato provando candidati e calcolando l'hash della partizione. Condividilo solo privatamente, se proprio necessario.

C'è anche un secondo motivo: `root` e `appfs` sono firmware proprietario di eufy. Contengono inoltre una chiave privata inclusa per il server WebRTC locale (`/system/bin/priv.key`, presente nel firmware stock di ogni unità). Questo repository non ridistribuisce il firmware né i filesystem estratti; pubblica solo i loro hash, per identificare la versione del firmware.

## Cosa pubblica questo repository

| Percorso | Cosa | Dati personali? |
|---|---|---|
| `stock/eufy.crt`, `stock/cert.pem` | bundle CA originali (catena GoDaddy e Starfield G2) | no — certificati pubblici |
| `patched/eufy.crt`, `patched/cert.pem` | bundle patchati (+ Amazon Root CA 1) | no — certificati pubblici |
| `certs/AmazonRootCA1.pem` | root CA di Amazon | no — certificato pubblico |
| `stock/T8400X-3.1.9.7-manifest.txt` | manifest di riferimento per questo firmware: versione, hash delle partizioni generiche, metadati squashfs, impronte dei certificati | no |
| `scripts/patch_firmware.sh` | costruisce l'immagine patchata dal tuo dump | — |
| `scripts/inspect_dump.sh` | ispeziona un dump e stampa un manifest condivisibile | — |
| `scripts/verify_chain.sh` | verifica la catena live di eufy | — |
| `docs/`, `README*.md` | documentazione (EN/IT) | no |
| `docs/img/flash-pins-annotated.jpg` | ritaglio della flash SPI con i numeri dei pin | no — si vede solo il chip flash |

Qui non ci sono indirizzi MAC, numeri di serie, chiavi private, credenziali Wi-Fi, dati account, indirizzi IP né log della cam riparata.

## Condividere diagnostica in sicurezza

Se vuoi aiuto o vuoi confrontare la tua cam, genera un manifest dal tuo dump:

```bash
./scripts/inspect_dump.sh --manifest dump.bin
```

Il manifest contiene solo la versione del firmware, gli hash delle partizioni generiche (`boot`, `kernel`, `root`, `appfs`, `recovery`), i metadati squashfs e le impronte dei certificati in appfs. Non calcola né stampa mai l'hash di `data`, `userdata`, `userdatabak`, `nv`, `nvbak` o `recoverydata`. Incolla quell'output in una issue invece del dump.

Quando pubblichi log o screenshot:

- rimuovi indirizzi MAC, numeri di serie, indirizzi IP, SSID / BSSID
- rimuovi token di account, dispositivo e push
- nascondi l'etichetta con seriale/QR sul retro della cam
- non allegare mai un dump completo, l'immagine di una partizione, un hexdump di una partizione specifica del dispositivo o lo sha256 del dump completo

## Ti serve un'immagine stock completa?

Questo repository non ospita firmware eufy. Dumpa prima la tua cam (vedi [`flashing.it.md`](flashing.it.md)) e tieni quel backup privato.

---

**Nota sull'IA:** questo documento è stato prodotto con il supporto di un agente di coding IA (OpenCode); vedi la sezione "Nota sull'IA" nel [README](../README.it.md#nota-sullia).
