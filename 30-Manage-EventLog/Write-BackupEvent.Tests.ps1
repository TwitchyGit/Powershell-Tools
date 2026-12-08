#Requires -RunAsAdministrator

<#
.SYNOPSIS
Tests Write-BackupEvent against a temporary event log.
#>

[CmdletBinding()]
param()

Describe 'Write-BackupEvent' {
    BeforeAll {
        . (Join-Path -Path $PSScriptRoot -ChildPath 'Write-BackupEvent.ps1')

        function LogOutput {
            [CmdletBinding()]
            param([string]$Message)
        }
        function LogWarn {
            [CmdletBinding()]
            param([string]$Message)
        }
        function LogError {
            [CmdletBinding()]
            param([string]$Message)
        }

        function Get-TestEntry {
            [CmdletBinding()]
            param()

            $EventLog = [System.Diagnostics.EventLog]::new($TestLog)
            try {
                $EventLog.Entries
            } finally {
                $EventLog.Dispose()
            }
        }

        $TestLog    = 'PesterEventTest'
        $TestSource = 'PesterEventTestSource'
        $OwnsLog    = $false

        # Cleanup deletes the log, so never take over one that already exists.
        if ([System.Diagnostics.EventLog]::Exists($TestLog) -or
            [System.Diagnostics.EventLog]::SourceExists($TestSource)) {
            Write-Error -Message "'$TestLog' or '$TestSource' already exists" -ErrorAction Stop
        }
        [System.Diagnostics.EventLog]::CreateEventSource($TestSource, $TestLog)
        $OwnsLog = $true
    }

    BeforeEach {
        Mock LogOutput {}
        Mock LogWarn {}
        Mock LogError {}

        $EventLog = [System.Diagnostics.EventLog]::new($TestLog)
        $EventLog.Clear()
        $EventLog.Dispose()

        $BackupParams = @{
            Message   = 'Backup finished'
            EntryType = 'Information'
            EventId   = 1001
            LogName   = $TestLog
            Source    = $TestSource
        }
    }

    AfterAll {
        if ($OwnsLog) {
            [System.Diagnostics.EventLog]::Delete($TestLog)
        }
    }

    It 'writes one event with the given ID, type and message' {
        $BackupParams.EntryType = 'Warning'
        $BackupParams.EventId   = 2002

        Write-BackupEvent @BackupParams

        $Entries = @(Get-TestEntry)
        $Entries.Count | Should -Be 1
        $Entries[0].InstanceId | Should -Be 2002
        $Entries[0].EntryType | Should -Be 'Warning'
        $Entries[0].Source | Should -Be $TestSource
        $Entries[0].ReplacementStrings[0] | Should -Be 'Backup finished'
        Should -Invoke LogError -Times 0 -Exactly
    }

    It 'accepts an empty message' {
        $BackupParams.Message = ''

        Write-BackupEvent @BackupParams

        @(Get-TestEntry).Count | Should -Be 1
        Should -Invoke LogError -Times 0 -Exactly
    }

    It 'cuts the event text to 31838 characters and logs the full message' {
        $BackupParams.Message = 'x' * 40000

        Write-BackupEvent @BackupParams

        $Entries = @(Get-TestEntry)
        $Entries[0].ReplacementStrings[0].Length | Should -Be 31838
        Should -Invoke LogOutput -Times 1 -Exactly -ParameterFilter { $Message.Length -eq 40000 }
    }

    It 'warns and writes nothing when the source does not exist' {
        $BackupParams.Source = 'PesterMissingSource'

        Write-BackupEvent @BackupParams

        @(Get-TestEntry).Count | Should -Be 0
        Should -Invoke LogWarn -Times 1 -Exactly
        Should -Invoke LogError -Times 0 -Exactly
    }

    It 'logs an error when the source belongs to another log' {
        $BackupParams.LogName = 'OtherEventTest'

        { Write-BackupEvent @BackupParams } | Should -Not -Throw

        @(Get-TestEntry).Count | Should -Be 0
        Should -Invoke LogError -Times 1 -Exactly
    }

    It 'logs an error when the event ID is out of range' {
        $BackupParams.EventId = 70000

        { Write-BackupEvent @BackupParams } | Should -Not -Throw

        @(Get-TestEntry).Count | Should -Be 0
        Should -Invoke LogError -Times 1 -Exactly
    }
}
