function Resolve-HvIscsiPath {
    <#
    .SYNOPSIS
        Summarises the iSCSI sessions of every host per target and initiator network.
    .DESCRIPTION
        Pure function without remote calls. Input: the shared storage data of all hosts with NodeName and
        IscsiSessions (TargetNodeAddress, IsConnected, InitiatorAddresses as 'address/prefix length'), and
        optionally the cluster networks (Name, Subnets in CIDR notation).

        The network of a session is the cluster network that contains its initiator address, shown as
        'Name (subnet)'; without a matching cluster network it is the subnet of the initiator address, or
        the address itself if its prefix length is unknown.

        Returns one object per host and target with NodeName, Target, Networks (one 'network: sessions'
        entry per network), NetworkCount, Sessions, Connected, SingleNetwork ($true if all connected
        sessions use the same network) and Disconnected ($true if a session is not connected).
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [Object[]] $StorageData,

        [AllowEmptyCollection()]
        [Object[]] $ClusterNetwork = @()
    )

    # Network address of 'address/prefix' in CIDR notation, or '' for IPv6 and invalid values.
    $SubnetOf = {
        param ([String] $Value)
        $Parts = ([string]$Value).Split('/')
        $Address = $null
        $Prefix = 0
        if ($Parts.Count -ne 2 -or -not [int]::TryParse($Parts[1], [ref]$Prefix) -or $Prefix -lt 0 -or $Prefix -gt 32 -or
            -not [System.Net.IPAddress]::TryParse($Parts[0], [ref]$Address) -or $Address.AddressFamily -ne 'InterNetwork') {
            return ''
        }
        $Bytes = $Address.GetAddressBytes()
        for ($Index = 0; $Index -lt 4; $Index++) {
            $Bits = [math]::Min([math]::Max($Prefix - (8 * $Index), 0), 8)
            $Bytes[$Index] = [byte]($Bytes[$Index] -band ((0xFF -shl (8 - $Bits)) -band 0xFF))
        }
        '{0}/{1}' -f ($Bytes -join '.'), $Prefix
    }
    $Networks = @($ClusterNetwork | Where-Object { $_ })
    $NetworkOf = {
        param ([String] $Value)
        foreach ($Network in $Networks) {
            foreach ($Subnet in @($Network.Subnets | Where-Object { $_ })) {
                if (Test-HvIpInSubnet -IPAddress $Value -Subnet $Subnet) {
                    return ('{0} ({1})' -f $Network.Name, $Subnet)
                }
            }
        }
        $Subnet = & $SubnetOf $Value
        if ($Subnet) { $Subnet } else { ([string]$Value).Split('/')[0] }
    }

    foreach ($HostItem in @($StorageData | Where-Object { $_ } | Sort-Object -Property NodeName)) {
        $Sessions = @($HostItem.IscsiSessions | Where-Object { $_ })
        foreach ($Group in @($Sessions | Group-Object -Property { [string]$_.TargetNodeAddress } | Sort-Object -Property Name)) {
            $Counts = [ordered]@{}
            $ConnectedNetworks = @()
            $Connected = 0
            foreach ($Session in $Group.Group) {
                $Addresses = @($Session.InitiatorAddresses | Where-Object { $_ })
                $Network = if ($Addresses.Count -gt 0) { & $NetworkOf ([string]$Addresses[0]) } else { '--' }
                $Counts[$Network] = 1 + $(if ($Counts.Contains($Network)) { $Counts[$Network] } else { 0 })
                if ([string]$Session.IsConnected -eq 'True') {
                    $Connected++
                    if ($Network -ne '--' -and $ConnectedNetworks -notcontains $Network) {
                        $ConnectedNetworks += $Network
                    }
                }
            }
            [PSCustomObject]@{
                NodeName = [string]$HostItem.NodeName
                Target = [string]$Group.Name
                Networks = [string[]]@($Counts.Keys | Sort-Object | ForEach-Object { '{0}: {1}' -f $_, $Counts[$_] })
                NetworkCount = @($Counts.Keys | Where-Object { $_ -ne '--' }).Count
                Sessions = $Group.Count
                Connected = $Connected
                SingleNetwork = ($Connected -gt 0 -and $ConnectedNetworks.Count -lt 2)
                Disconnected = ($Connected -lt $Group.Count)
            }
        }
    }
}
