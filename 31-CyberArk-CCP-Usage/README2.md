# Retrieve passwords in scripts with CCP

User guide for owners of scripts, scheduled jobs and applications that read passwords from CyberArk. Examples use PowerShell 7.

## 1. Who must read this

| You | What to do |
| --- | --- |
| Your script or application reads a password | Move to CCP, then remove your PVWA usage (section 7.3). |
| Your script changes accounts, safes or members | Stay on the PVWA REST API. |
| You view or manage passwords in your safe yourself | Stay on the PVWA. |

## 2. PVWA and CCP

The PVWA is the CyberArk web portal and its REST API. You log on, get a session and then work in that session.

The Central Credential Provider (CCP) is a web service that returns a password to a registered application. You send one request. There is no logon and no session token.

| Item | PVWA REST API | CCP |
| --- | --- | --- |
| Logon | Necessary | None |
| Session token | Yes, and it can expire | None |
| Password stored for the script to log on | Usually necessary | Not necessary with certificate authentication |
| Identity | A user or service account | An application ID (AppID) that the CyberArk team registers |
| Effect of a PVWA restart or recycle | The session ends | No effect |
| What you can do | Read and manage | Read only |

## 3. Why move from the PVWA REST API to CCP

PVWA traffic can go through F5 load balancers with sticky sessions enabled. Sticky sessions keep your requests on the PVWA server that holds your session. They do not copy the session to another server. If that server recycles or stops, or the F5 persistence time expires, your job can lose its session. CCP has no session, so its requests need no sticky sessions and any CCP server can answer them.

| Problem with the PVWA REST API | What you do with CCP |
| --- | --- |
| Your job depends on one PVWA server through F5 sticky sessions. | Send one request. You do not depend on a particular server. |
| A token expires, or the web server recycles (every 29 hours by default), and the job fails part way. | There is no token. Each request is complete on its own. |
| Jobs that share a service account can end each other's sessions or reach the session limit. | Your job does not log on, so it has no sessions to manage. |
| You store a logon password. When it changes or the account is suspended, your jobs fail. | Use a client certificate. Keep the certificate in date. |
| Your script must log on, search, retrieve, handle errors and log off. | Make one call. Handle errors from that call. |

CCP does not stop all failures. A network fault, a CCP outage, an expired certificate or a missing permission still stops your job.

## 4. Where CCP will not help

Use the PVWA or its REST API for all of these tasks.

| Task | CCP |
| --- | --- |
| Browse or search your safe | No. One request returns one account. |
| Add, edit or delete an account | No |
| Set or update a stored password | No |
| Start a password change, verify or reconcile | No |
| Check out and check in a password | No |
| Request or approve access (dual control) | No |
| View password history or account activity | No |
| Start a session through PSM | No |
| Manage safes, members, platforms or users | No |

CCP is not a method for a person to get a password without the PVWA. An AppID is for one application. Do not share it with people or with other applications.

## 5. Before you start

Ask the CyberArk team to set up CCP access. The team creates the account in CyberArk that CCP will use and registers your application. You do not create the account yourself. Give the team this information:

| Information | Example |
| --- | --- |
| Application name and owner | Nightly finance export, Finance Systems team |
| Servers that run it | Host names or IP addresses |
| Authentication method | Client certificate (preferred) or allowed servers |
| Certificate serial number | As applicable |
| Account that you need | The system it logs on to and the user name |

The team gives you these values:

| Value | Used in the examples |
| --- | --- |
| CCP address | `https://<ccp-address>/AIMWebService` |
| AppID | `<AppID>` |
| Safe name | `<Safe>` |
| Object name | `<ObjectName>` |

You need PowerShell 7.4 or later and network access from your server to the CCP address on TCP 443. Replace each value in angle brackets.

## 6. PowerShell 7 examples

Save all the scripts in the same folder. Scripts 6.2 to 6.6 load the function in 6.1.

