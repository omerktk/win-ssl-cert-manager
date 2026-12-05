# Win SSL Cert Manager (`win-ssl-cert-manager`)

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011%20%7C%20Server-0078D6?logo=windows)](https://learn.microsoft.com/en-us/powershell/module/pki/)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell)](https://learn.microsoft.com/en-us/powershell/)
[![Dependencies](https://img.shields.io/badge/Dependencies-None%20(Offline%20Ready)-brightgreen)](#requirements)
[![License](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

An interactive, zero-dependency Windows **PowerShell + Batch** toolkit for generating **CA-signed self-signed SSL/TLS certificates** (`.pfx` + Root CA `.cer`), managing a local certificate library, registering certificates directly into **IIS (`Cert:\LocalMachine\My`)**, and trusting Root CAs in **`Cert:\LocalMachine\Root`** — built for developers, students, homelabs, and on-premise deployments.

---

## Why Use a Root CA + Signed Leaf Certificate?

Most quick scripts generate a bare self-signed certificate that browsers still reject or require per-cert overrides for. **Win SSL Cert Manager** uses a two-tier PKI approach natively via Windows' built-in `PKI` module:

```text
  [ Your Local Root CA ]  ── signs ──▶  [ Server TLS Certificate ]
   (domain-root-ca.cer)                   (domain.pfx with Private Key)
           │                                        │
           ▼                                        ▼
  Cert:\LocalMachine\Root               Cert:\LocalMachine\My (IIS / Kestrel)
  (Trusted by Windows & Browsers)       (Served over HTTPS on Port 443)
```

1. **Full SAN Support (DNS + IP + Wildcards):** Modern browsers (Chrome, Edge, Firefox) require **Subject Alternative Names (SANs)** instead of relying solely on Common Name (`CN`). This tool supports primary domains, wildcards (`*.myapp.local`), and IP addresses (`127.0.0.1`, `192.168.1.10`) in a single certificate.
2. **Instant IIS Visibility:** Sets a readable `FriendlyName` (`<domain> (YYYY-MM-DD)`) and imports the `.pfx` with an exportable private key into `Cert:\LocalMachine\My` so it immediately appears in **IIS Manager -> Server Certificates**.
3. **One-Click Trust & Portability:** Keeps every generated certificate organized in a local `library/` folder so you can copy the `-root-ca.cer` to client machines and trust it with one command.

---

## Features

- **Interactive Certificate Generator (`[1]`):**
  - Prompts for primary domain name, optional extra DNS/IP SANs, validity period (default `1825` days / 5 years), confirmed masked `.pfx` password, and optional export directory.
  - Generates a 2048-bit RSA SHA-256 Root CA (`CA=true`) and Server Authentication (`1.3.6.1.5.5.7.3.1`) certificate.
  - Exports `<domain>.pfx` (full chain via `-ChainOption BuildChain`), `<domain>-root-ca.cer`, and `<domain>-server.cer`.
  - Automatically registers the certificate in IIS (`Cert:\LocalMachine\My`) and offers to trust its Root CA in `Cert:\LocalMachine\Root` (requesting UAC elevation once if not already Administrator).
- **Local SSL Certificate Library (`[2]`):**
  - Lists every generated certificate with domain, SANs, creation/expiry dates, file paths, and live Root CA trust status (`[CA INSTALLED]` / `[CA NOT INSTALLED]`).
  - Select any certificate to install its Root CA, import its `.pfx` into IIS, copy files to another folder, print manual commands, uninstall its CA, or delete it from the library.
- **Quick Root CA Installer (`[3]` & `[4]`):**
  - Install any library Root CA into `Cert:\LocalMachine\Root` or audit which library CAs are currently trusted on the machine.
- **IIS Server Certificate Inspector (`[5]`):**
  - Lists all certificates visible to IIS (`Cert:\LocalMachine\My` with private keys), showing `FriendlyName`, trust chain status (`[TRUSTED]`, `[UNTRUSTED ROOT]`, `[EXPIRED]`), SANs, issuer, expiry, thumbprint, and `[LIBRARY]` badge, with an option to remove stale IIS certificates.
- **Offline & Zero Dependencies:** Uses only built-in Windows PowerShell (`PKI` cmdlets) and `cmd.exe`. No OpenSSL installation required.

---

## Requirements

- **OS:** Windows 10, Windows 11, or Windows Server 2016 / 2019 / 2022 / 2025
- **PowerShell:** Windows PowerShell 5.1+ (built-in)
- **Permissions:** Standard user can create/export certificates and inspect stores; **Administrator** (handled automatically via UAC prompt) is required when writing to `Cert:\LocalMachine\My` or `Cert:\LocalMachine\Root`.

---

## Quick Start

1. **Clone or download** this repository:
   ```bash
   git clone https://github.com/omerktk/win-ssl-cert-manager.git
   cd win-ssl-cert-manager
   ```
2. **Double-click `cert-manager.bat`** (or run from terminal):
   ```cmd
   cert-manager.bat
   ```
3. Choose **`[1]` Create New SSL Certificate**, enter your domain (e.g. `myapp.local`), optional extra SANs (`*.myapp.local,127.0.0.1`), password, and optional export folder.
4. Accept the prompt to register the certificate in IIS and trust the Root CA on your machine.
5. **Map your local domain** (if using a custom `.local` hostname) in `C:\Windows\System32\drivers\etc\hosts`:
   ```text
   127.0.0.1   myapp.local
   ```

---

## Menu Reference

| Option | Action | Description |
|---|---|---|
| `[1]` | **Create New SSL Certificate** | Generates Root CA + CA-signed `.pfx`, saves to `library/`, optionally copies to a custom folder, registers in IIS, and trusts Root CA. |
| `[2]` | **Open SSL Library** | Lists saved certificates and lets you install CA/PFX, copy to another path, view manual commands, uninstall CA, or delete entries. |
| `[3]` | **Quick Install Root CA** | Pick a certificate from `library/` by number and import its `-root-ca.cer` into `Cert:\LocalMachine\Root`. |
| `[4]` | **Check Library CAs** | Verifies which library Root CAs are currently installed in `Cert:\LocalMachine\Root`. |
| `[5]` | **View IIS Server Certificates** | Displays all private-key certificates in `Cert:\LocalMachine\My`, checks chain trust, and lets you remove old certs. |
| `[0]` | **Exit** | Exits the manager. |

---

## Manual CA Trust Commands (Client & Server Machines)

To trust your generated domain on **other laptops/servers** on your LAN, copy only the `*-root-ca.cer` file (never the `.pfx`) and run in an **Administrator PowerShell**:

```powershell
Import-Certificate -FilePath "C:\path\to\myapp.local-root-ca.cer" -CertStoreLocation "Cert:\LocalMachine\Root"
```

Or via `certutil` in an **Administrator Command Prompt**:

```cmd
certutil -addstore -f "Root" "C:\path\to\myapp.local-root-ca.cer"
```

---

## Using the Generated `.pfx` in Your Apps

- **IIS:** Run option `[1]` or `[2] -> [B]` on the IIS server, open **IIS Manager -> Site -> Bindings -> Add `https`**, and select your certificate by its Friendly Name (`myapp.local (YYYY-MM-DD)`).
- **ASP.NET Core / Kestrel (`appsettings.json`):**
  ```json
  {
    "Kestrel": {
      "Endpoints": {
        "Https": {
          "Url": "https://*:443",
          "Certificate": {
            "Path": "certs/myapp.local.pfx",
            "Password": "your-pfx-password"
          }
        }
      }
    }
  }
  ```
- **Node.js (`https.createServer`):**
  ```js
  const fs = require('fs');
  const https = require('https');

  https.createServer({
    pfx: fs.readFileSync('certs/myapp.local.pfx'),
    passphrase: 'your-pfx-password'
  }, app).listen(443);
  ```

---

## Repository Structure

```text
win-ssl-cert-manager/
├── cert-manager.bat     # Double-click launcher (runs cert-manager.ps1)
├── cert-manager.ps1     # Core PKI certificate generator, library & IIS inspector
├── .gitignore           # Excludes library/, *.pfx, *.cer, and private keys
├── CONTRIBUTING.md      # Contribution guidelines
├── LICENSE              # MIT License
└── README.md            # Documentation
```

---

## Security & Best Practices

- **Never commit `library/` or `.pfx` files** to GitHub or share `.pfx` files with client machines. Clients only need the public `*-root-ca.cer` file.
- **Intended scope:** Designed for local development, student labs, testing, and isolated on-premise networks. For public internet domains, use an ACME provider such as [Let's Encrypt](https://letsencrypt.org/).
- **Temporary key cleanup:** Temporary keys created in `Cert:\CurrentUser\My` during generation are automatically removed after exporting `.pfx` and `.cer` files.

---

## Troubleshooting

- **Browser still shows "Not Secure" after importing Root CA:**
  1. Ensure the exact hostname or IP in your browser URL is listed in the certificate's **SANs** (Option `[5]` shows SANs).
  2. Restart your browser completely (Chromium/Edge caches TLS states per session).
  3. Verify Option `[5]` shows `[TRUSTED]` for the certificate.
- **Script execution blocked in PowerShell:** Use `cert-manager.bat`, which invokes PowerShell with `-ExecutionPolicy Bypass`.
- **UAC prompt cancelled:** Certificate files remain safely stored in `library/`; re-run Option `[2]` or `[3]` as Administrator to finish importing into `LocalMachine`.

---

## License

Released under the [MIT License](LICENSE).
