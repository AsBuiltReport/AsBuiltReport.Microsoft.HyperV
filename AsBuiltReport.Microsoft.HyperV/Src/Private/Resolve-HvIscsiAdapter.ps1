function Resolve-HvIscsiAdapter {
    <#
    .SYNOPSIS
        Evaluates the network interfaces that carry iSCSI sessions on one host.
    .DESCRIPTION
        Pure function. Adapter holds the interfaces with the initiator addresses of the iSCSI sessions:
        Name, Mtu (IPv4 MTU of the interface), JumboPacket (*JumboPacket value of the adapter, '' if the
        adapter has no such setting) and RegisterInDns ('True' or 'False').

        Returns one object per finding with Check and Object (the interface):
        IscsiNoJumbo         the interface does not use jumbo frames (*JumboPacket 1514 or less, or an IPv4
                             MTU of 1500 or less)
        IscsiDnsRegistration the interface registers its address in DNS
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowEmptyCollection()]
        [Object[]] $Adapter = @()
    )

    foreach ($Item in @($Adapter | Where-Object { $_ })) {
        $Jumbo = 0
        $Mtu = 0
        $HasJumbo = [int]::TryParse([string]$Item.JumboPacket, [ref]$Jumbo)
        $HasMtu = [int]::TryParse([string]$Item.Mtu, [ref]$Mtu)
        if (($HasJumbo -and $Jumbo -le 1514) -or (-not $HasJumbo -and $HasMtu -and $Mtu -le 1500)) {
            [PSCustomObject]@{ Check = 'IscsiNoJumbo'; Object = [string]$Item.Name }
        }
        if ([string]$Item.RegisterInDns -eq 'True') {
            [PSCustomObject]@{ Check = 'IscsiDnsRegistration'; Object = [string]$Item.Name }
        }
    }
}