| File | Purpose |
| --- | --- |
| `Get-CcpCredential.ps1` | The function that calls CCP |
| `Test-CcpAccess.ps1` | Check your registration before you change a job |
| `Get-RemoteServiceStatus.ps1` | Certificate authentication, then a remote command |
| `Get-ApiStatus.ps1` | Certificate authentication, then a REST API call |
| `Copy-ReportToShare.ps1` | Allowed servers, then a file share |
| `Invoke-ProductLogon.ps1` | A product that accepts only a plain text password |

The scripts run unattended and do not prompt. Each script returns exit code 0 for success and 1 for failure. Capture standard output and standard error in your job definition. Start a job with this command:

```text
pwsh.exe -NoProfile -NonInteractive -File <script path> <parameters>
```

To read the help for a script, run `Get-Help .\Test-CcpAccess.ps1 -Full`.

### 6.1 Get-CcpCredential.ps1

```powershell
<#
.SYNOPSIS
    Lets a job read a password without a PVWA logon or a stored logon password.
#>
#Requires -Version 7.4

<#
.SYNOPSIS
    Gives each script one tested way to get a credential, so that no script handles sessions.
.DESCRIPTION
    Sends one GET request to the CCP web service and returns a PSCredential.
.PARAMETER BaseUri
    The CCP address, which ends in /AIMWebService.
.PARAMETER AppId
    The application ID that the CyberArk team registered for you.
.PARAMETER Safe
    The safe that holds the account.
.PARAMETER ObjectName
    The object name of the account. This is not always the user name.
.PARAMETER Certificate
    The client certificate with its private key, for certificate authentication.
.OUTPUTS
    System.Management.Automation.PSCredential
.EXAMPLE
    $Credential = Get-CcpCredential -BaseUri 'https://ccp.example.com/AIMWebService' -AppId 'FinanceExport' `
        -Safe 'FIN-PROD' -ObjectName 'svc-export' `
        -Certificate (Get-Item -Path 'Cert:\LocalMachine\My\<Thumbprint>')
#>
function Get-CcpCredential {
    [CmdletBinding()]
    [OutputType([pscredential])]
    param(
        [Parameter(Mandatory)] [string] $BaseUri,
        [Parameter(Mandatory)] [string] $AppId,
        [Parameter(Mandatory)] [string] $Safe,
        [Parameter(Mandatory)] [string] $ObjectName,
        [System.Security.Cryptography.X509Certificates.X509Certificate2] $Certificate
    )

    $ProgressPreference = 'SilentlyContinue'
    # Encoding stops spaces and symbols in a name from breaking the query
    $Query = 'AppID={0}&Safe={1}&Object={2}' -f
        [uri]::EscapeDataString($AppId),
        [uri]::EscapeDataString($Safe),
        [uri]::EscapeDataString($ObjectName)

    $RequestParams = @{
        Uri                      = "$($BaseUri.TrimEnd('/'))/api/Accounts?$Query"
        Method                   = 'Get'
        Headers                  = @{ Accept = 'application/json' }
        ConnectionTimeoutSeconds = 15
        OperationTimeoutSeconds  = 30
        # A small limit prevents a request loop
        MaximumRetryCount        = 2
        RetryIntervalSec         = 5
        ErrorAction              = 'Stop'
    }
    if ($Certificate) {
        $RequestParams.Certificate = $Certificate
    }

    try {
        $Account = Invoke-RestMethod @RequestParams
    } catch {
        # CCP puts its error code and text in the response body
        $Detail = $_.ErrorDetails.Message
        if (-not $Detail) {
            $Detail = $_.Exception.Message
        }
        Write-Error -Message "CCP request for object '$ObjectName' failed: $Detail" -ErrorAction Stop
    }

    if ([string]::IsNullOrEmpty($Account.Content)) {
        Write-Error -Message "CCP returned no password for object '$ObjectName'." -ErrorAction Stop
    }
    if ([string]::IsNullOrEmpty($Account.UserName)) {
        Write-Error -Message "Object '$ObjectName' has no user name. Ask the CyberArk team." -ErrorAction Stop
    }

    $SecurePassword = ConvertTo-SecureString -String $Account.Content -AsPlainText -Force
    [pscredential]::new($Account.UserName, $SecurePassword)
}
```

