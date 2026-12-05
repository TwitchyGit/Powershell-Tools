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




1. Inventory (read-only)
$Services = Get-CimInstance -ClassName Win32_Service |
    Where-Object { "$($_.DisplayName) $($_.PathName)" -match 'CyberArk|PrivateArk' } |
    Where-Object { $_.DisplayName -notmatch 'Remote Control' }
$UninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
)
$UninstallKeys = Get-ChildItem -Path $UninstallRoots | Where-Object {
    $Item = Get-ItemProperty -LiteralPath $_.PSPath
    $Text = "$($Item.DisplayName) $($Item.Publisher) $($Item.InstallLocation)"
    $Text -match 'CyberArk|PrivateArk' -and $Item.DisplayName -notmatch 'Client'
}
$VendorKeys = @(
    'HKLM:\SOFTWARE\CyberArk'
    'HKLM:\SOFTWARE\PrivateArk'
    'HKLM:\SOFTWARE\WOW6432Node\CyberArk'
    'HKLM:\SOFTWARE\WOW6432Node\PrivateArk'
) | Where-Object { Test-Path -Path $_ } | Get-Item
$RegKeys = @($UninstallKeys) + @($VendorKeys)
$ShieldRoot = "${env:ProgramFiles(x86)}\InstallShield Installation Information"
$ShieldFolders = Get-ChildItem -LiteralPath $ShieldRoot -Directory -Force | Where-Object {
    $_.Name -in $UninstallKeys.PSChildName.Replace('InstallShield_', '') -or
    (Get-ChildItem -LiteralPath $_.FullName -File -Force | Select-String -Pattern 'CyberArk|PrivateArk' -List)
}
$Services | Format-Table -Property Name, DisplayName, State
$RegKeys.Name
$ShieldFolders.FullName
Read all three lists. Anything not Vault or PADR: stop and send me output. If $UninstallKeys is empty, Replace line errors; other results still valid.

2. Back up, then remove
$SavePath = "$BackupPath\ForcedRemoval"
New-Item -ItemType Directory -Path $SavePath -Force
$Number = 0
$ExportFailed = $false
$ServiceKeys = $Services | ForEach-Object { "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\$($_.Name)" }
foreach ($Key in @($RegKeys.Name) + @($ServiceKeys) | Where-Object { $_ }) {
    $Number++
    reg.exe export $Key "$SavePath\Key$Number.reg" /y
    if ($LASTEXITCODE -ne 0) {
        $ExportFailed = $true
    }
}
$ExportFailed
Continue only if last line is False.

foreach ($Service in $Services) {
    Stop-Service -Name $Service.Name -Force -ErrorAction SilentlyContinue
    sc.exe delete $Service.Name
}
$RegKeys | ForEach-Object { Remove-Item -LiteralPath $_.PSPath -Recurse -Confirm }
$ShieldFolders | Move-Item -Destination $SavePath -Confirm
3. Restart, then rename folders
Restart-Computer -Confirm
