# Unit tests for iSCSI sessions that share one target portal while another portal has no session. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvIscsiPortal.Tests.ps1

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The New-* test helpers only build in-memory test objects')]
param ()

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }

    $script:Target = 'iqn.2000-01.com.example:array01'

    function New-TestSession {
        param ([String] $Initiator, [String] $Portal)
        [PSCustomObject]@{ TargetNodeAddress = $script:Target; InitiatorAddresses = @($Initiator); TargetAddresses = @($Portal) }
    }

    # Two iSCSI networks with two target portals each (one per storage controller); every initiator address has one session to each portal.
    function New-TestHost {
        param ([String] $Name = 'node01', [String] $Octet = '11')
        [PSCustomObject]@{
            NodeName = $Name
            IscsiSessions = @(
                New-TestSession "198.51.100.$Octet/24" '198.51.100.71:3260'
                New-TestSession "198.51.100.$Octet/24" '198.51.100.72:3260'
                New-TestSession "203.0.113.$Octet/24" '203.0.113.71:3260'
                New-TestSession "203.0.113.$Octet/24" '203.0.113.72:3260'
            )
            IscsiPortals = @(
                foreach ($Address in '198.51.100.71', '198.51.100.72', '203.0.113.71', '203.0.113.72') {
                    [PSCustomObject]@{ Address = $Address; Port = '3260'; InitiatorAddress = '' }
                }
            )
        }
    }
}

Describe 'Resolve-HvIscsiPortal' {

    It 'reports nothing when every portal has a session' {
        Resolve-HvIscsiPortal -StorageData @((New-TestHost), (New-TestHost 'node02' '12')) | Should -BeNullOrEmpty
    }

    It 'reports two sessions to one portal while the other portal of the network has none' {
        $HostItem = New-TestHost
        $HostItem.IscsiSessions[3].TargetAddresses = @('203.0.113.71:3260')
        $Result = @(Resolve-HvIscsiPortal -StorageData @($HostItem))
        $Result.Count | Should -Be 1
        $Result[0].NodeName | Should -Be 'node01'
        $Result[0].Target | Should -Be $script:Target
        $Result[0].InitiatorAddress | Should -Be '203.0.113.11'
        $Result[0].TargetAddress | Should -Be '203.0.113.71:3260'
        $Result[0].Sessions | Should -Be 2
        $Result[0].UnusedPortals | Should -Be @('203.0.113.72:3260')
    }

    It 'reports every host on its own' {
        $Hosts = @((New-TestHost), (New-TestHost 'node02' '12'))
        foreach ($HostItem in $Hosts) {
            $HostItem.IscsiSessions[3].TargetAddresses = @('203.0.113.71:3260')
        }
        @(Resolve-HvIscsiPortal -StorageData $Hosts).NodeName | Should -Be @('node01', 'node02')
    }

    It 'does not report a portal without session in another network' {
        $HostItem = New-TestHost
        $HostItem.IscsiSessions = @($HostItem.IscsiSessions[0], $HostItem.IscsiSessions[1], (New-TestSession '203.0.113.11/24' '203.0.113.71:3260'),
            (New-TestSession '203.0.113.11/24' '203.0.113.71:3260'))
        $HostItem.IscsiPortals = @($HostItem.IscsiPortals | Where-Object { $_.Address -ne '203.0.113.72' }) +
            [PSCustomObject]@{ Address = '192.0.2.72'; Port = '3260'; InitiatorAddress = '' }
        Resolve-HvIscsiPortal -StorageData @($HostItem) | Should -BeNullOrEmpty
    }

    It 'does not report a discovery portal without session when no portal carries repeated sessions' {
        $HostItem = New-TestHost
        $HostItem.IscsiPortals += [PSCustomObject]@{ Address = '198.51.100.70'; Port = '3260'; InitiatorAddress = '' }
        Resolve-HvIscsiPortal -StorageData @($HostItem) | Should -BeNullOrEmpty
    }

    It 'does not rate initiator addresses without prefix length' {
        $HostItem = New-TestHost
        $HostItem.IscsiSessions = @(
            New-TestSession '203.0.113.11' '203.0.113.71:3260'
            New-TestSession '203.0.113.11' '203.0.113.71:3260'
        )
        Resolve-HvIscsiPortal -StorageData @($HostItem) | Should -BeNullOrEmpty
    }

    It 'returns nothing for a host without sessions' {
        Resolve-HvIscsiPortal -StorageData @([PSCustomObject]@{ NodeName = 'node01'; IscsiSessions = @(); IscsiPortals = @() }) | Should -BeNullOrEmpty
    }
}
