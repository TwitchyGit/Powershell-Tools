1. InstallShield folders
$ShieldRoot = "${env:ProgramFiles(x86)}\InstallShield Installation Information"
Get-ChildItem -LiteralPath $ShieldRoot -Directory -Force | ForEach-Object {
    $Match = Get-ChildItem -LiteralPath $_.FullName -File -Force |
        Select-String -Pattern 'CyberArk|PrivateArk' -List |
        Select-Object -First 1
    [PSCustomObject]@{
        Guid  = $_.Name
        Match = $Match.Line
        Files = (Get-ChildItem -LiteralPath $_.FullName -File -Force).Name -join ', '
    }
} | Format-List
2. Uninstall entries
$UninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
Get-ItemProperty -Path $UninstallRoots |
    Where-Object { "$($_.DisplayName) $($_.Publisher) $($_.InstallLocation)" -match 'CyberArk|PrivateArk' } |
    Format-List -Property DisplayName, DisplayVersion, PSChildName, UninstallString
3. CyberArk’s own keys
$VendorRoots = @(
    'HKLM:\SOFTWARE\CyberArk'
    'HKLM:\SOFTWARE\PrivateArk'
    'HKLM:\SOFTWARE\WOW6432Node\CyberArk'
    'HKLM:\SOFTWARE\WOW6432Node\PrivateArk'
) | Where-Object { Test-Path -Path $_ }
Get-ChildItem -Path $VendorRoots -Recurse -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty Name
4. If step 1 finds Vault folder with setup.exe
Run its own remove mode:

$ProductCode = '{paste-GUID}'
$ShieldSetup = Join-Path -Path $ShieldRoot -ChildPath "$ProductCode\setup.exe"
Start-Process -FilePath $ShieldSetup -ArgumentList '-runfromtemp -l0x0409 -removeonly' -Wait
If that fails, move folder aside, restart and try install:

Warning: Move only the folder whose GUID belongs to stuck Vault or PADR. Wrong folder breaks uninstall of other software.

New-Item -ItemType Directory -Path 'C:\Temp\VaultShield' -Force
Move-Item -LiteralPath "$ShieldRoot\$ProductCode" -Destination 'C:\Temp\VaultShield' -Confirm
