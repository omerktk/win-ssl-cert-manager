<#
.SYNOPSIS
    Self-Signed SSL Certificate Generator, SSL Library & LocalMachine CA Installer.
.DESCRIPTION
    Creates a dedicated Root CA (.cer) and a CA-signed Server TLS certificate (.pfx),
    stores every generated certificate in an organized local library, exports PFX + CA
    to any chosen path, and lets you select any certificate from the library to install
    its Root CA into Cert:\LocalMachine\Root.
#>
$ErrorActionPreference = 'Stop'

$script:BaseDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:LibraryDir = Join-Path $script:BaseDir 'library'
if (-not (Test-Path $script:LibraryDir)) {
    New-Item -ItemType Directory -Path $script:LibraryDir -Force | Out-Null
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-SafeSlug([string]$Domain) {
    $s = $Domain.Trim().Replace('*', 'wildcard')
    $s = [regex]::Replace($s, '[^a-zA-Z0-9._-]', '_')
    return $s.Trim('.')
}

function Read-ConfirmedPassword {
    while ($true) {
        $p1 = Read-Host "Enter PFX password" -AsSecureString
        $p2 = Read-Host "Confirm PFX password" -AsSecureString
        $b1 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($p1)
        $b2 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($p2)
        try {
            $s1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto($b1)
            $s2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto($b2)
        } finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b1)
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b2)
        }
        if ([string]::IsNullOrEmpty($s1)) {
            Write-Host "[ERROR] Password cannot be empty." -ForegroundColor Red
            continue
        }
        if ($s1 -cne $s2) {
            Write-Host "[ERROR] Passwords do not match. Try again." -ForegroundColor Red
            continue
        }
        return $p1
    }
}

function Test-CaInstalled([string]$CaThumbprint) {
    if ([string]::IsNullOrWhiteSpace($CaThumbprint)) { return $false }
    return (Test-Path "Cert:\LocalMachine\Root\$CaThumbprint")
}

function Install-CaToLocalMachineRoot([string]$CerPath, [string]$DomainLabel) {
    if (-not (Test-Path $CerPath)) {
        Write-Host "[ERROR] CA certificate file not found: $CerPath" -ForegroundColor Red
        return
    }
    if (Test-IsAdmin) {
        $res = Import-Certificate -FilePath $CerPath -CertStoreLocation 'Cert:\LocalMachine\Root'
        Write-Host "[OK] Installed Root CA for '$DomainLabel' into Cert:\LocalMachine\Root (Thumbprint: $($res.Thumbprint))." -ForegroundColor Green
    } else {
        Write-Host "Administrator permission is required for Cert:\LocalMachine\Root. Requesting elevation (UAC)..." -ForegroundColor Yellow
        $escapedPath = $CerPath.Replace("'", "''")
        $cmd = "Import-Certificate -FilePath '$escapedPath' -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null"
        $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd)
        if ($proc.ExitCode -eq 0) {
            Write-Host "[OK] Installed Root CA for '$DomainLabel' into Cert:\LocalMachine\Root." -ForegroundColor Green
        } else {
            Write-Host "[ERROR] Elevated installation failed or was cancelled (Exit code: $($proc.ExitCode))." -ForegroundColor Red
            Write-Host "Manual command (run as Administrator):" -ForegroundColor Gray
            Write-Host "  Import-Certificate -FilePath `"$CerPath`" -CertStoreLocation `"Cert:\LocalMachine\Root`"" -ForegroundColor White
        }
    }
}

function Uninstall-CaFromLocalMachineRoot([string]$CaThumbprint, [string]$DomainLabel) {
    if (-not (Test-CaInstalled $CaThumbprint)) {
        Write-Host "Root CA ($CaThumbprint) is not currently installed in Cert:\LocalMachine\Root." -ForegroundColor Yellow
        return
    }
    if (Test-IsAdmin) {
        Remove-Item "Cert:\LocalMachine\Root\$CaThumbprint" -Force
        Write-Host "[OK] Removed Root CA for '$DomainLabel' from Cert:\LocalMachine\Root." -ForegroundColor Green
    } else {
        Write-Host "Requesting Administrator elevation (UAC) to remove Root CA..." -ForegroundColor Yellow
        $cmd = "Remove-Item 'Cert:\LocalMachine\Root\$CaThumbprint' -Force"
        $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd)
        if ($proc.ExitCode -eq 0) {
            Write-Host "[OK] Removed Root CA for '$DomainLabel' from Cert:\LocalMachine\Root." -ForegroundColor Green
        } else {
            Write-Host "[ERROR] Removal failed or was cancelled." -ForegroundColor Red
        }
    }
}

