. Find what Windows still records
$UninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$Products = Get-ItemProperty -Path $UninstallRoots |
    Where-Object { $_.DisplayName -match 'CyberArk|PrivateArk|Vault' }
$Products | Format-List -Property DisplayName, DisplayVersion, PSChildName, PSPath, UninstallString
Get-CimInstance -ClassName Win32_Service |
    Where-Object { $_.PathName -match 'PrivateArk' } |
    Format-List -Property Name, DisplayName, State, PathName
2. Try proper uninstall first, with log
If UninstallString uses msiexec, use its GUID:

$ProductCode = '{paste-GUID-here}'
New-Item -ItemType Directory -Path 'C:\Temp' -Force
Start-Process -FilePath 'msiexec.exe' -ArgumentList "/x $ProductCode /L*v C:\Temp\VaultRemove.log" -Wait
If it uses setup.exe, run that string as shown. Restart. Microsoft “Program Install and Uninstall troubleshooter” can also clear broken entry.

3. If entry stays, remove it
Set $ProductCode to Vault server entry only. Not Client, not other components. Export first:

$Key = $Products | Where-Object { $_.PSChildName -eq $ProductCode }
$RegPath = $Key.PSPath -replace '^.*::HKEY_LOCAL_MACHINE', 'HKLM'
reg.exe export $RegPath 'C:\Temp\VaultUninstallKey.reg' /y
Remove-Item -Path $Key.PSPath -Recurse -Confirm
InstallShield cache, if present:

$CachePath = "${env:ProgramFiles(x86)}\InstallShield Installation Information\$ProductCode"
if (Test-Path -LiteralPath $CachePath) {
    Move-Item -LiteralPath $CachePath -Destination 'C:\Temp' -Confirm
}
Leftover service, one at a time, name from step 1:

sc.exe delete "paste-service-name"
Rename leftover folders (section 7.3). Then restart.

4. Install again with log
Start-Process -FilePath "$ServerMedia\setup.exe" -ArgumentList '/debuglog"C:\Temp\VaultSetup.log"' -Wait****
