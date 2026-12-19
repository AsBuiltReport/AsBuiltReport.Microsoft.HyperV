# Unit tests for the list of hardware supported by the Microsoft DSM. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Format-HvMpioHardware.Tests.ps1

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }
}

Describe 'Format-HvMpioHardware' {

    It 'leaves out the Windows placeholder and names the iSCSI automatic claim' {
        $Hardware = @('Vendor 8 Product 16', 'MSFT2005 iSCSIBusType_0x9', 'EXAMPLE  ARRAY01')
        Format-HvMpioHardware -Hardware $Hardware -IscsiLabel 'iSCSI (automatic claim)' |
            Should -Be @('iSCSI (automatic claim)', 'EXAMPLE ARRAY01')
    }

    It 'recognises the entries regardless of white space and case' {
        Format-HvMpioHardware -Hardware @('Vendor  8   Product 16', 'msft2005 iscsibustype_0x9') -IscsiLabel 'iSCSI' | Should -Be @('iSCSI')
    }

    It 'removes duplicates and keeps the order' {
        Format-HvMpioHardware -Hardware @('B VOL', 'A VOL', 'B VOL') | Should -Be @('B VOL', 'A VOL')
    }

    It 'returns nothing for an empty list or only the placeholder' {
        Format-HvMpioHardware -Hardware @() | Should -BeNullOrEmpty
        Format-HvMpioHardware -Hardware @('Vendor 8 Product 16') | Should -BeNullOrEmpty
    }
}
