# Manage the Windows event log

Scripts that create a classic Windows event log and write backup events to it. They use the .NET class `System.Diagnostics.EventLog`, because `Write-EventLog` and `New-EventLog` do not exist in PowerShell 7. The scripts are written for Windows PowerShell 5.1 and PowerShell 7.6 on Windows.

## Files

| File | Purpose |
|---|---|
| `Register-BackupEventLog.ps1` | Creates the `BackupEventLogs` log, registers the `Weekly-Backup` and `Daily-Backup` sources and writes one test event for each |
| `Write-BackupEvent.ps1` | Defines the `Write-BackupEvent` function |
| `Register-BackupEventLog.Tests.ps1` | Pester tests for the registration script |
| `Write-BackupEvent.Tests.ps1` | Pester tests for the function |
| `Invoke-EventLogTests.ps1` | Runs all tests in Windows PowerShell and in PowerShell 7 |

## Register the log

Run from an elevated prompt:

```powershell
.\Register-BackupEventLog.ps1
```

The exit code is `0` for success and `1` for failure.

Register the sources from Windows PowerShell 5.1. A source registered from PowerShell 7 can depend on files in the PowerShell 7 install folder, which affects the event descriptions after an upgrade or removal.

If a source is already registered to another log, the script does not move it and exits with code `1`. Delete the old source and restart the computer before you register it again.

## Write an event

The caller must define `LogOutput`, `LogWarn` and `LogError`.

```powershell
. .\Write-BackupEvent.ps1

$Params = @{
    Message   = 'Backup finished'
    EntryType = 'Information'
    EventId   = 1001
    LogName   = 'BackupEventLogs'
    Source    = 'Daily-Backup'
}
Write-BackupEvent @Params
```

A failure to write the event is reported through `LogWarn` or `LogError` and does not stop the caller. Messages longer than 31838 characters are cut in the event log.

## Run the tests

Requirements:

- A disposable Windows computer. The tests create and delete event logs, which includes `BackupEventLogs`.
- An elevated prompt.
- Pester 5.0 or later, installed for both Windows PowerShell and PowerShell 7.

Run both editions:

```powershell
.\Invoke-EventLogTests.ps1
```

Run the current edition only:

```powershell
.\Invoke-EventLogTests.ps1 -CurrentEditionOnly
```

The tests do not run if their logs, sources or registry key already exist. They delete and register sources without a restart, so restart the computer if a source test fails without a clear cause.

The tests check that the registration script declares `#Requires -RunAsAdministrator`. They do not run it from a prompt that is not elevated.