#### JSON

Use this if you call CCP from another language or tool. CCP takes no JSON body. You send a GET request with your client certificate.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=<AppID>&Safe=<Safe>&Object=<ObjectName>
Accept: application/json
```

Success response (the fields depend on the account):

```json
{
  "Content": "<password>",
  "UserName": "<user name>",
  "Address": "<address>",
  "Safe": "<Safe>",
  "Folder": "Root",
  "Name": "<ObjectName>",
  "PasswordChangeInProcess": "False"
}
```

Error response:

```json
{
  "ErrorCode": "APPAP004E",
  "ErrorMsg": "Password object matching query [<query>] was not found"
}
```

### 6.2 Test-CcpAccess.ps1

Run this first, on the server and as the account that will run your job.

```powershell
<#
.SYNOPSIS
    Finds registration and network faults before they stop a real job.
.DESCRIPTION
    Tests the connection, then requests one credential and writes the user name only.
    Give a thumbprint for certificate authentication. Give none for allowed servers.
.EXAMPLE
    .\Test-CcpAccess.ps1 -BaseUri 'https://ccp.example.com/AIMWebService' -AppId 'FinanceExport' `
        -Safe 'FIN-PROD' -ObjectName 'svc-export' -Thumbprint '0123456789ABCDEF0123456789ABCDEF01234567'
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BaseUri,
    [Parameter(Mandatory)] [string] $AppId,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [string] $Thumbprint
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-CcpCredential.ps1')

    $Server = ([uri]$BaseUri).Host
    if (-not (Test-Connection -TargetName $Server -TcpPort 443 -Quiet)) {
        Write-Error -Message "Cannot connect to $Server on TCP 443."
    }

    $CredentialParams = @{
        BaseUri    = $BaseUri
        AppId      = $AppId
        Safe       = $Safe
        ObjectName = $ObjectName
    }
    if ($Thumbprint) {
        $Certificate = Get-Item -Path "Cert:\LocalMachine\My\$Thumbprint"
        if (-not $Certificate.HasPrivateKey) {
            Write-Error -Message 'The certificate has no private key.'
        }
        if ($Certificate.NotAfter -lt (Get-Date)) {
            Write-Error -Message "The certificate expired on $($Certificate.NotAfter)."
        }
        $CredentialParams.Certificate = $Certificate
    }

    $Credential = Get-CcpCredential @CredentialParams
    Write-Output "SUCCESS: received a credential for user '$($Credential.UserName)'."
    exit 0
} catch {
    Write-Error -Message "CCP access test failed: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}
```

#### JSON

CCP takes no JSON body. The request is the address, and the response is JSON.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=FinanceExport&Safe=FIN-PROD&Object=svc-export
Accept: application/json
```

Response:

```json
{
  "Content": "<password>",
  "UserName": "svc-export",
  "Address": "finance.example.com",
  "Safe": "FIN-PROD",
  "Folder": "Root",
  "Name": "svc-export",
  "PasswordChangeInProcess": "False"
}
```

### 6.3 Get-RemoteServiceStatus.ps1 (client certificate, preferred)

The certificate is in the computer store. The account that runs the job needs read access to the private key. The target server must permit PowerShell remoting.

```powershell
<#
.SYNOPSIS
    Lets a monitor check a remote service without a password on the job server.
