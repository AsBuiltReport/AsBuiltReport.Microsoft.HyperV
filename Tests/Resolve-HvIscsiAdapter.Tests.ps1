# Unit tests for the evaluation of the iSCSI network interfaces. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvIscsiAdapter.Tests.ps1

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }
}

Describe 'Resolve-HvIscsiAdapter' {

    It 'returns nothing for jumbo frames without DNS registration' {
        $Adapter = [PSCustomObject]@{ Name = 'iSCSI-A'; Mtu = '9000'; JumboPacket = '9014'; RegisterInDns = 'False' }
        Resolve-HvIscsiAdapter -Adapter @($Adapter) | Should -BeNullOrEmpty
    }

    It 'flags a jumbo packet value of 1514' {
        $Adapter = [PSCustomObject]@{ Name = 'iSCSI-A'; Mtu = '1500'; JumboPacket = '1514'; RegisterInDns = 'False' }
        $Result = @(Resolve-HvIscsiAdapter -Adapter @($Adapter))
        $Result.Check | Should -Be @('IscsiNoJumbo')
        $Result[0].Object | Should -Be 'iSCSI-A'
    }

    It 'uses the IPv4 MTU when the adapter has no jumbo packet setting' {
        $Adapters = @(
            [PSCustomObject]@{ Name = 'vEthernet (iSCSI-A)'; Mtu = '1500'; JumboPacket = ''; RegisterInDns = 'False' }
            [PSCustomObject]@{ Name = 'vEthernet (iSCSI-B)'; Mtu = '9000'; JumboPacket = ''; RegisterInDns = 'False' }
        )
        @(Resolve-HvIscsiAdapter -Adapter $Adapters).Object | Should -Be @('vEthernet (iSCSI-A)')
    }

    It 'flags the DNS registration' {
        $Adapter = [PSCustomObject]@{ Name = 'iSCSI-B'; Mtu = '9000'; JumboPacket = '9014'; RegisterInDns = 'True' }
        @(Resolve-HvIscsiAdapter -Adapter @($Adapter)).Check | Should -Be @('IscsiDnsRegistration')
    }

    It 'rates nothing for unknown values' {
        $Adapter = [PSCustomObject]@{ Name = 'iSCSI-A'; Mtu = ''; JumboPacket = ''; RegisterInDns = '' }
        Resolve-HvIscsiAdapter -Adapter @($Adapter) | Should -BeNullOrEmpty
    }
}
