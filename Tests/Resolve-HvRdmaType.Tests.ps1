# Unit tests for the RDMA technology of network adapters. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvRdmaType.Tests.ps1

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }
}

Describe 'Resolve-HvRdmaType' {

    It 'uses *NetworkDirectTechnology <Technology>' -TestCases @(
        @{ Technology = '1' }, @{ Technology = '2' }, @{ Technology = '3' }, @{ Technology = '4' }
    ) {
        $Result = Resolve-HvRdmaType -Technology $Technology -Description 'Mellanox ConnectX-6 Lx Ethernet Adapter'
        $Result.Type | Should -Be $Technology
        $Result.Derived | Should -BeFalse
    }

    It 'derives <Expected> from the mode setting <Mode>' -TestCases @(
        @{ Mode = 'RoCE Mode RoCE v2'; Expected = '4' }
        @{ Mode = 'RoCE Mode RoCEv2'; Expected = '4' }
        @{ Mode = 'RoCE Mode RoCE v1'; Expected = '3' }
        @{ Mode = 'NetworkDirect Technology iWARP'; Expected = '1' }
    ) {
        $Result = Resolve-HvRdmaType -ModeSetting $Mode
        $Result.Type | Should -Be $Expected
        $Result.Derived | Should -BeTrue
    }

    It 'derives <Expected> from the adapter model <Description>' -TestCases @(
        @{ Description = 'Mellanox ConnectX-6 Lx Ethernet Adapter'; Expected = '4' }
        @{ Description = 'NVIDIA ConnectX-7 Ethernet Adapter #2'; Expected = '4' }
        @{ Description = 'Mellanox ConnectX-3 Pro Ethernet Adapter'; Expected = '3' }
        @{ Description = 'Chelsio Network Adapter'; Expected = '1' }
    ) {
        $Result = Resolve-HvRdmaType -Description $Description
        $Result.Type | Should -Be $Expected
        $Result.Derived | Should -BeTrue
    }

    It 'falls back to the model when *NetworkDirectTechnology has no value' {
        $Result = Resolve-HvRdmaType -Technology '' -ModeSetting '' -Description 'Mellanox ConnectX-6 Lx Ethernet Adapter #3'
        $Result.Type | Should -Be '4'
        $Result.Derived | Should -BeTrue
    }

    It 'returns an empty type for an unknown adapter' {
        $Result = Resolve-HvRdmaType -Technology '' -ModeSetting '' -Description 'Example 25GbE Adapter'
        $Result.Type | Should -Be ''
        $Result.Derived | Should -BeFalse
    }
}