.EXAMPLE
    .\Get-RemoteServiceStatus.ps1 -BaseUri 'https://ccp.example.com/AIMWebService' -AppId 'ServiceMonitor' `
        -Safe 'OPS-PROD' -ObjectName 'svc-monitor' -Thumbprint '0123456789ABCDEF0123456789ABCDEF01234567' `
        -ComputerName 'app01.example.com' -ServiceName 'Spooler'
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BaseUri,
    [Parameter(Mandatory)] [string] $AppId,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [Parameter(Mandatory)] [string] $Thumbprint,
    [Parameter(Mandatory)] [string] $ComputerName,
    [Parameter(Mandatory)] [string] $ServiceName
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-CcpCredential.ps1')

    $CredentialParams = @{
        BaseUri     = $BaseUri
        AppId       = $AppId
        Safe        = $Safe
        ObjectName  = $ObjectName
        Certificate = Get-Item -Path "Cert:\LocalMachine\My\$Thumbprint"
    }
    $Credential = Get-CcpCredential @CredentialParams

    $CommandParams = @{
        ComputerName = $ComputerName
        Credential   = $Credential
        ArgumentList = $ServiceName
        ScriptBlock  = {
            param($Name)
            Get-Service -Name $Name
        }
    }
    $Service = Invoke-Command @CommandParams

    Write-Output "$($Service.Name) on $ComputerName is $($Service.Status)."
    exit 0
} catch {
    Write-Error -Message "Service check on $ComputerName failed: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}
```

#### JSON

CCP takes no JSON body. The request is the address, and the response is JSON.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=ServiceMonitor&Safe=OPS-PROD&Object=svc-monitor
Accept: application/json
```

Response:

```json
{
  "Content": "<password>",
  "UserName": "svc-monitor",
  "Address": "app01.example.com",
  "Safe": "OPS-PROD",
  "Folder": "Root",
  "Name": "svc-monitor",
  "PasswordChangeInProcess": "False"
}
```

### 6.4 Get-ApiStatus.ps1 (client certificate)

The certificate requirements are the same as in section 6.3.

```powershell
<#
.SYNOPSIS
    Keeps an API password out of the job that checks the API.
.EXAMPLE
    .\Get-ApiStatus.ps1 -BaseUri 'https://ccp.example.com/AIMWebService' -AppId 'StatusCheck' `
        -Safe 'API-PROD' -ObjectName 'svc-api' -Thumbprint '<Thumbprint>' -ApiUri 'https://api.example.com/status'
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BaseUri,
    [Parameter(Mandatory)] [string] $AppId,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [Parameter(Mandatory)] [string] $Thumbprint,
    [Parameter(Mandatory)] [ValidatePattern('^https://')] [string] $ApiUri
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-CcpCredential.ps1')

    $CredentialParams = @{
        BaseUri     = $BaseUri
        AppId       = $AppId
        Safe        = $Safe
        ObjectName  = $ObjectName
        Certificate = Get-Item -Path "Cert:\LocalMachine\My\$Thumbprint"
    }
    $Credential = Get-CcpCredential @CredentialParams

    $ApiParams = @{
        Uri                      = $ApiUri
        Authentication           = 'Basic'
        Credential               = $Credential
        ConnectionTimeoutSeconds = 15
        OperationTimeoutSeconds  = 30
    }
    Invoke-RestMethod @ApiParams | ConvertTo-Json -Depth 5
    exit 0
} catch {
    Write-Error -Message "API check of $ApiUri failed: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}
```

#### JSON

CCP takes no JSON body. The request is the address, and the response is JSON.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=StatusCheck&Safe=API-PROD&Object=svc-api
Accept: application/json
```

Response:

```json
{
  "Content": "<password>",
  "UserName": "svc-api",
  "Address": "api.example.com",
  "Safe": "API-PROD",
  "Folder": "Root",
  "Name": "svc-api",
  "PasswordChangeInProcess": "False"
}
```

### 6.5 Copy-ReportToShare.ps1 (allowed servers)

Use this method only if the CyberArk team registered your AppID this way. Any process on an allowed server that knows the AppID can request the password.

```powershell
<#
.SYNOPSIS
    Delivers a report to a protected share without a stored share password.
.EXAMPLE
    .\Copy-ReportToShare.ps1 -BaseUri 'https://ccp.example.com/AIMWebService' -AppId 'ReportCopy' `
        -Safe 'RPT-PROD' -ObjectName 'svc-report' -Path 'D:\Reports\daily.csv' `
        -Share '\\files01.example.com\reports'
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BaseUri,
    [Parameter(Mandatory)] [string] $AppId,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [Parameter(Mandatory)] [string] $Path,
    [Parameter(Mandatory)] [string] $Share
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$ExitCode = 0
try {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-CcpCredential.ps1')

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Error -Message "File not found: $Path"
    }

    $CredentialParams = @{
        BaseUri    = $BaseUri
        AppId      = $AppId
        Safe       = $Safe
        ObjectName = $ObjectName
    }
    $Credential = Get-CcpCredential @CredentialParams

    New-PSDrive -Name 'Report' -PSProvider FileSystem -Root $Share -Credential $Credential | Out-Null
    Copy-Item -LiteralPath $Path -Destination 'Report:\'
    Write-Output "Copied $Path to $Share."
} catch {
    Write-Error -Message "Copy of $Path to $Share failed: $($_.Exception.Message)" -ErrorAction Continue
    $ExitCode = 1
} finally {
    # The mapped drive holds the credential, so remove it after an error too
    Remove-PSDrive -Name 'Report' -ErrorAction SilentlyContinue
}
exit $ExitCode
```

#### JSON

CCP takes no JSON body. The request is the address, and the response is JSON.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=ReportCopy&Safe=RPT-PROD&Object=svc-report
Accept: application/json
```

Response:

```json
{
  "Content": "<password>",
  "UserName": "svc-report",
  "Address": "files01.example.com",
  "Safe": "RPT-PROD",
  "Folder": "Root",
  "Name": "svc-report",
  "PasswordChangeInProcess": "False"
}
```

### 6.6 Invoke-ProductLogon.ps1 (plain text password)

Use this pattern only if a product does not accept a credential object. The product call in this example is an HTTPS logon with a JSON body. Replace it with the call that your product needs.

```powershell
<#
.SYNOPSIS
    Supports products that cannot take a credential object, with the shortest use of plain text.
.EXAMPLE
    .\Invoke-ProductLogon.ps1 -BaseUri 'https://ccp.example.com/AIMWebService' -AppId 'ProductJob' `
        -Safe 'APP-PROD' -ObjectName 'svc-product' -Thumbprint '<Thumbprint>' `
        -LogonUri 'https://product.example.com/api/logon'
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BaseUri,
    [Parameter(Mandatory)] [string] $AppId,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [Parameter(Mandatory)] [string] $Thumbprint,
    [Parameter(Mandatory)] [ValidatePattern('^https://')] [string] $LogonUri
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-CcpCredential.ps1')

    $CredentialParams = @{
        BaseUri     = $BaseUri
        AppId       = $AppId
        Safe        = $Safe
        ObjectName  = $ObjectName
        Certificate = Get-Item -Path "Cert:\LocalMachine\My\$Thumbprint"
    }
    $Credential = Get-CcpCredential @CredentialParams

    $LogonParams = @{
        Uri         = $LogonUri
        Method      = 'Post'
        ContentType = 'application/json'
        Body        = @{
            username = $Credential.UserName
            password = $Credential.GetNetworkCredential().Password
        } | ConvertTo-Json
    }
    Invoke-RestMethod @LogonParams | Out-Null
    Write-Output "Logon to $LogonUri succeeded."
    exit 0
} catch {
    # The error text of a product can repeat the request body, so it is not written
    Write-Error -Message "Logon to $LogonUri failed." -ErrorAction Continue
    exit 1
}
```

#### JSON

CCP takes no JSON body. The request is the address, and the response is JSON.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=ProductJob&Safe=APP-PROD&Object=svc-product
Accept: application/json
```