function Install-PfxToLocalMachineMy([string]$PfxPath, [string]$DomainLabel) {
    if (-not (Test-Path $PfxPath)) {
        Write-Host "[ERROR] PFX file not found: $PfxPath" -ForegroundColor Red
        return
    }
    $pwd = Read-Host "Enter PFX password for '$DomainLabel'" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd)
    try {
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
    Install-CertsToMachineStore -PfxPath $PfxPath -PfxPlainPassword $plain -CaCerPath '' -DomainLabel $DomainLabel
}

function Install-CertsToMachineStore([string]$PfxPath, [string]$PfxPlainPassword, [string]$CaCerPath, [string]$DomainLabel) {
    $doPfx = -not [string]::IsNullOrWhiteSpace($PfxPath)
    $doCa  = -not [string]::IsNullOrWhiteSpace($CaCerPath)
    if (-not $doPfx -and -not $doCa) { return }

    if (Test-IsAdmin) {
        if ($doPfx) {
            $secPwd = ConvertTo-SecureString $PfxPlainPassword -AsPlainText -Force
            $res = Import-PfxCertificate -FilePath $PfxPath -CertStoreLocation 'Cert:\LocalMachine\My' -Password $secPwd -Exportable
            Write-Host "[OK] Imported '$DomainLabel' into IIS store (Cert:\LocalMachine\My | Thumbprint: $($res.Thumbprint))." -ForegroundColor Green
        }
        if ($doCa) {
            $caRes = Import-Certificate -FilePath $CaCerPath -CertStoreLocation 'Cert:\LocalMachine\Root'
            Write-Host "[OK] Installed Root CA for '$DomainLabel' into Cert:\LocalMachine\Root (Thumbprint: $($caRes.Thumbprint))." -ForegroundColor Green
        }
    } else {
        Write-Host "Administrator permission is required to register in IIS (Cert:\LocalMachine\My). Requesting elevation (UAC)..." -ForegroundColor Yellow
        $cmds = @()
        if ($doPfx) {
            $escPfx = $PfxPath.Replace("'", "''")
            $escPwd = $PfxPlainPassword.Replace("'", "''")
            $cmds += "`$p = ConvertTo-SecureString '$escPwd' -AsPlainText -Force; Import-PfxCertificate -FilePath '$escPfx' -CertStoreLocation 'Cert:\LocalMachine\My' -Password `$p -Exportable | Out-Null"
        }
        if ($doCa) {
            $escCa = $CaCerPath.Replace("'", "''")
            $cmds += "Import-Certificate -FilePath '$escCa' -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null"
        }
        $fullCmd = $cmds -join '; '
        $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $fullCmd)
        if ($proc.ExitCode -eq 0) {
            if ($doPfx) { Write-Host "[OK] Imported '$DomainLabel' into IIS store (Cert:\LocalMachine\My)." -ForegroundColor Green }
            if ($doCa)  { Write-Host "[OK] Installed Root CA for '$DomainLabel' into Cert:\LocalMachine\Root." -ForegroundColor Green }
        } else {
            Write-Host "[WARN] Elevated import failed or was cancelled (Exit code: $($proc.ExitCode))." -ForegroundColor Yellow
            Write-Host "       Files are still saved in the library; you can install anytime via Option [2] or [3]." -ForegroundColor Gray
        }
    }
}

