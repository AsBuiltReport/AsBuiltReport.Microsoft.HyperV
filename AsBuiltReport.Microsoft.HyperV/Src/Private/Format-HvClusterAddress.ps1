function Format-HvClusterAddress {
    <#
    .SYNOPSIS
        Formats the IP addresses of the cluster name (core cluster group) for the cluster configuration table.
    .DESCRIPTION
        Pure function. Each input object describes one 'IP Address' or 'IPv6 Address' resource of the core
        cluster group: Address, SubnetMask (IPv4), PrefixLength (IPv6), EnableDhcp, Online and StateLabel.
        Returns one string per address with prefix length, e.g. '192.0.2.10/24', '192.0.2.11/24 (DHCP)' or
        '2001:db8::10/64 (Offline)'. Resources without an address (DHCP without lease) are skipped.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String[]])]
    param (
        [AllowEmptyCollection()]
        [Object[]] $Address = @(),

        [String] $DhcpLabel = 'DHCP'
    )

    foreach ($Item in @($Address | Where-Object { $_ })) {
        $Ip = ([string]$Item.Address).Trim()
        $Parsed = $null
        if (-not $Ip -or -not [System.Net.IPAddress]::TryParse($Ip, [ref]$Parsed) -or $Ip -eq '0.0.0.0') {
            continue
        }
        $Prefix = $null
        $Length = 0
        if ([int]::TryParse([string]$Item.PrefixLength, [ref]$Length) -and $Length -gt 0) {
            $Prefix = $Length
        } else {
            $Mask = $null
            if ([System.Net.IPAddress]::TryParse([string]$Item.SubnetMask, [ref]$Mask) -and $Mask.AddressFamily -eq 'InterNetwork') {
                $Bits = 0
                foreach ($Byte in $Mask.GetAddressBytes()) {
                    for ($Bit = 7; $Bit -ge 0; $Bit--) {
                        if ($Byte -band (1 -shl $Bit)) { $Bits++ }
                    }
                }
                if ($Bits -gt 0) { $Prefix = $Bits }
            }
        }
        $Notes = @()
        if ($Item.EnableDhcp -eq $true) { $Notes += $DhcpLabel }
        if ($Item.Online -eq $false -and $Item.StateLabel) { $Notes += [string]$Item.StateLabel }
        $Text = if ($null -ne $Prefix) { '{0}/{1}' -f $Parsed.ToString(), $Prefix } else { $Parsed.ToString() }
        if ($Notes.Count) { $Text = '{0} ({1})' -f $Text, ($Notes -join ', ') }
        $Text
    }
}