Response:

```json
{
  "Content": "<password>",
  "UserName": "svc-product",
  "Address": "product.example.com",
  "Safe": "APP-PROD",
  "Folder": "Root",
  "Name": "svc-product",
  "PasswordChangeInProcess": "False"
}
```

The logon body that the script sends to the product:

```json
{
  "username": "svc-product",
  "password": "<password>"
}
```

## 7. Change an existing script

### 7.1 Before: PVWA REST API

This script logs on, finds the account, retrieves the password and logs off. It also needs a stored password for the service account. `Export-Clixml` protects that file, so only the same Windows account on the same computer can read it.

```powershell
<#
.SYNOPSIS
    Shows the session handling that a job must carry when it reads a password through the PVWA.
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $PvwaUri,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [Parameter(Mandatory)] [string] $LogonFile
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Headers = $null
$ExitCode = 0
try {
    $Logon = Import-Clixml -LiteralPath $LogonFile

    $LogonParams = @{
        Method      = 'Post'
        Uri         = "$PvwaUri/API/Auth/CyberArk/Logon"
        ContentType = 'application/json'
        Body        = @{
            username          = $Logon.UserName
            password          = $Logon.GetNetworkCredential().Password
            concurrentSession = $true
        } | ConvertTo-Json
    }
    $Headers = @{ Authorization = Invoke-RestMethod @LogonParams }

    $Filter = [uri]::EscapeDataString("safeName eq $Safe")
    $Search = [uri]::EscapeDataString($ObjectName)
    $Found = Invoke-RestMethod -Headers $Headers -Uri "$PvwaUri/API/Accounts?search=$Search&filter=$Filter"
    $Accounts = @($Found.value | Where-Object -Property name -EQ -Value $ObjectName)
    if ($Accounts.Count -ne 1) {
        Write-Error -Message "Expected 1 account, found $($Accounts.Count)."
    }

    $RetrieveParams = @{
        Method      = 'Post'
        Uri         = "$PvwaUri/API/Accounts/$($Accounts[0].id)/Password/Retrieve"
        Headers     = $Headers
        ContentType = 'application/json'
        Body        = @{ reason = 'Scheduled job' } | ConvertTo-Json
    }
    $SecurePassword = ConvertTo-SecureString -String (Invoke-RestMethod @RetrieveParams) -AsPlainText -Force
    $Credential = [pscredential]::new($Accounts[0].userName, $SecurePassword)
    Write-Output "Received a credential for user '$($Credential.UserName)'."
} catch {
    Write-Error -Message "PVWA retrieval of $ObjectName failed: $($_.Exception.Message)" -ErrorAction Continue
    $ExitCode = 1
} finally {
    if ($Headers) {
        try {
            Invoke-RestMethod -Method Post -Uri "$PvwaUri/API/Auth/Logoff" -Headers $Headers | Out-Null
        } catch {
            # An expired session cannot log off, and that must not change the job result
            Write-Warning -Message 'PVWA logoff failed.'
        }
    }
}
exit $ExitCode
```

