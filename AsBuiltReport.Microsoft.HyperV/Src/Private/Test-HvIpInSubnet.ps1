function Test-HvIpInSubnet {
    <#
    .SYNOPSIS
        Tests whether an IPv4 address is part of a subnet in CIDR notation (for example 192.0.2.0/24).
    .DESCRIPTION
        Pure function. The address may carry a prefix length ('192.0.2.10/24'); it is ignored.
        Returns $false for IPv6 or invalid values.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([Bool])]
    param (
        [AllowNull()]
        [AllowEmptyString()]
        [String] $IPAddress,

        [AllowNull()]
        [AllowEmptyString()]
        [String] $Subnet
    )

    $Address = $null
    $Network = $null
    $Parts = ([string]$Subnet).Split('/')
    $Prefix = 0
    if ($Parts.Count -ne 2 -or -not [int]::TryParse($Parts[1], [ref]$Prefix) -or $Prefix -lt 0 -or $Prefix -gt 32) {
        return $false
    }
    if (-not [System.Net.IPAddress]::TryParse(([string]$IPAddress).Split('/')[0], [ref]$Address) -or
        -not [System.Net.IPAddress]::TryParse($Parts[0], [ref]$Network) -or
        $Address.AddressFamily -ne 'InterNetwork' -or $Network.AddressFamily -ne 'InterNetwork') {
        return $false
    }
    $AddressBytes = $Address.GetAddressBytes()
    $NetworkBytes = $Network.GetAddressBytes()
    for ($Index = 0; $Index -lt 4; $Index++) {
        $Bits = [math]::Min([math]::Max($Prefix - (8 * $Index), 0), 8)
        $Mask = [byte]((0xFF -shl (8 - $Bits)) -band 0xFF)
        if (($AddressBytes[$Index] -band $Mask) -ne ($NetworkBytes[$Index] -band $Mask)) {
            return $false
        }
    }
    $true
}
