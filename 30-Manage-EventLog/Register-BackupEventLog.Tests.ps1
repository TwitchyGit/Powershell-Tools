<#
.SYNOPSIS
Tests the registration script against the real event log.
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param()

# These tests create and delete the real log of the script, so run them on a disposable machine only.
Describe 'Register-BackupEventLog' {
    BeforeAll {
        function Invoke-RegisterScript {
            [CmdletBinding()]
            param()

            $Shell  = (Get-Process -Id $PID).Path
            $Output = & $Shell -NoProfile -NonInteractive -File $ScriptPath 2>&1
            [pscustomobject]@{
                ExitCode = $LASTEXITCODE
                Output   = $Output | Out-String
            }
        }

        function Get-TestEntry {
            [CmdletBinding()]
            param([string]$Source)

            $EventLog = [System.Diagnostics.EventLog]::new($LogName)
            try {
                $EventLog.Entries | Where-Object -Property Source -EQ -Value $Source
            } finally {
                $EventLog.Dispose()
            }
        }

        $ScriptPath = Join-Path -Path $PSScriptRoot -ChildPath 'Register-BackupEventLog.ps1'
        $LogName    = 'BackupEventLogs'
        $OtherLog   = 'OtherEventTest'
        $Sources    = @('Weekly-Backup', 'Daily-Backup')
        $EventRoot  = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Channels\$LogName"
        $OwnsLog    = $false

        # Cleanup deletes these items, so stop if any of them existed before the test.
        $Existing = @(
            @($LogName, $OtherLog) | Where-Object { [System.Diagnostics.EventLog]::Exists($_) }
            $Sources | Where-Object { [System.Diagnostics.EventLog]::SourceExists($_) }
            $EventRoot | Where-Object { Test-Path -Path $_ }
        )
        if ($Existing.Count -gt 0) {
            Write-Error -Message "Already present, tests not run: $($Existing -join ', ')" -ErrorAction Stop
        }
        $OwnsLog = $true
    }

    AfterAll {
        if ($OwnsLog) {
            foreach ($Name in @($LogName, $OtherLog)) {
                if ([System.Diagnostics.EventLog]::Exists($Name)) {
                    [System.Diagnostics.EventLog]::Delete($Name)
                }
            }
            if (Test-Path -Path $EventRoot) {
                Remove-Item -Path $EventRoot -Recurse -Force
            }
        }
    }

    It 'requires an elevated session' {
        $Ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$null, [ref]$null)

        $Ast.ScriptRequirements.IsElevationRequired | Should -BeTrue
    }

    # The contexts depend on each other and must run in this order.
    Context 'on a clean machine' {
        BeforeAll {
            $Run = Invoke-RegisterScript
        }

        It 'exits with code 0' {
            $Run.ExitCode | Should -Be 0 -Because $Run.Output
        }

        It 'registers <_> in the log' -ForEach @('Weekly-Backup', 'Daily-Backup') {
            [System.Diagnostics.EventLog]::LogNameFromSourceName($_, '.') | Should -Be $LogName
        }

        It 'writes one information event 1001 for <_>' -ForEach @('Weekly-Backup', 'Daily-Backup') {
            $Entries = @(Get-TestEntry -Source $_)

            $Entries.Count | Should -Be 1
            $Entries[0].InstanceId | Should -Be 1001
            $Entries[0].EntryType | Should -Be 'Information'
            $Entries[0].ReplacementStrings[0] | Should -Be "Created $LogName Log for $_"
        }

        It 'creates the registry values' {
            $Values = Get-ItemProperty -Path $EventRoot

            $Values.Enabled | Should -Be 1
            $Values.Type | Should -Be 1
            $Values.Isolation | Should -Be 'Application'
        }
    }

    Context 'on a second run' {
        BeforeAll {
            $Run = Invoke-RegisterScript
        }

        It 'exits with code 0' {
            $Run.ExitCode | Should -Be 0 -Because $Run.Output
        }

        It 'adds one more event for <_>' -ForEach @('Weekly-Backup', 'Daily-Backup') {
            @(Get-TestEntry -Source $_).Count | Should -Be 2
        }
    }

    Context 'when Daily-Backup belongs to another log' {
        BeforeAll {
            [System.Diagnostics.EventLog]::DeleteEventSource('Daily-Backup')
            [System.Diagnostics.EventLog]::CreateEventSource('Daily-Backup', $OtherLog)
            $Run = Invoke-RegisterScript
        }

        It 'exits with code 1' {
            $Run.ExitCode | Should -Be 1 -Because $Run.Output
        }

        It 'still writes the Weekly-Backup event' {
            @(Get-TestEntry -Source 'Weekly-Backup').Count | Should -Be 3
        }

        It 'does not move the Daily-Backup source' {
            [System.Diagnostics.EventLog]::LogNameFromSourceName('Daily-Backup', '.') | Should -Be $OtherLog
        }
    }
}
