<#
.SYNOPSIS
Creates the backup event log, registers its sources and writes a test event for each.
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param()

function Write-ClassicEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LogName,
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][System.Diagnostics.EventLogEntryType]$EntryType,
        [Parameter(Mandatory = $true)][int]$EventId,
        [Parameter(Mandatory = $true)][string]$Message
    )

    # Write-EventLog does not exist in PowerShell 7, the .NET class works in 5.1 and 7.
    $EventLog = [System.Diagnostics.EventLog]::new($LogName, '.', $Source)
    try {
        $EventLog.WriteEntry($Message, $EntryType, $EventId)
    } finally {
        $EventLog.Dispose()
    }
}

$LogName   = 'BackupEventLogs'
$Sources   = @('Weekly-Backup', 'Daily-Backup')
$EventId   = 1001
$EntryType = [System.Diagnostics.EventLogEntryType]::Information
$EventRoot = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Channels\$LogName"

try {
    Write-Output "`nINFO: Creating registry path for $LogName"
    if (-not (Test-Path -Path $EventRoot)) {
        New-Item -Path $EventRoot -Force -ErrorAction Stop | Out-Null
        $Properties = @(
            @{ Name = 'Enabled';   PropertyType = 'DWord';  Value = 1 }
            @{ Name = 'Type';      PropertyType = 'DWord';  Value = 1 }
            @{ Name = 'Isolation'; PropertyType = 'String'; Value = 'Application' }
        )
        foreach ($Property in $Properties) {
            New-ItemProperty -Path $EventRoot @Property -ErrorAction Stop | Out-Null
        }
    }

    foreach ($Source in $Sources) {
        Write-Output "`nINFO: Registering $Source"
        # Register from 5.1: PowerShell 7 can tie event descriptions to its own install folder.
        if (-not [System.Diagnostics.EventLog]::SourceExists($Source)) {
            [System.Diagnostics.EventLog]::CreateEventSource($Source, $LogName)
        }

        $TestEvent = @{
            LogName   = $LogName
            Source    = $Source
            EntryType = $EntryType
            EventId   = $EventId
            Message   = "Created $LogName Log for $Source"
        }
        Write-Output "`nINFO: Writing test event to $LogName as $Source with event ID $EventId"
        Write-ClassicEvent @TestEvent
    }
} catch {
    Write-Error -Message "Failed to set up event log '$LogName': $($_.Exception.Message)"
    exit 1
}

exit 0
