# The caller must define LogOutput, LogWarn and LogError before it calls this function.
function Write-BackupEvent {
    <#
    .SYNOPSIS
    Logs a message and writes it to a Windows event log.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [Parameter(Mandatory = $true)][System.Diagnostics.EventLogEntryType]$EntryType,
        [Parameter(Mandatory = $true)][int]$EventId,
        [Parameter(Mandatory = $true)][string]$LogName,
        [Parameter(Mandatory = $true)][string]$Source
    )

    LogOutput $Message

    try {
        $EventMessage = $Message.Substring(0, [Math]::Min($Message.Length, 31838))

        if (-not [System.Diagnostics.EventLog]::SourceExists($Source)) {
            LogWarn "Event source '$Source' does not exist"
            return
        }

        # Write-EventLog does not exist in PowerShell 7, the .NET class works in 5.1 and 7.
        $EventLog = [System.Diagnostics.EventLog]::new($LogName, '.', $Source)
        try {
            $EventLog.WriteEntry($EventMessage, $EntryType, $EventId)
        } finally {
            $EventLog.Dispose()
        }
    } catch {
        # Event log failures are reported and do not fail the backup.
        LogError "Failed to write to event log: $($_.Exception.Message)"
    }
}