#### JSON

Log on. The response is the token as a JSON string.

```text
POST https://pvwa.example.com/PasswordVault/API/Auth/CyberArk/Logon
```

```json
{
  "username": "<service account>",
  "password": "<logon password>",
  "concurrentSession": true
}
```

```json
"<session token>"
```

Find the account. Send the token in the `Authorization` header.

```text
GET https://pvwa.example.com/PasswordVault/API/Accounts?search=svc-export&filter=safeName%20eq%20FIN-PROD
```

```json
{
  "value": [
    {
      "id": "<account id>",
      "name": "svc-export",
      "userName": "svc-export",
      "safeName": "FIN-PROD"
    }
  ],
  "count": 1
}
```

Retrieve the password. The response is the password as a JSON string.

```text
POST https://pvwa.example.com/PasswordVault/API/Accounts/<account id>/Password/Retrieve
```

```json
{
  "reason": "Scheduled job"
}
```

```json
"<password>"
```

Log off.

```text
POST https://pvwa.example.com/PasswordVault/API/Auth/Logoff
```

### 7.2 After: CCP

```powershell
<#
.SYNOPSIS
    Reads the same password with no logon, token or stored logon file.
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BaseUri,
    [Parameter(Mandatory)] [string] $AppId,
    [Parameter(Mandatory)] [string] $Safe,
    [Parameter(Mandatory)] [string] $ObjectName,
    [Parameter(Mandatory)] [string] $Thumbprint
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-CcpCredential.ps1')

    $CredentialParams = @{
        BaseUri     = $BaseUri
        AppId       = $AppId
        Safe        = $Safe
        ObjectName  = $ObjectName
        Certificate = Get-Item -Path "Cert:\LocalMachine\My\$Thumbprint"
    }
    $Credential = Get-CcpCredential @CredentialParams
    Write-Output "Received a credential for user '$($Credential.UserName)'."
    exit 0
} catch {
    Write-Error -Message "CCP retrieval of $ObjectName failed: $($_.Exception.Message)" -ErrorAction Continue
    exit 1
}
```

