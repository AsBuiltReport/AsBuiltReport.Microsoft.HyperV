# Unit tests for the iSCSI path overview per target and initiator network. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvIscsiPath.Tests.ps1

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The New-* test helpers only build in-memory test objects')]
param ()

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }

    # A host with two sessions per target, one in each of two iSCSI networks (TEST-NET addresses).
    function New-TestHost {
        param ([String] $Name = 'node01', [String] $Octet = '11')
        [PSCustomObject]@{
            NodeName = $Name
            IscsiSessions = @(
                foreach ($Target in 'iqn.2000-01.com.example:array01', 'iqn.2000-01.com.example:array02') {
                    [PSCustomObject]@{ TargetNodeAddress = $Target; IsConnected = 'True'; InitiatorAddresses = @("198.51.100.$Octet/24") }
                    [PSCustomObject]@{ TargetNodeAddress = $Target; IsConnected = 'True'; InitiatorAddresses = @("203.0.113.$Octet/24") }
                }
            )
        }
    }
    $script:ClusterNetworks = @(
        [PSCustomObject]@{ Name = 'iSCSI-A'; Subnets = @('198.51.100.0/24') }
        [PSCustomObject]@{ Name = 'iSCSI-B'; Subnets = @('203.0.113.0/24') }
    )
}

Describe 'Resolve-HvIscsiPath' {

    It 'counts the sessions per cluster network and flags nothing for two networks' {
        $Result = @(Resolve-HvIscsiPath -StorageData @(New-TestHost) -ClusterNetwork $script:ClusterNetworks)
        $Result.Count | Should -Be 2
        $Result[0].Target | Should -Be 'iqn.2000-01.com.example:array01'
        $Result[0].Networks | Should -Be @('iSCSI-A (198.51.100.0/24): 1', 'iSCSI-B (203.0.113.0/24): 1')
        $Result[0].NetworkCount | Should -Be 2
        $Result[0].Sessions | Should -Be 2
        $Result[0].Connected | Should -Be 2
        $Result.SingleNetwork | Should -Be @($false, $false)
        $Result.Disconnected | Should -Be @($false, $false)
    }

    It 'uses the subnet of the initiator address without cluster networks' {
        $Result = @(Resolve-HvIscsiPath -StorageData @(New-TestHost))
        $Result[0].Networks | Should -Be @('198.51.100.0/24: 1', '203.0.113.0/24: 1')
    }

    It 'flags a target that is reached over one network only' {
        $HostItem = New-TestHost
        foreach ($Session in $HostItem.IscsiSessions) {
            $Session.InitiatorAddresses = @('198.51.100.11/24')
        }
        $Result = @(Resolve-HvIscsiPath -StorageData @($HostItem) -ClusterNetwork $script:ClusterNetworks)
        $Result[0].Networks | Should -Be @('iSCSI-A (198.51.100.0/24): 2')
        $Result.SingleNetwork | Should -Be @($true, $true)
    }

    It 'flags a single network when the session in the second network is disconnected' {
        $HostItem = New-TestHost
        $HostItem.IscsiSessions[1].IsConnected = 'False'
        $Result = @(Resolve-HvIscsiPath -StorageData @($HostItem) -ClusterNetwork $script:ClusterNetworks)
        $Result[0].Connected | Should -Be 1
        $Result[0].Disconnected | Should -BeTrue
        $Result[0].SingleNetwork | Should -BeTrue
        $Result[1].Disconnected | Should -BeFalse
    }

    It 'sorts the hosts and keeps them apart' {
        $Result = @(Resolve-HvIscsiPath -StorageData @((New-TestHost -Name 'node02' -Octet '12'), (New-TestHost)) -ClusterNetwork $script:ClusterNetworks)
        $Result.NodeName | Should -Be @('node01', 'node01', 'node02', 'node02')
    }

    It 'shows the address when its prefix length is unknown' {
        $HostItem = [PSCustomObject]@{ NodeName = 'node01'; IscsiSessions = @(
                [PSCustomObject]@{ TargetNodeAddress = 'iqn.2000-01.com.example:array01'; IsConnected = 'True'; InitiatorAddresses = @('192.0.2.11') }) }
        (Resolve-HvIscsiPath -StorageData @($HostItem)).Networks | Should -Be @('192.0.2.11: 1')
    }

    It 'returns nothing for hosts without sessions' {
        Resolve-HvIscsiPath -StorageData @([PSCustomObject]@{ NodeName = 'node01'; IscsiSessions = @() }) | Should -BeNullOrEmpty
    }
}
