# Note di diagnosi

[English](diagnosis.md) | **Italiano**

## 1. Da dove viene il trust store

L'applicazione principale `/system/bin/home_security` usa libcurl per le API cloud di eufy. Le stringhe rilevanti nel binario:

```
/system/etc/eufy.crt
crt config
crt not config
curl_easy_init Fail
https://security-app-cn-qa.anker-in.com
https://security-app-eu.eufylife.com
```

Disassemblaggio attorno alla configurazione della CA (firmware 3.1.9.7):

```asm
; open("/system/etc/eufy.crt", O_RDONLY)
lui   $v0, 0x96
addiu $a0, $v0, -0x14e4        ; "/system/etc/eufy.crt"
move  $a1, $zero               ; O_RDONLY
jal   open

; se il file esiste:
curl_easy_setopt(curl, 81,   2)      ; CURLOPT_SSL_VERIFYHOST
curl_easy_setopt(curl, 64,   1)      ; CURLOPT_SSL_VERIFYPEER
curl_easy_setopt(curl, 10065, path)  ; CURLOPT_CAINFO
```

`CURLOPT_SSL_VERIFYHOST` = 81, `CURLOPT_SSL_VERIFYPEER` = 64, `CURLOPT_CAINFO` = 10065 (`CURLOPTTYPE_STRINGPOINT + 65`).

Quindi `/system/etc/eufy.crt` è il **bundle CA** per la connessione cloud. Ogni certificato al suo interno viene trattato come trust anchor.

## 2. Contenuto del bundle originale

`/system/etc/eufy.crt` (7015 byte, 4 certificati; copia in [`stock/eufy.crt`](../stock/eufy.crt), sha256 `be725495969b2a3484bc3449d0a8d606ea7f747985587ca2766e8ef028708b7a`):

```
0: subject=OU=Domain Control Validated, CN=*.eufylife.com
   issuer =C=US, O=GoDaddy.com, Inc., CN=Go Daddy Secure Certificate Authority - G2
1: subject=C=US, O=GoDaddy.com, Inc., CN=Go Daddy Secure Certificate Authority - G2
   issuer =C=US, O=GoDaddy.com, Inc., CN=Go Daddy Root Certificate Authority - G2
2: subject=C=US, O=GoDaddy.com, Inc., CN=Go Daddy Root Certificate Authority - G2
   issuer =C=US, O=The Go Daddy Group, Inc., OU=Go Daddy Class 2 Certification Authority
3: subject=C=US, O=The Go Daddy Group, Inc., OU=Go Daddy Class 2 Certification Authority
   issuer =self-signed
```

`/system/etc/cert.pem` (1424 byte, 1 certificato; copia in [`stock/cert.pem`](../stock/cert.pem), sha256 `870f56d009d8aeb95b716b0e7b0020225d542c4b283b9ed896edf97428d6712e`) è la Starfield Services Root CA G2, usata da `kvsServer` per AWS KVS.

## 3. Cosa invia il server oggi

```
$ openssl s_client -connect security-app-eu.eufylife.com:443 \
    -servername security-app-eu.eufylife.com -showcerts </dev/null 2>/dev/null \
  | sed -n '/BEGIN CERT/,/END CERT/p' > chain.pem

[0] subject=CN=*.eufylife.com
    issuer =C=US, O=Amazon, CN=Amazon RSA 2048 M01
    notBefore=Oct 27 00:00:00 2026 GMT
    notAfter =May 12 23:59:59 2027 GMT
[1] subject=C=US, O=Amazon, CN=Amazon RSA 2048 M01
    issuer =C=US, O=Amazon, CN=Amazon Root CA 1
[2] subject=C=US, O=Amazon, CN=Amazon Root CA 1
    issuer =C=US, ST=Arizona, L=Scottsdale, O=Starfield Technologies, Inc.,
             CN=Starfield Services Root Certificate Authority - G2
```

Il server invia l'Amazon Root CA 1 **cross-signed** (emesso da Starfield G2), non la variante self-signed.

## 4. Riproduzione del fallimento

```
$ openssl verify -CAfile eufy.crt -untrusted chain.pem chain.pem
C=US, O=Amazon, CN=Amazon Root CA 1
error 20 at 2 depth lookup: unable to get local issuer certificate
error chain.pem: verification failed
```

Errore 20 = `X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY`. OpenSSL 1.0.x lo traduce nell'alert TLS **`unknown_ca`** (`ssl_verify_alarm_type()` in `ssl/s3_both.c`), che è esattamente quello che invia la cam.

## 5. Verifica della correzione

```
$ cat eufy.crt AmazonRootCA1.pem > eufy_fixed.crt
$ openssl verify -CAfile eufy_fixed.crt -untrusted chain.pem chain.pem
chain.pem: OK
```

Aggiungere l'Amazon Root CA 1 **self-signed** è sufficiente anche se il server invia la variante cross-signed: OpenSSL associa la root self-signed fidata alla root cross-signed presentata per subject e chiave pubblica. Anche aggiungere Starfield G2 funziona, ma non è necessario.

Aggiungere solo la root cross-signed **non** funziona (`error 2`), perché non è self-signed e manca ancora il suo emittente (Starfield G2).

## 6. Perché il bootloader non blocca la patch

Dalla stessa famiglia di firmware:

- `bootcmd=sf probe; sf read 0x80600000 0x40000 0x280000; bootm 0x80600000`
- il kernel è una uImage legacy (`27 05 19 56`), non una FIT image firmata
- `bootargs` non contiene `dm-verity`
- rootfs e appfs sono normali immagini squashfs 4.0 montate da `mtdblock2` / `mtdblock3`
- nessun controllo di hash/firma negli script di init

u-boot è l'Ingenic `U-Boot SPL 2013.07`, senza verified-boot attivo.

## 7. File modificati

Dentro `appfs` cambiano solo questi due file:

```
etc/eufy.crt   7015 -> 8203 byte (da 4 a 5 certificati)
etc/cert.pem   1424 -> 2612 byte (da 1 a 2 certificati)
```

Tutto il resto è identico byte per byte. Il nuovo `appfs` è circa 2 KB più grande; la partizione ha ancora ~1,3 MB liberi.

---

**Nota sull'IA:** questo documento è stato prodotto con il supporto di un agente di coding IA (OpenCode); vedi la sezione "Nota sull'IA" nel [README](../README.it.md#nota-sullia). I comandi qui sopra sono riproducibili per verificarne le affermazioni.