#### JSON

CCP takes no JSON body. The request is the address, and the response is JSON.

```text
GET https://ccp.example.com/AIMWebService/api/Accounts?AppID=FinanceExport&Safe=FIN-PROD&Object=svc-export
Accept: application/json
```

Response:

```json
{
  "Content": "<password>",
  "UserName": "svc-export",
  "Address": "finance.example.com",
  "Safe": "FIN-PROD",
  "Folder": "Root",
  "Name": "svc-export",
  "PasswordChangeInProcess": "False"
}
```

### 7.3 Steps to move

When you move to CCP, you must remove your PVWA usage. The licence that your PVWA service account holds can then be used again.

1. Test in non-production with your own AppID and `Test-CcpAccess.ps1`.
2. Replace the PVWA code with a call to `Get-CcpCredential`.
3. Run the job with CCP and confirm that it succeeds.
4. Remove all other PVWA logons that use the service account, in every script and scheduled job.
5. Delete the stored logon file and any stored copy of the password.
6. Ask the CyberArk team to remove the service account and release its licence. Your move is not complete until this is done.

If the same account also changes accounts, safes or members through the PVWA, tell the CyberArk team before step 6. That work cannot move to CCP.

## 8. Errors

| Message contains | Likely cause | What to do |
| --- | --- | --- |
| `APPAP004E` | No account matches the safe and object name | Check the two names for spelling. Ask the CyberArk team to check that your AppID has access to the safe. |
| `APPAP133E` | Server, certificate or other authentication data is not authorised | Check the server and certificate that the job uses. Compare this with your registration. |
| Certificate or TLS error | The certificate is expired or not trusted, or the job cannot read the private key | Check the expiry date and the key permission. |
| Time-out or connection error | Network or CCP service | Test port 443 with `Test-NetConnection <ccp-address> -Port 443`. |

When you ask for help, send the AppID, server name, time and full error message. Never send a password.

## 9. Questions

### Do I still need the PVWA?

Yes, if you manage passwords or safes. CCP replaces only the retrieval in your script or application.

### Can I use my own user name with CCP?

No. CCP identifies an application.

### Can one AppID read several accounts?

Yes, if the AppID has access to them. Send one request for each account.

### Can I save the password to use it later?

No. Request it again when the job runs. Do not keep a copy in a file. After a password change, CCP can return the old value for a short time until its cache refreshes.

### What if the password changes while my job runs?

A logon can fail. Request the password again and retry once. Do not retry in a loop, because this can lock the account.
