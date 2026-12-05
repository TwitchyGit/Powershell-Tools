orced removal means deleting Windows Installer registration by hand. msiexec has no force switch. Not tested on CyberArk Vault.

Warning: Deleting wrong registry key can break installed software or Windows. Take VM snapshot or full system backup before you start. Run on DR host only. Answer Confirm prompts one at a time and read each path.

Run all blocks in same elevated window.

1. Find installer records
$ProductRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18\Products'
Get-ChildItem -Path $ProductRoot | ForEach-Object {
    $Info = Get-ItemProperty -Path "$($_.PSPath)\InstallProperties" -ErrorAction SilentlyContinue
    if ($Info.DisplayName -match 'CyberArk|PrivateArk') {
        [PSCustomObject]@{
            PackedCode      = $_.PSChildName
            DisplayName     = $Info.DisplayName
            UninstallString = $Info.UninstallString
        }
    }
} | Format-List
2. Set codes for stuck product only

$PackedCode is 32 characters from step 1. $ProductCode is {GUID} in UninstallString.

$PackedCode = 'paste-32-characters'
$ProductCode = '{paste-GUID}'
3. Export, then delete

Block stops if either code is malformed. Empty code would otherwise target whole product list.

if ($PackedCode -match '^[0-9A-F]{32}$' -and $ProductCode -match '^\{[0-9A-F-]{36}\}$') {
    $Uninstall = 'Microsoft\Windows\CurrentVersion\Uninstall'
    $Targets = @(
        "$ProductRoot\$PackedCode"
        "HKLM:\SOFTWARE\Classes\Installer\Products\$PackedCode"
        "HKLM:\SOFTWARE\Classes\Installer\Features\$PackedCode"
        "HKLM:\SOFTWARE\$Uninstall\$ProductCode"
        "HKLM:\SOFTWARE\WOW6432Node\$Uninstall\$ProductCode"
        "HKLM:\SOFTWARE\WOW6432Node\$Uninstall\InstallShield_$ProductCode"
    ) | Where-Object { Test-Path -Path $_ }
    New-Item -ItemType Directory -Path 'C:\Temp\VaultReg' -Force
    $Number = 0
    foreach ($Target in $Targets) {
        $Number++
        reg.exe export ($Target -replace ':', '') "C:\Temp\VaultReg\Key$Number.reg" /y
        if ($LASTEXITCODE -eq 0) {
            Remove-Item -Path $Target -Recurse -Confirm
        } else {
            Write-Error -Message "Export failed, key kept: $Target"
        }
    }
} else {
    Write-Error -Message 'PackedCode or ProductCode is not valid. Nothing changed.'
}
4. InstallShield cache and services
Get-ChildItem -Path "${env:ProgramFiles(x86)}\InstallShield Installation Information" -Force
Move-Item -LiteralPath "${env:ProgramFiles(x86)}\InstallShield Installation Information\$ProductCode" `
    -Destination 'C:\Temp\VaultReg' -Confirm
Get-CimInstance -ClassName Win32_Service |
    Where-Object { $_.PathName -match 'PrivateArk' } |
    Format-Table -Property Name, State, PathName

For each leftover Vault or PADR service:

sc.exe delete "paste-service-name"
5. Restart, rename, install

Restart. Repeat steps 2 to 4 for PADR if it is also stuck. Rename leftover folders (section 7.3). Install (section 7.4).

If installer still says already installed, list CyberArk's own keys and send me output. Do not delete yet:

Get-ChildItem -Path 'HKLM:\SOFTWARE\WOW6432Node\CyberArk', 'HKLM:\SOFTWARE\WOW6432Node\PrivateArk' `
    -Recurse -ErrorAction SilentlyContinue | Select-Object -Property Name

Also send exact removal error. If step 1 returns nothing, product is not MSI registered: send output of that and InstallShield Installation Information listing.
