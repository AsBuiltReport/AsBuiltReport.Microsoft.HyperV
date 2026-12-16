# Unit tests for the role and Cluster Shared Volume distribution check. All data is synthetic.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvOwnerDistribution.Tests.ps1

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The New-* test helpers only build in-memory test objects')]
param ()

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }

    function New-NodeState {
        param ([String] $Node01 = 'Up', [String] $Node02 = 'Up', [String] $Node03)
        @(
            [PSCustomObject]@{ Name = 'node01'; State = $Node01 }
            [PSCustomObject]@{ Name = 'node02'; State = $Node02 }
            if ($Node03) { [PSCustomObject]@{ Name = 'node03'; State = $Node03 } }
        )
    }
}

Describe 'Resolve-HvOwnerDistribution' {

    It 'reports the idle node when all roles run on one node' {
        Resolve-HvOwnerDistribution -OwnerNode @('node01', 'node01', 'node01') -NodeState (New-NodeState) | Should -Be 'node02'
    }

    It 'reports nothing when the roles are distributed' {
        Resolve-HvOwnerDistribution -OwnerNode @('node01', 'node02') -NodeState (New-NodeState) | Should -BeNullOrEmpty
    }

    It 'does not report a paused node' {
        Resolve-HvOwnerDistribution -OwnerNode @('node01', 'node01') -NodeState (New-NodeState -Node02 'Paused') | Should -BeNullOrEmpty
    }

    It 'does not report a node that is down' {
        Resolve-HvOwnerDistribution -OwnerNode @('node01') -NodeState (New-NodeState -Node02 'Down') | Should -BeNullOrEmpty
    }

    It 'reports only the idle node that is up in a three-node cluster with a paused node' {
        Resolve-HvOwnerDistribution -OwnerNode @('node01', 'node01') -NodeState (New-NodeState -Node03 'Paused') | Should -Be 'node02'
    }

    It 'reports nothing when no node owns roles' {
        Resolve-HvOwnerDistribution -OwnerNode @() -NodeState (New-NodeState) | Should -BeNullOrEmpty
    }

    It 'reports nothing when the roles run on a node that is not up' {
        Resolve-HvOwnerDistribution -OwnerNode @('node03') -NodeState (New-NodeState -Node03 'Paused') | Should -BeNullOrEmpty
    }

    It 'compares the node names case-insensitively' {
        Resolve-HvOwnerDistribution -OwnerNode @('NODE01', 'node01') -NodeState (New-NodeState) | Should -Be 'node02'
    }

    It 'reports nothing when there are fewer roles than nodes that are up' {
        # Two test VMs on a three-node cluster: one node cannot own a role.
        Resolve-HvOwnerDistribution -OwnerNode @('node01', 'node02') -NodeState (New-NodeState -Node03 'Up') | Should -BeNullOrEmpty
    }

    It 'reports the idle node when there are as many roles as nodes that are up' {
        Resolve-HvOwnerDistribution -OwnerNode @('node01', 'node01', 'node02') -NodeState (New-NodeState -Node03 'Up') | Should -Be 'node03'
    }
}
