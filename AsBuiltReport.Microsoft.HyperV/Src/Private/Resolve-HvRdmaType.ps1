function Resolve-HvRdmaType {
    <#
    .SYNOPSIS
        Determines the RDMA technology of a network adapter.
    .DESCRIPTION
        Pure function. Technology is the value of the advanced property *NetworkDirectTechnology
        (1 iWARP, 2 InfiniBand, 3 RoCE, 4 RoCEv2). Some drivers, for example those of NVIDIA (Mellanox)
        ConnectX adapters, do not offer this property. The technology is then derived from ModeSetting (the
        display name and value of an advanced property about the RoCE or RDMA mode, such as 'RoCE Mode
        RoCE v2') or from the adapter description: ConnectX-3 adapters use RoCE, newer NVIDIA (Mellanox)
        ConnectX adapters RoCEv2 and Chelsio adapters iWARP.

        Returns an object with Type (1 to 4, or '' if unknown) and Derived ($true if the type does not come
        from *NetworkDirectTechnology).
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowNull()]
        [AllowEmptyString()]
        [String] $Technology,

        [AllowNull()]
        [AllowEmptyString()]
        [String] $ModeSetting,

        [AllowNull()]
        [AllowEmptyString()]
        [String] $Description
    )

    if ([string]$Technology -in '1', '2', '3', '4') {
        return [PSCustomObject]@{ Type = [string]$Technology; Derived = $false }
    }
    $Type = ''
    $Mode = [string]$ModeSetting
    $Model = [string]$Description
    if ($Mode -match 'RoCE\s*v?\s*2') {
        $Type = '4'
    } elseif ($Mode -match 'RoCE') {
        $Type = '3'
    } elseif ($Mode -match 'iWARP') {
        $Type = '1'
    } elseif ($Mode -match 'InfiniBand') {
        $Type = '2'
    } elseif ($Model -match 'ConnectX-3') {
        $Type = '3'
    } elseif ($Model -match 'Mellanox|ConnectX') {
        $Type = '4'
    } elseif ($Model -match 'Chelsio') {
        $Type = '1'
    }
    [PSCustomObject]@{ Type = $Type; Derived = ($Type -ne '') }
}