function Get-LibraryItems {
    $items = @()
    $dirs = Get-ChildItem -Path $script:LibraryDir -Directory | Sort-Object Name -Descending
    foreach ($d in $dirs) {
        $metaPath = Join-Path $d.FullName 'info.json'
        if (Test-Path $metaPath) {
            try {
                $m = Get-Content -Raw -Encoding UTF8 $metaPath | ConvertFrom-Json
                $items += [PSCustomObject]@{
                    Folder           = $d.FullName
                    FolderName       = $d.Name
                    Domain           = $m.domain
                    Sans             = @($m.sans)
                    CreatedAt        = $m.createdAt
                    ExpiresAt        = $m.expiresAt
                    PfxPath          = Join-Path $d.FullName $m.pfxFile
                    CaCerPath        = Join-Path $d.FullName $m.caCerFile
                    ServerCerPath    = Join-Path $d.FullName $m.serverCerFile
                    CaThumbprint     = $m.caThumbprint
                    ServerThumbprint = $m.serverThumbprint
                    ExportPath       = $m.exportPath
                }
            } catch {
                # Ignore malformed entry
            }
        }
    }
    return $items
}

function Show-LibraryList {
    $items = Get-LibraryItems
    Write-Host "`n==================== SSL CERTIFICATE LIBRARY ====================" -ForegroundColor Cyan
    if ($items.Count -eq 0) {
        Write-Host "  (No certificates in library yet. Choose [1] to create one.)" -ForegroundColor Yellow
        return @()
    }
    for ($i = 0; $i -lt $items.Count; $i++) {
        $it = $items[$i]
        $num = $i + 1
        $trusted = Test-CaInstalled $it.CaThumbprint
        $trustTag = if ($trusted) { '[CA INSTALLED]' } else { '[CA NOT INSTALLED]' }
        $trustCol = if ($trusted) { [ConsoleColor]::Green } else { [ConsoleColor]::Yellow }
        Write-Host ("  [{0}] {1,-30} " -f $num, $it.Domain) -NoNewline -ForegroundColor White
        Write-Host $trustTag -ForegroundColor $trustCol
        Write-Host ("      Created: {0} | Expires: {1}" -f $it.CreatedAt, $it.ExpiresAt) -ForegroundColor Gray
        Write-Host ("      SANs   : {0}" -f ($it.Sans -join ', ')) -ForegroundColor DarkGray
        Write-Host ("      PFX    : {0}" -f $it.PfxPath) -ForegroundColor DarkGray
        Write-Host ("      Root CA: {0}" -f $it.CaCerPath) -ForegroundColor DarkGray
    }
    Write-Host "=================================================================" -ForegroundColor Cyan
    return $items
}

