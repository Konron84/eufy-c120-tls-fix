# Diagnosis notes

**English** | [Italiano](diagnosis.it.md)

## 1. Where the trust store comes from

The main application `/system/bin/home_security` uses libcurl for the eufy cloud API. The relevant strings in the binary:

```
/system/etc/eufy.crt
crt config
crt not config
curl_easy_init Fail
https://security-app-cn-qa.anker-in.com
https://security-app-eu.eufylife.com
```

Disassembly around the CA setup (firmware 3.1.9.7):

```asm
; open("/system/etc/eufy.crt", O_RDONLY)
lui   $v0, 0x96
addiu $a0, $v0, -0x14e4        ; "/system/etc/eufy.crt"
move  $a1, $zero               ; O_RDONLY
jal   open

; if the file exists:
curl_easy_setopt(curl, 81,   2)      ; CURLOPT_SSL_VERIFYHOST
curl_easy_setopt(curl, 64,   1)      ; CURLOPT_SSL_VERIFYPEER
curl_easy_setopt(curl, 10065, path)  ; CURLOPT_CAINFO
```

`CURLOPT_SSL_VERIFYHOST` = 81, `CURLOPT_SSL_VERIFYPEER` = 64, `CURLOPT_CAINFO` = 10065 (`CURLOPTTYPE_STRINGPOINT + 65`).

So `/system/etc/eufy.crt` is the **CA bundle** for the cloud connection. Every certificate in it is treated as a trust anchor.

## 2. Contents of the original bundle

`/system/etc/eufy.crt` (7015 bytes, 4 certificates; copy in [`stock/eufy.crt`](../stock/eufy.crt), sha256 `be725495969b2a3484bc3449d0a8d606ea7f747985587ca2766e8ef028708b7a`):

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

`/system/etc/cert.pem` (1424 bytes, 1 certificate; copy in [`stock/cert.pem`](../stock/cert.pem), sha256 `870f56d009d8aeb95b716b0e7b0020225d542c4b283b9ed896edf97428d6712e`) is the Starfield Services Root CA G2, used by `kvsServer` for AWS KVS.

## 3. What the server sends today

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

The server sends the **cross-signed** Amazon Root CA 1 (issued by Starfield G2), not the self-signed variant.

## 4. Failure reproduction

```
$ openssl verify -CAfile eufy.crt -untrusted chain.pem chain.pem
C=US, O=Amazon, CN=Amazon Root CA 1
error 20 at 2 depth lookup: unable to get local issuer certificate
error chain.pem: verification failed
```

Error 20 = `X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY`. OpenSSL 1.0.x maps it to TLS alert **`unknown_ca`** (`ssl_verify_alarm_type()` in `ssl/s3_both.c`), which is what the camera sends.

## 5. Fix verification

```
$ cat eufy.crt AmazonRootCA1.pem > eufy_fixed.crt
$ openssl verify -CAfile eufy_fixed.crt -untrusted chain.pem chain.pem
chain.pem: OK
```

Adding the **self-signed** Amazon Root CA 1 is sufficient even though the server sends the cross-signed variant: OpenSSL matches the trusted self-signed root to the presented cross-signed root by subject and public key. Adding Starfield G2 also works, but is not required.

Adding only the cross-signed root does **not** work (`error 2`), because it is not self-signed and its issuer (Starfield G2) is still missing.

## 6. Why the bootloader does not block the patch

From the same firmware family:

- `bootcmd=sf probe; sf read 0x80600000 0x40000 0x280000; bootm 0x80600000`
- kernel is a legacy uImage (`27 05 19 56`), not a signed FIT image
- `bootargs` contains no `dm-verity`
- rootfs and appfs are plain squashfs 4.0 images mounted from `mtdblock2` / `mtdblock3`
- no hash/signature checks in the init scripts

u-boot is Ingenic `U-Boot SPL 2013.07`, with no verified-boot support enabled.

## 7. Files touched

Only these two files change inside `appfs`:

```
etc/eufy.crt   7015 -> 8203 bytes (4 -> 5 certs)
etc/cert.pem   1424 -> 2612 bytes (1 -> 2 certs)
```

Everything else is byte-identical. The new `appfs` is about 2 KB larger; the partition has ~1.3 MB free.

---

**AI disclosure:** this document was produced with the assistance of an AI coding agent (OpenCode); see the "AI disclosure" section in the [README](../README.md#ai-disclosure). The commands above are reproducible so the claims can be verified independently.
