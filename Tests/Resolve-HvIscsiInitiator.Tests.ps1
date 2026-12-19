# Unit tests for the iSCSI initiator evaluation. All data is synthetic.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvIscsiInitiator.Tests.ps1

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The New-* test helpers only build in-memory test objects')]
param ()

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }

    # A host with the given number of sessions per target (hashtable target = count).
    function New-TestHost {
        param ([String] $Name, [Hashtable] $Sessions, [String] $Status = 'Running', [String] $StartType = 'Automatic')
        [PSCustomObject]@{
            NodeName = $Name
            IscsiService = [PSCustomObject]@{ Status = $Status; StartType = $StartType }
            IscsiSessions = @(foreach ($Target in $Sessions.Keys) {
                    for ($i = 0; $i -lt $Sessions[$Target]; $i++) {
                        [PSCustomObject]@{ TargetNodeAddress = $Target }
                    }
                })
        }
    }
    $script:T1 = 'iqn.2000-01.com.example:array01'
    $script:T2 = 'iqn.2000-01.com.example:array02'
}

Describe 'Resolve-HvIscsiInitiator' {

    It 'returns nothing for symmetric sessions and a running service' {
        $Data = @(
            New-TestHost -Name 'node1' -Sessions @{ $T1 = 4; $T2 = 4 }
            New-TestHost -Name 'node2' -Sessions @{ $T1 = 4; $T2 = 4 }
        )
        Resolve-HvIscsiInitiator -StorageData $Data -IsCluster | Should -BeNullOrEmpty
    }

    It 'allows a different number of sessions per target on the same host' {
        $Data = @(
            New-TestHost -Name 'node1' -Sessions @{ $T1 = 4; $T2 = 2 }
            New-TestHost -Name 'node2' -Sessions @{ $T1 = 4; $T2 = 2 }
        )
        Resolve-HvIscsiInitiator -StorageData $Data -IsCluster | Should -BeNullOrEmpty
    }

    It 'flags a target with a different number of sessions per host' {
        $Data = @(
            New-TestHost -Name 'node2' -Sessions @{ $T1 = 4; $T2 = 4 }
            New-TestHost -Name 'node1' -Sessions @{ $T1 = 5; $T2 = 4 }
        )
        $Result = @(Resolve-HvIscsiInitiator -StorageData $Data -IsCluster)
        $Result.Check | Should -Be @('IscsiUnevenSessions')
        $Result[0].Object | Should -Be $T1
        $Result[0].NodeName | Should -Be 'node1: 5, node2: 4'
    }

    It 'flags a host without a session to a target the other hosts use' {
        $Data = @(
            New-TestHost -Name 'node1' -Sessions @{ $T1 = 2; $T2 = 2 }
            New-TestHost -Name 'node2' -Sessions @{ $T1 = 2 }
        )
        $Result = @(Resolve-HvIscsiInitiator -StorageData $Data -IsCluster)
        $Result.Object | Should -Be @($T2)
        $Result[0].NodeName | Should -Be 'node1: 2, node2: 0'
    }

    It 'does not compare standalone hosts' {
        $Data = @(
            New-TestHost -Name 'host1' -Sessions @{ $T1 = 4 }
            New-TestHost -Name 'host2' -Sessions @{ $T1 = 2 }
        )
        Resolve-HvIscsiInitiator -StorageData $Data | Should -BeNullOrEmpty
    }

    It 'flags a stopped or manually started iSCSI Initiator service on a host with sessions' {
        $Data = @(
            New-TestHost -Name 'node1' -Sessions @{ $T1 = 2 } -StartType 'Manual'
            New-TestHost -Name 'node2' -Sessions @{ $T1 = 2 } -Status 'Stopped'
        )
        $Result = @(Resolve-HvIscsiInitiator -StorageData $Data -IsCluster)
        $Result.Check | Should -Be @('IscsiServiceState', 'IscsiServiceState')
        $Result.NodeName | Should -Be @('node1', 'node2')
        $Result[0].Object | Should -Be 'Running, Manual'
    }

    It 'ignores the service of a host without iSCSI sessions' {
        $Data = @(New-TestHost -Name 'node1' -Sessions @{} -Status 'Stopped' -StartType 'Manual')
        Resolve-HvIscsiInitiator -StorageData $Data | Should -BeNullOrEmpty
    }

    It 'accepts hosts without service information' {
        $HostItem = New-TestHost -Name 'node1' -Sessions @{ $T1 = 1 }
        $HostItem.IscsiService = $null
        Resolve-HvIscsiInitiator -StorageData @($HostItem) | Should -BeNullOrEmpty
    }

    It 'accepts an empty list' {
        Resolve-HvIscsiInitiator -StorageData @() -IsCluster | Should -BeNullOrEmpty
    }
}