function New-SslCertificateFlow {
    Write-Host "`n--- Create New Self-Signed SSL Certificate (Root CA + PFX) ---" -ForegroundColor Cyan
    $domain = (Read-Host "Enter primary domain name (e.g. myapp.local)").Trim()
    if ([string]::IsNullOrWhiteSpace($domain)) {
        Write-Host "[ERROR] Domain name is required." -ForegroundColor Red
        return
    }

    $extraInput = (Read-Host "Extra DNS names or IPs (comma-separated, optional, e.g. *.myapp.local,127.0.0.1)").Trim()
    $allSans = New-Object System.Collections.Generic.List[string]
    $allSans.Add($domain)
    if (-not [string]::IsNullOrWhiteSpace($extraInput)) {
        foreach ($part in $extraInput.Split(',')) {
            $t = $part.Trim()
            if (-not [string]::IsNullOrWhiteSpace($t) -and -not $allSans.Contains($t)) {
                $allSans.Add($t)
            }
        }
    }

    $daysIn = (Read-Host "Validity in days [1825 = 5 years]").Trim()
    $days = 1825
    if (-not [string]::IsNullOrWhiteSpace($daysIn)) {
        if (-not [int]::TryParse($daysIn, [ref]$days) -or $days -lt 1 -or $days -gt 36500) {
            Write-Host "[ERROR] Validity days must be between 1 and 36500." -ForegroundColor Red
            return
        }
    }

    $pfxPwd = Read-ConfirmedPassword
    $bstrTmp = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pfxPwd)
    try {
        $pfxPlain = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstrTmp)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstrTmp)
    }

    $exportDir = (Read-Host "Output folder path to copy PFX & Root CA (press ENTER to keep in library only)").Trim()
    if (-not [string]::IsNullOrWhiteSpace($exportDir)) {
        if (-not (Test-Path $exportDir)) {
            New-Item -ItemType Directory -Path $exportDir -Force | Out-Null
        }
    }

    $slug = Get-SafeSlug $domain
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $entryDir = Join-Path $script:LibraryDir ("${slug}_${stamp}")
    New-Item -ItemType Directory -Path $entryDir -Force | Out-Null

    $pfxFile       = "${slug}.pfx"
    $caCerFile     = "${slug}-root-ca.cer"
    $serverCerFile = "${slug}-server.cer"

    $pfxPath       = Join-Path $entryDir $pfxFile
    $caCerPath     = Join-Path $entryDir $caCerFile
    $serverCerPath = Join-Path $entryDir $serverCerFile

    # Build SAN extension text (supports both DNS names and IP addresses)
    $sanEntries = @()
    foreach ($entry in $allSans) {
        $ipObj = $null
        if ([System.Net.IPAddress]::TryParse($entry, [ref]$ipObj)) {
            $sanEntries += "ipaddress=$entry"
        } else {
            $sanEntries += "dns=$entry"
        }
    }
    $sanExt = "2.5.29.17={text}" + ($sanEntries -join '&')

    $now = Get-Date
    $caNotAfter  = $now.AddDays([Math]::Max($days, 3650))
    $srvNotAfter = $now.AddDays($days)

    $caCert  = $null
    $srvCert = $null
    try {
        Write-Host "`nGenerating Root CA and Server Certificate..." -ForegroundColor Cyan
        $caCert = New-SelfSignedCertificate `
            -Subject "CN=$domain Root CA" `
            -KeyAlgorithm RSA `
            -KeyLength 2048 `
            -HashAlgorithm SHA256 `
            -KeyUsageProperty Sign `
            -KeyUsage CertSign, CRLSign `
            -TextExtension @('2.5.29.19={critical}{text}ca=true&pathlength=0') `
            -CertStoreLocation 'Cert:\CurrentUser\My' `
            -NotAfter $caNotAfter

        $srvCert = New-SelfSignedCertificate `
            -Subject "CN=$domain" `
            -FriendlyName "$domain ($($now.ToString('yyyy-MM-dd')))" `
            -Signer $caCert `
            -KeyAlgorithm RSA `
            -KeyLength 2048 `
            -HashAlgorithm SHA256 `
            -KeyExportPolicy Exportable `
            -KeyUsage DigitalSignature, KeyEncipherment `
            -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.1', $sanExt) `
            -CertStoreLocation 'Cert:\CurrentUser\My' `
            -NotAfter $srvNotAfter

        Export-Certificate -Cert $caCert -FilePath $caCerPath -Type CERT | Out-Null
        Export-Certificate -Cert $srvCert -FilePath $serverCerPath -Type CERT | Out-Null
        Export-PfxCertificate -Cert $srvCert -FilePath $pfxPath -Password $pfxPwd -ChainOption BuildChain | Out-Null

        $copiedExport = ''
        if (-not [string]::IsNullOrWhiteSpace($exportDir)) {
            $destPfx = Join-Path $exportDir $pfxFile
            $destCa  = Join-Path $exportDir $caCerFile
            Copy-Item -Path $pfxPath -Destination $destPfx -Force
            Copy-Item -Path $caCerPath -Destination $destCa -Force
            $copiedExport = $exportDir
        }

        $meta = [ordered]@{
            domain           = $domain
            sans             = @($allSans)
            createdAt        = $now.ToString('yyyy-MM-dd HH:mm:ss')
            expiresAt        = $srvNotAfter.ToString('yyyy-MM-dd')
            caThumbprint     = $caCert.Thumbprint
            serverThumbprint = $srvCert.Thumbprint
            pfxFile          = $pfxFile
            caCerFile        = $caCerFile
            serverCerFile    = $serverCerFile
            exportPath       = $copiedExport
        }
        $meta | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $entryDir 'info.json') -Encoding UTF8

        Write-Host "`n[SUCCESS] SSL Certificate created and saved to library!" -ForegroundColor Green
        Write-Host "  Domain         : $domain"
        Write-Host "  SANs           : $($allSans -join ', ')"
        Write-Host "  Library Folder : $entryDir"
        Write-Host "  PFX File       : $pfxPath"
        Write-Host "  Root CA (.cer) : $caCerPath"
        if ($copiedExport) {
            Write-Host "  Copied To      : $(Join-Path $copiedExport $pfxFile)" -ForegroundColor Cyan
            Write-Host "                   $(Join-Path $copiedExport $caCerFile)" -ForegroundColor Cyan
        }
        Write-Host "`nManual CA Install Command:" -ForegroundColor Gray
        $cmdTarget = if ($copiedExport) { Join-Path $copiedExport $caCerFile } else { $caCerPath }
        Write-Host "  Import-Certificate -FilePath `"$cmdTarget`" -CertStoreLocation `"Cert:\LocalMachine\Root`"" -ForegroundColor White

        $ansCa = (Read-Host "`nAlso trust Root CA in Cert:\LocalMachine\Root on THIS machine? (Y/N) [Y]").Trim()
        $caToInstall = if ([string]::IsNullOrWhiteSpace($ansCa) -or $ansCa -in @('Y', 'y', 'YES', 'yes')) { $caCerPath } else { '' }

        Write-Host "`nRegistering certificate in IIS (Cert:\LocalMachine\My)..." -ForegroundColor Cyan
        Install-CertsToMachineStore -PfxPath $pfxPath -PfxPlainPassword $pfxPlain -CaCerPath $caToInstall -DomainLabel $domain
    }
    finally {
        $pfxPlain = $null
        # Remove temporary keys from CurrentUser\My so the library remains clean
        if ($srvCert -and (Test-Path "Cert:\CurrentUser\My\$($srvCert.Thumbprint)")) {
            Remove-Item "Cert:\CurrentUser\My\$($srvCert.Thumbprint)" -Force -ErrorAction SilentlyContinue
        }
        if ($caCert -and (Test-Path "Cert:\CurrentUser\My\$($caCert.Thumbprint)")) {
            Remove-Item "Cert:\CurrentUser\My\$($caCert.Thumbprint)" -Force -ErrorAction SilentlyContinue
        }
    }
}

