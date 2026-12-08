<#
.SYNOPSIS
Checks that an account can log on at the console of one or more computers.

.DESCRIPTION
Runs an interactive logon with the Windows LogonUser API, the same logon right that runas /user needs.
Remote computers are reached with PowerShell remoting. It does not check RDP or remoting rights for the
account under test. It stops at the first bad password or locked account to limit lockout risk.

.PARAMETER ComputerName
One or more computers to check. Defaults to localhost.

.PARAMETER Credential
The account to check. The script prompts for it when omitted.

.PARAMETER ConnectCredential
Optional account with remoting rights, used to connect to remote computers.

.EXAMPLE
.\Test-RemoteAccess.ps1 -ComputerName localhost, SERVER01

.EXAMPLE
.\Test-RemoteAccess.ps1 -ComputerName (Get-Content -Path .\servers.txt)

.OUTPUTS
One success line or error for each computer checked. Exit code 0 when all succeed, otherwise 1.
#>
[CmdletBinding()]
param(
    [string[]]$ComputerName = 'localhost',
    [pscredential]$Credential = (Get-Credential -Message "Account to check"),
    [pscredential]$ConnectCredential
)

# Runs on the target computer, so it must not rely on anything defined outside this block.
$CheckLogon = {
    [CmdletBinding()]
    param([pscredential]$Credential)

    # Logon type 2 is interactive, the same right runas /user needs. PowerShell has no cmdlet for it.
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class LogonCheck {
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool LogonUser(string u, string d, string p, int type, int provider, out IntPtr token);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);
    public static int Test(string u, string d, string p) {
        IntPtr token;
        if (!LogonUser(u, d, p, 2, 0, out token)) { return Marshal.GetLastWin32Error(); }
        CloseHandle(token);
        return 0;
    }
}
'@
    # LogonUser needs the name, domain and password as separate plain strings.
    $Account = $Credential.GetNetworkCredential()
    $Domain = $Account.Domain
    if (-not $Domain) {
        # A null domain is only valid for user@domain names, "." means a local account.
        $Domain = if ($Account.UserName -like '*@*') {
            [NullString]::Value
        } else {
            '.'
        }
    }
    [LogonCheck]::Test($Account.UserName, $Domain, $Account.Password)
}

# Any failed computer makes the whole run exit 1.
$ExitCode = 0

foreach ($Computer in $ComputerName) {
    $Params = @{
        ScriptBlock  = $CheckLogon
        ArgumentList = $Credential
        ErrorAction  = 'Stop'
    }
    # Local checks skip remoting, so they work without WinRM.
    if ($Computer -notin $env:COMPUTERNAME, 'localhost', '.') {
        $Params.ComputerName = $Computer
        if ($ConnectCredential) {
            $Params.Credential = $ConnectCredential
        }
    }

    # A connection failure says nothing about the account, so report it separately.
    try {
        $Code = Invoke-Command @Params
    } catch {
        Write-Error -Message "Could not run check on ${Computer}: $($_.Exception.Message)"
        $ExitCode = 1
        continue
    }

    if ($Code -eq 0) {
        Write-Output "Logon OK: $($Credential.UserName) on $Computer"
        continue
    }

    # Translate the Win32 error number into readable text.
    $Reason = [System.ComponentModel.Win32Exception]::new([int]$Code).Message
    Write-Error -Message "Logon failed for $($Credential.UserName) on ${Computer}: $Code $Reason"
    $ExitCode = 1

    # Trying a bad password on more servers can lock the account.
    if ($Code -in 1326, 1909) {
        break
    }
}

exit $ExitCode
