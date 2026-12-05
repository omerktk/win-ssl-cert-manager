# Contributing to Win SSL Cert Manager

Contributions from developers and students are welcome!

## Guidelines

1. **Zero external dependencies:** Keep scripts compatible with built-in Windows PowerShell 5.1+ (`PKI` module) and Windows Batch so the tool works offline out of the box.
2. **Never commit secrets or certificates:** Do not commit `.pfx`, `.cer`, `.key`, or `library/` files in pull requests.
3. **Test before submitting:**
   - Parse-check PowerShell syntax:
     ```powershell
     $err = $null
     [void][System.Management.Automation.Language.Parser]::ParseFile('.\cert-manager.ps1', [ref]$null, [ref]$err)
     $err
     ```
   - Verify menu flows via `cert-manager.bat` on Windows 10/11 or Windows Server.
4. Open an issue first for major feature proposals, or submit a clear pull request describing what changed and why.