function Manage-LibraryFlow {
    $items = Show-LibraryList
    if ($items.Count -eq 0) { return }

    $pick = (Read-Host "`nSelect certificate number [1-$($items.Count)] (or press ENTER to go back)").Trim()
    if ([string]::IsNullOrWhiteSpace($pick)) { return }
    $idx = 0
    if (-not [int]::TryParse($pick, [ref]$idx) -or $idx -lt 1 -or $idx -gt $items.Count) {
        Write-Host "[ERROR] Invalid selection '$pick'." -ForegroundColor Red
        return
    }
    $sel = $items[$idx - 1]

    Write-Host "`nSelected: $($sel.Domain) ($($sel.FolderName))" -ForegroundColor Cyan
    Write-Host "  [A] Install Root CA into Cert:\LocalMachine\Root on this machine"
    Write-Host "  [B] Import PFX into Cert:\LocalMachine\My (for IIS / Windows services)"
    Write-Host "  [C] Copy PFX + Root CA (.cer) to a folder path"
    Write-Host "  [D] Show manual Import-Certificate command"
    Write-Host "  [E] Uninstall Root CA from Cert:\LocalMachine\Root"
    Write-Host "  [X] Delete this entry from the SSL Library" -ForegroundColor Red
    Write-Host "  [0] Back"

    $act = (Read-Host "Choose action").Trim().ToUpper()
    switch ($act) {
        'A' { Install-CaToLocalMachineRoot $sel.CaCerPath $sel.Domain }
        'B' { Install-PfxToLocalMachineMy $sel.PfxPath $sel.Domain }
        'C' {
            $dest = (Read-Host "Enter destination folder path").Trim()
            if ([string]::IsNullOrWhiteSpace($dest)) { Write-Host "Cancelled." -ForegroundColor Yellow; return }
            if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
            $pfxOut = Join-Path $dest (Split-Path -Leaf $sel.PfxPath)
            $caOut  = Join-Path $dest (Split-Path -Leaf $sel.CaCerPath)
            Copy-Item $sel.PfxPath $pfxOut -Force
            Copy-Item $sel.CaCerPath $caOut -Force
            Write-Host "[OK] Copied to:" -ForegroundColor Green
            Write-Host "  $pfxOut"
            Write-Host "  $caOut"
        }
        'D' {
            Write-Host "`nRun in elevated PowerShell (Administrator):" -ForegroundColor Gray
            Write-Host "Import-Certificate -FilePath `"$($sel.CaCerPath)`" -CertStoreLocation `"Cert:\LocalMachine\Root`"" -ForegroundColor White
        }
        'E' { Uninstall-CaFromLocalMachineRoot $sel.CaThumbprint $sel.Domain }
        'X' {
            $conf = (Read-Host "Type DELETE to remove '$($sel.FolderName)' from library").Trim()
            if ($conf -ceq 'DELETE') {
                Remove-Item -Path $sel.Folder -Recurse -Force
                Write-Host "[OK] Deleted $($sel.FolderName) from library." -ForegroundColor Green
            } else {
                Write-Host "Cancelled." -ForegroundColor Yellow
            }
        }
        default { }
    }
}

