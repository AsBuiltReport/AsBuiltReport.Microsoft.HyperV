function Resolve-HvStorageNetwork {
    <#
    .SYNOPSIS
        Classifies the cluster networks into storage, excluded and live migration subnets.
    .DESCRIPTION
        Pure function without remote calls. Input:
        ClusterNetwork  Name, Role (0 None, 1 Cluster only, 2 Client only, 3 Cluster and client), Subnets
                        (CIDR) and optionally AllowedForMigration (default $true)
        NetworkData     the network data of every host (HostVnics and Adapters with IPAddresses and RdmaEnabled)

        Storage networks are the networks with the role Cluster only on which at least one adapter or host
        vNIC of any host has RDMA enabled. If no such network exists, every network with the role Cluster only
        counts, so hosts without any RDMA are still rated. Networks with the role Cluster and client carry
        the management traffic and are never storage networks; they are returned as excluded subnets
        together with the networks without cluster role.
        Live migration subnets are the subnets of networks with a cluster role that are not excluded from
        live migration.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowEmptyCollection()]
        [Object[]] $ClusterNetwork = @(),

        [AllowEmptyCollection()]
        [Object[]] $NetworkData = @()
    )

    $Networks = @($ClusterNetwork | Where-Object { $_ })
    $RdmaItems = @(foreach ($HostItem in @($NetworkData | Where-Object { $_ })) {
            @($HostItem.Adapters | Where-Object { $_ }) + @($HostItem.HostVnics | Where-Object { $_ }) |
                Where-Object { [string]$_.RdmaEnabled -eq 'True' }
        })
    $HasRdma = {
        param ($Subnets)
        foreach ($Item in $RdmaItems) {
            foreach ($Address in @($Item.IPAddresses | Where-Object { $_ })) {
                foreach ($Subnet in @($Subnets | Where-Object { $_ })) {
                    if (Test-HvIpInSubnet -IPAddress $Address -Subnet $Subnet) {
                        return $true
                    }
                }
            }
        }
        $false
    }
    $GetSubnets = {
        param ($Items)
        [String[]]@($Items | ForEach-Object { @($_.Subnets) } | Where-Object { $_ } | ForEach-Object { [string]$_ })
    }

    $ClusterOnly = @($Networks | Where-Object { [string]$_.Role -in '1', 'Cluster' })
    $Storage = @($ClusterOnly | Where-Object { & $HasRdma $_.Subnets })
    if ($Storage.Count -eq 0) {
        $Storage = $ClusterOnly
    }
    [PSCustomObject]@{
        StorageSubnets = & $GetSubnets $Storage
        ExcludedSubnets = & $GetSubnets @($Networks | Where-Object { [string]$_.Role -notin '1', 'Cluster' })
        MigrationSubnets = & $GetSubnets @($Networks | Where-Object {
                [string]$_.Role -notin '0', 'None' -and $_.AllowedForMigration -ne $false
            })
    }
}
