function Resolve-HvResiliency {
    <#
    .SYNOPSIS
        Returns a key for the resiliency of a Storage Spaces virtual disk or storage tier.
    .DESCRIPTION
        Pure function. Keys: Simple, TwoWayMirror, ThreeWayMirror, NestedTwoWayMirror, SingleParity,
        DualParity, NestedParity, or the raw resiliency setting name.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [AllowNull()]
        [AllowEmptyString()]
        [String] $ResiliencySettingName,

        [AllowNull()]
        [Object] $NumberOfDataCopies,

        [AllowNull()]
        [Object] $PhysicalDiskRedundancy
    )

    $Copies = [string]$NumberOfDataCopies
    $Redundancy = [string]$PhysicalDiskRedundancy
    switch ($ResiliencySettingName) {
        'Simple' { return 'Simple' }
        'Mirror' {
            if ($Copies -eq '4') { return 'NestedTwoWayMirror' }
            if ($Copies -eq '3' -or $Redundancy -eq '2') { return 'ThreeWayMirror' }
            return 'TwoWayMirror'
        }
        'Parity' {
            if ($Copies -eq '2') { return 'NestedParity' }
            if ($Redundancy -eq '2') { return 'DualParity' }
            return 'SingleParity'
        }
        default { return [string]$ResiliencySettingName }
    }
}