function Quick-InstallCaFlow {
    $items = Show-LibraryList
    if ($items.Count -eq 0) { return }
    $pick = (Read-Host "`nEnter certificate number [1-$($items.Count)] to install its Root CA into Cert:\LocalMachine\Root").Trim()
    $idx = 0
    if (-not [int]::TryParse($pick, [ref]$idx) -or $idx -lt 1 -or $idx -gt $items.Count) {
        Write-Host "[ERROR] Invalid selection." -ForegroundColor Red
        return
    }
    $sel = $items[$idx - 1]
    Install-CaToLocalMachineRoot $sel.CaCerPath $sel.Domain
}

function Show-InstalledCasFlow {
    $items = Get-LibraryItems
    Write-Host "`n=== Library Root CAs Status on This Machine (Cert:\LocalMachine\Root) ===" -ForegroundColor Cyan
    if ($items.Count -eq 0) {
        Write-Host "  No certificates in library." -ForegroundColor Yellow
        return
    }
    foreach ($it in $items) {
        $installed = Test-CaInstalled $it.CaThumbprint
        $tag = if ($installed) { 'INSTALLED' } else { 'NOT INSTALLED' }
        $col = if ($installed) { [ConsoleColor]::Green } else { [ConsoleColor]::DarkGray }
        Write-Host ("  [{0,-13}] {1} (CA Thumbprint: {2})" -f $tag, $it.Domain, $it.CaThumbprint) -ForegroundColor $col
    }
}

