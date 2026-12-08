<#
.SYNOPSIS
Runs the event log tests in Windows PowerShell and PowerShell 7.
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param([switch]$CurrentEditionOnly)

if ($CurrentEditionOnly) {
    try {
        Import-Module -Name Pester -MinimumVersion 5.0 -ErrorAction Stop
        $Result = Invoke-Pester -Path $PSScriptRoot -Output Detailed -PassThru
    } catch {
        Write-Error -Message "Pester run failed: $($_.Exception.Message)"
        exit 1
    }

    if ($Result.Result -eq 'Passed' -and $Result.TotalCount -gt 0) {
        exit 0
    }
    exit 1
}

$ExitCode = 0
foreach ($Shell in @('powershell.exe', 'pwsh.exe')) {
    if (-not (Get-Command -Name $Shell -ErrorAction SilentlyContinue)) {
        Write-Error -Message "$Shell not found"
        $ExitCode = 1
        continue
    }

    Write-Output "`nINFO: Running tests in $Shell"
    & $Shell -NoProfile -NonInteractive -File $PSCommandPath -CurrentEditionOnly
    if ($LASTEXITCODE -ne 0) {
        Write-Error -Message "Tests failed in $Shell"
        $ExitCode = 1
    }
}

exit $ExitCode
