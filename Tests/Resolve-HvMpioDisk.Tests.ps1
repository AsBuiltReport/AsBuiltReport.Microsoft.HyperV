# Unit tests for the MPIO claim, path count and load balance policy of shared disks. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvMpioDisk.Tests.ps1

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The New-* test helpers only build in-memory test objects')]
param ()

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }

    # Two iSCSI disks of an invented array: disk 2 and 3 are MPIO disk 0 and 1 with four paths each.
    function New-TestDisk {
        @(
            [PSCustomObject]@{ Number = '2'; SerialNumber = '  ab12 cd34 '; Path = '\\?\mpio#disk&ven_examplevendor&prod_lun&rev_0001#1&7f6ac24&0&3330#{53f56307-b6bf-11d0-94f2-00a0c91efb8b}' }
            [PSCustomObject]@{ Number = '3'; SerialNumber = 'AB12CD35'; Path = '\\?\mpio#disk&ven_examplevendor&prod_lun&rev_0001#1&7f6ac24&0&3331#{53f56307-b6bf-11d0-94f2-00a0c91efb8b}' }
        )
    }
    function New-TestMpioDrive {
        @(
            [PSCustomObject]@{ Name = 'MPIO Disk0'; SerialNumber = 'AB12CD34'; NumberPaths = '4' }
            [PSCustomObject]@{ Name = 'MPIO Disk1'; SerialNumber = 'AB12CD35'; NumberPaths = '4' }
        )
    }
    $script:Mpclaim = @(
        "For more information about a particular disk, use 'mpclaim -s -d #' where # is the MPIO disk number."
        ''
        'MPIO Disk    System Disk  LB Policy    DSM Name'
        '-------------------------------------------------------------------------------'
        'MPIO Disk1   Disk 3       RR           Microsoft DSM'
        'MPIO Disk0   Disk 2       LQD          Microsoft DSM'
    )
}

Describe 'Resolve-HvMpioDisk' {

    It 'takes the path count and policy from mpclaim and MPIO_DISK_INFO' {
        $Result = @(Resolve-HvMpioDisk -Disk (New-TestDisk) -MpioDrive (New-TestMpioDrive) -MpclaimOutput $script:Mpclaim)
        $Result.Number | Should -Be @('2', '3')
        $Result.Claimed | Should -Be @('True', 'True')
        $Result.Paths | Should -Be @(4, 4)
        $Result.Policy | Should -Be @('LQD', 'RR')
    }

    It 'matches the serial numbers without mpclaim, ignoring white space and case' {
        $Drives = New-TestMpioDrive
        $Drives[0].SerialNumber = 'ab12CD34'
        $Drives[1].NumberPaths = '2'
        $Result = @(Resolve-HvMpioDisk -Disk (New-TestDisk) -MpioDrive $Drives)
        $Result.Paths | Should -Be @(4, 2)
        $Result.Policy | Should -Be @('', '')
    }

    It 'matches a hex-encoded serial number with its ASCII text' {
        # 'AB12CD34' as hex-encoded ASCII.
        $Drives = @([PSCustomObject]@{ Name = 'MPIO Disk0'; SerialNumber = '4142313243443334'; NumberPaths = '8' })
        $Disk = @([PSCustomObject]@{ Number = '2'; SerialNumber = 'AB12CD34'; Path = '' })
        $Result = Resolve-HvMpioDisk -Disk $Disk -MpioDrive $Drives
        $Result.Paths | Should -Be 8
        $Result.Claimed | Should -Be 'True'
    }

    It 'reports a disk with an MPIO device path but different serial numbers as claimed with unknown paths' {
        # The array reports other serial numbers to Get-Disk than to the MPIO driver.
        $Drives = @([PSCustomObject]@{ Name = 'MPIO Disk0'; SerialNumber = '50002AC0001A2B3C'; NumberPaths = '8' }
            [PSCustomObject]@{ Name = 'MPIO Disk1'; SerialNumber = '50002AC0001A2B3D'; NumberPaths = '8' })
        $Result = @(Resolve-HvMpioDisk -Disk (New-TestDisk) -MpioDrive $Drives)
        $Result.Claimed | Should -Be @('True', 'True')
        $Result[0].Paths | Should -BeNullOrEmpty
        $Result[1].Paths | Should -BeNullOrEmpty
    }

    It 'does not guess when a serial number matches several MPIO disks' {
        $Drives = @([PSCustomObject]@{ Name = 'MPIO Disk0'; SerialNumber = 'AB12CD34'; NumberPaths = '2' }
            [PSCustomObject]@{ Name = 'MPIO Disk1'; SerialNumber = 'ab12 cd34'; NumberPaths = '4' })
        $Disk = @([PSCustomObject]@{ Number = '2'; SerialNumber = 'AB12CD34'; Path = '' })
        (Resolve-HvMpioDisk -Disk $Disk -MpioDrive $Drives).Paths | Should -BeNullOrEmpty
    }

    It 'reports a disk without MPIO device path, mpclaim entry or MPIO disk as not claimed' {
        $Disk = @([PSCustomObject]@{ Number = '5'; SerialNumber = 'ZZ99'; Path = '\\?\scsi#disk&ven_examplevendor&prod_lun#5&1a2b3c4d&0&000100#{53f56307-b6bf-11d0-94f2-00a0c91efb8b}' })
        $Result = Resolve-HvMpioDisk -Disk $Disk -MpioDrive (New-TestMpioDrive) -MpclaimOutput $script:Mpclaim
        $Result.Claimed | Should -Be 'False'
        $Result.Paths | Should -BeNullOrEmpty
    }

    It 'reads localised mpclaim lines by their numbers and the policy abbreviation' {
        $Lines = @('MPIO-Datentraeger0   Datentraeger 2   RRWS   Microsoft DSM')
        $Disk = @([PSCustomObject]@{ Number = '2'; SerialNumber = 'NOMATCH'; Path = '' })
        $Result = Resolve-HvMpioDisk -Disk $Disk -MpioDrive (New-TestMpioDrive) -MpclaimOutput $Lines
        $Result.Policy | Should -Be 'RRWS'
        $Result.Paths | Should -Be 4
    }

    It 'returns nothing without disks' {
        Resolve-HvMpioDisk -Disk @() -MpioDrive (New-TestMpioDrive) | Should -BeNullOrEmpty
    }
}