function Show-IisCertificatesFlow {
    Write-Host "`n================ IIS SERVER CERTIFICATES (Cert:\LocalMachine\My) ================" -ForegroundColor Cyan
    $certs = @(Get-ChildItem -Path 'Cert:\LocalMachine\My' | Where-Object { $_.HasPrivateKey } | Sort-Object NotAfter -Descending)
    if ($certs.Count -eq 0) {
        Write-Host "  (No certificates with private keys found in Cert:\LocalMachine\My for IIS.)" -ForegroundColor Yellow
        return
    }

    $libThumbprints = @{}
    foreach ($it in (Get-LibraryItems)) {
        if ($it.ServerThumbprint) { $libThumbprints[$it.ServerThumbprint.ToUpper()] = $it.Domain }
    }

    for ($i = 0; $i -lt $certs.Count; $i++) {
        $c = $certs[$i]
        $num = $i + 1
        $friendly = if ([string]::IsNullOrWhiteSpace($c.FriendlyName)) { '(none)' } else { $c.FriendlyName }

        $chain = New-Object System.Security.Cryptography.X509Certificates.X509Chain
        $chain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
        $trusted = $chain.Build($c)
        $expired = ($c.NotAfter -lt (Get-Date))

        $statusTag = if ($expired) { '[EXPIRED]' } elseif ($trusted) { '[TRUSTED]' } else { '[UNTRUSTED ROOT]' }
        $statusCol = if ($expired) { [ConsoleColor]::Red } elseif ($trusted) { [ConsoleColor]::Green } else { [ConsoleColor]::Yellow }
        $libTag = if ($libThumbprints.ContainsKey($c.Thumbprint.ToUpper())) { ' [LIBRARY]' } else { '' }

        $sanExt = $c.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' } | Select-Object -First 1
        $sanStr = if ($sanExt) { ($sanExt.Format($false) -replace '\r?\n', ', ').Trim() } else { '(none)' }

        Write-Host ("  [{0}] Friendly Name : {1}" -f $num, $friendly) -NoNewline -ForegroundColor White
        Write-Host ("  $statusTag$libTag") -ForegroundColor $statusCol
        Write-Host ("      Issued To     : {0}" -f $c.Subject) -ForegroundColor Gray
        Write-Host ("      Issued By     : {0}" -f $c.Issuer) -ForegroundColor DarkGray
        Write-Host ("      Expires       : {0}" -f $c.NotAfter.ToString('yyyy-MM-dd HH:mm')) -ForegroundColor DarkGray
        Write-Host ("      SANs          : {0}" -f $sanStr) -ForegroundColor DarkGray
        Write-Host ("      Thumbprint    : {0}" -f $c.Thumbprint) -ForegroundColor DarkGray
    }
    Write-Host "=================================================================================" -ForegroundColor Cyan

    $pick = (Read-Host "`nEnter number [1-$($certs.Count)] to remove from IIS (Cert:\LocalMachine\My), or press ENTER to go back").Trim()
    if ([string]::IsNullOrWhiteSpace($pick)) { return }
    $idx = 0
    if (-not [int]::TryParse($pick, [ref]$idx) -or $idx -lt 1 -or $idx -gt $certs.Count) {
        Write-Host "[ERROR] Invalid selection '$pick'." -ForegroundColor Red
        return
    }
    $target = $certs[$idx - 1]
    $conf = (Read-Host "Type REMOVE to delete '$($target.Subject)' ($($target.Thumbprint)) from IIS store").Trim()
    if ($conf -ceq 'REMOVE') {
        $tp = $target.Thumbprint
        if (Test-IsAdmin) {
            Remove-Item "Cert:\LocalMachine\My\$tp" -Force
            Write-Host "[OK] Removed certificate $tp from Cert:\LocalMachine\My." -ForegroundColor Green
        } else {
            Write-Host "Requesting Administrator elevation (UAC)..." -ForegroundColor Yellow
            $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "Remove-Item 'Cert:\LocalMachine\My\$tp' -Force")
            if ($proc.ExitCode -eq 0) {
                Write-Host "[OK] Removed certificate $tp from Cert:\LocalMachine\My." -ForegroundColor Green
            } else {
                Write-Host "[ERROR] Removal failed or was cancelled." -ForegroundColor Red
            }
        }
    } else {
        Write-Host "Cancelled." -ForegroundColor Yellow
    }
}

# ---------- Main Menu ----------
while ($true) {
    $adminTag = if (Test-IsAdmin) { 'Administrator' } else { 'Standard User (UAC prompt on CA install)' }
    Write-Host "=================================================================" -ForegroundColor Cyan
    Write-Host "  Self-Signed SSL Certificate Manager & CA Library" -ForegroundColor Cyan
    Write-Host "=================================================================" -ForegroundColor Cyan
    Write-Host "  Library : $($script:LibraryDir)"
    Write-Host "  Mode    : $adminTag"
    Write-Host "-----------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [1] Create New SSL Certificate (Domain + Password -> PFX + CA + IIS)" -ForegroundColor Green
    Write-Host "  [2] Open SSL Library (View, Install CA/PFX, Export, Delete)"
    Write-Host "  [3] Quick Install Root CA from Library to Cert:\LocalMachine\Root"
    Write-Host "  [4] Check Which Library CAs Are Installed on This Machine"
    Write-Host "  [5] View IIS Server Certificates (Cert:\LocalMachine\My)"
    Write-Host "  [0] Exit"
    Write-Host ""

    $choice = (Read-Host "Choose an option [0-5]").Trim()
    try {
        switch ($choice) {
            '1' { New-SslCertificateFlow }
            '2' { Manage-LibraryFlow }
            '3' { Quick-InstallCaFlow }
            '4' { Show-InstalledCasFlow }
            '5' { Show-IisCertificatesFlow }
            '0' { exit 0 }
            default { Write-Host "Invalid option '$choice'." -ForegroundColor Yellow }
        }
    } catch {
        Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    }
    Write-Host ""
    Read-Host "Press ENTER to continue" | Out-Null
    Clear-Host
}
