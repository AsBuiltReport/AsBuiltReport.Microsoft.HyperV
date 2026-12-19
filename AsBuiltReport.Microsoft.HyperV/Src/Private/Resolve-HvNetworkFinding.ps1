function Resolve-HvNetworkFinding {
    <#
    .SYNOPSIS
        Evaluates the virtual switch, RDMA and DCB configuration of one Hyper-V host.
    .DESCRIPTION
        Pure function without remote calls. Input properties of NetworkData:
        Switches (Name, EmbeddedTeaming, Members, LoadBalancingAlgorithm),
        HostVnics (Name, SwitchName, RdmaEnabled, MappedAdapter, IPAddresses),
        Adapters (Name, Status, LinkSpeed, Speed, SwitchName, RdmaCapable, RdmaEnabled, RdmaType, DcbEnabled,
        IPAddresses), Qos (Available, PfcPriorities, TrafficClasses (Name, Priority, Algorithm), Policies
        (Name, Priority, Template, NetDirectPort), DcbxWilling), and optionally SmbConstraintInterfaces
        (interface aliases of SMB multichannel constraints) and MigrationPerformance (live migration
        performance option of the host).

        RdmaEnabled is empty for adapters without RDMA support. RdmaType uses the values of
        *NetworkDirectTechnology: 1 iWARP, 2 InfiniBand, 3 RoCE, 4 RoCEv2.

        Storage paths of an S2D host are the adapters and host vNICs with an address in StorageSubnet, the
        interfaces of SMB multichannel constraints and every host vNIC with RDMA enabled. Without storage
        subnets, every adapter with an address outside ExcludeSubnet counts. Networks with the role Cluster
        and client (management) belong to ExcludeSubnet and are never rated. As soon as one storage path of
        the host uses RDMA, no adapter of the host is reported.

        Returns one object per finding with Check and Object:
        SetLoadBalancing     SET switch that does not use the Hyper-V port load balancing algorithm
        SetMemberState       member of a SET switch that is not up (Object: adapter)
        SetMemberLinkSpeed   SET switch whose members that are up have different link speeds (Object: switch;
                             Members: the adapters)
        RdmaDisabledAdapter  S2D host without RDMA on any storage path: RDMA capable adapter on a storage path
                             with RDMA disabled
        RdmaDisabledVnic     the same for a host vNIC
        NoStorageRdma        S2D host without any storage path with RDMA enabled
        MigrationNoRdma      live migration uses SMB, but no adapter on a live migration network (MigrationSubnet)
                             has RDMA enabled; an information, not a warning
        RocePfc              RoCE adapter with RDMA enabled but without PFC or with DCB disabled on the adapter
        RocePfcMigration     the same on a host whose live migration uses SMB over RDMA, so the live migration
                             traffic runs over RDMA on a network that is not lossless; when a live migration
                             network is known but none of its paths has RDMA enabled, RocePfc is reported instead
        DcbxWilling          PFC configured and the host accepts DCBX settings from the switch
        DcbTrafficClass      PFC and a QoS policy for SMB or cluster traffic exist, but no ETS traffic class
                             covers its priority (Object: SMB or Cluster)
        VnicTeamMapping      RDMA host vNIC on a SET switch with two or more members without a team mapping
    .NOTES
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [Object] $NetworkData,

        # Storage Spaces Direct uses RDMA for the storage traffic between the nodes.
        [Switch] $IsS2D,

        [AllowEmptyCollection()]
        [String[]] $StorageSubnet = @(),

        [AllowEmptyCollection()]
        [String[]] $ExcludeSubnet = @(),

        [AllowEmptyCollection()]
        [String[]] $MigrationSubnet = @()
    )

    $InSubnet = {
        param ($Item, $Subnets)
        foreach ($Address in @($Item.IPAddresses | Where-Object { $_ })) {
            foreach ($Subnet in @($Subnets | Where-Object { $_ })) {
                if (Test-HvIpInSubnet -IPAddress $Address -Subnet $Subnet) {
                    return $true
                }
            }
        }
        $false
    }

    $Switches = @($NetworkData.Switches | Where-Object { $_ })
    $Adapters = @($NetworkData.Adapters | Where-Object { $_ })
    $Vnics = @($NetworkData.HostVnics | Where-Object { $_ })
    $Constraints = @($NetworkData.SmbConstraintInterfaces | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $HasStorageSubnet = (@($StorageSubnet | Where-Object { $_ }).Count -gt 0)

    foreach ($SwitchItem in $Switches) {
        if ([string]$SwitchItem.EmbeddedTeaming -ne 'True') {
            continue
        }
        if (-not [string]::IsNullOrEmpty([string]$SwitchItem.LoadBalancingAlgorithm) -and
            [string]$SwitchItem.LoadBalancingAlgorithm -ne 'HyperVPort') {
            [PSCustomObject]@{ Check = 'SetLoadBalancing'; Object = [string]$SwitchItem.Name }
        }
        $Members = @(foreach ($Member in @($SwitchItem.Members | Where-Object { $_ })) {
                $Adapters | Where-Object { [string]$_.Name -eq [string]$Member } | Select-Object -First 1
            })
        foreach ($Member in @($Members | Where-Object { [string]$_.Status -ne 'Up' })) {
            [PSCustomObject]@{ Check = 'SetMemberState'; Object = [string]$Member.Name }
        }
        # Speed is the link speed in bit/s; the text is the fallback for data without it.
        $UpMembers = @($Members | Where-Object { [string]$_.Status -eq 'Up' })
        $Speeds = @($UpMembers | ForEach-Object {
                if ([double]$_.Speed -gt 0) { [string][double]$_.Speed } else { [string]$_.LinkSpeed }
            } | Sort-Object -Unique)
        if ($UpMembers.Count -ge 2 -and $Speeds.Count -gt 1) {
            [PSCustomObject]@{
                Check = 'SetMemberLinkSpeed'
                Object = [string]$SwitchItem.Name
                Members = [String[]]@($UpMembers | ForEach-Object { [string]$_.Name })
            }
        }
    }

    if ($IsS2D) {
        $Candidates = @(@($Adapters | Where-Object { [string]$_.Status -eq 'Up' } | ForEach-Object {
                    [PSCustomObject]@{ Kind = 'Adapter'; Item = $_; Alias = [string]$_.Name }
                }) + @($Vnics | ForEach-Object {
                    [PSCustomObject]@{ Kind = 'Vnic'; Item = $_; Alias = ('vEthernet ({0})' -f $_.Name) }
                }))
        $StoragePaths = @(foreach ($Entry in $Candidates) {
                $IsStorage = if ($Constraints -contains $Entry.Alias -or $Constraints -contains [string]$Entry.Item.Name) {
                    $true
                } elseif ($Entry.Kind -eq 'Vnic' -and [string]$Entry.Item.RdmaEnabled -eq 'True') {
                    $true
                } elseif ($HasStorageSubnet) {
                    & $InSubnet $Entry.Item $StorageSubnet
                } else {
                    (@($Entry.Item.IPAddresses | Where-Object { $_ }).Count -gt 0 -and -not (& $InSubnet $Entry.Item $ExcludeSubnet))
                }
                if ($IsStorage) {
                    $Entry
                }
            })
        if (-not ($StoragePaths | Where-Object { [string]$_.Item.RdmaEnabled -eq 'True' })) {
            foreach ($Entry in @($StoragePaths | Where-Object { [string]$_.Item.RdmaEnabled -eq 'False' })) {
                [PSCustomObject]@{ Check = "RdmaDisabled$($Entry.Kind)"; Object = [string]$Entry.Item.Name }
            }
            [PSCustomObject]@{ Check = 'NoStorageRdma'; Object = '' }
        }
    }

    # Live migration over SMB only runs over RDMA when a path on a live migration network has RDMA enabled.
    # Without known live migration networks, SMB live migration is assumed to use RDMA.
    $MigrationUsesRdma = $false
    if ([string]$NetworkData.MigrationPerformance -eq 'SMB') {
        $MigrationUsesRdma = $true
        if (@($MigrationSubnet | Where-Object { $_ }).Count -gt 0) {
            $MigrationPaths = @(@($Adapters | Where-Object { [string]$_.Status -eq 'Up' }) + $Vnics |
                    Where-Object { & $InSubnet $_ $MigrationSubnet })
            if ($MigrationPaths.Count -gt 0 -and -not ($MigrationPaths | Where-Object { [string]$_.RdmaEnabled -eq 'True' })) {
                $MigrationUsesRdma = $false
                [PSCustomObject]@{ Check = 'MigrationNoRdma'; Object = '' }
            }
        }
    }

    $PfcPriorities = @($NetworkData.Qos.PfcPriorities | Where-Object { $null -ne $_ -and [string]$_ -ne '' } | ForEach-Object { [string]$_ })
    foreach ($Adapter in $Adapters) {
        if ([string]$Adapter.RdmaEnabled -eq 'True' -and [string]$Adapter.RdmaType -in '3', '4' -and
            ($PfcPriorities.Count -eq 0 -or [string]$Adapter.DcbEnabled -ne 'True')) {
            $RoceCheck = if ($MigrationUsesRdma) { 'RocePfcMigration' } else { 'RocePfc' }
            [PSCustomObject]@{ Check = $RoceCheck; Object = [string]$Adapter.Name }
        }
    }

    if ($PfcPriorities.Count -gt 0 -and [string]$NetworkData.Qos.DcbxWilling -eq 'True') {
        [PSCustomObject]@{ Check = 'DcbxWilling'; Object = '' }
    }

    if ($PfcPriorities.Count -gt 0) {
        $EtsPriorities = @($NetworkData.Qos.TrafficClasses | Where-Object {
                $_ -and [string]$_.Algorithm -eq 'ETS' -and [string]$_.Name -ne '[Default]'
            } | ForEach-Object { @($_.Priority) } | ForEach-Object { [string]$_ })
        $Policies = @($NetworkData.Qos.Policies | Where-Object { $_ })
        $Traffic = [ordered]@{
            SMB = @($Policies | Where-Object { [string]$_.Template -in 'SMB', 'SMBDirect' -or [string]$_.NetDirectPort -eq '445' })
            Cluster = @($Policies | Where-Object { [string]$_.Template -eq 'Cluster' })
        }
        foreach ($Kind in @($Traffic.Keys)) {
            foreach ($Policy in $Traffic[$Kind]) {
                if ([string]$Policy.Priority -ne '' -and $EtsPriorities -notcontains [string]$Policy.Priority) {
                    [PSCustomObject]@{ Check = 'DcbTrafficClass'; Object = $Kind }
                    break
                }
            }
        }
    }

    foreach ($Vnic in $Vnics) {
        $SwitchItem = $Switches | Where-Object { [string]$_.Name -eq [string]$Vnic.SwitchName } | Select-Object -First 1
        if ([string]$Vnic.RdmaEnabled -eq 'True' -and $SwitchItem -and [string]$SwitchItem.EmbeddedTeaming -eq 'True' -and
            @($SwitchItem.Members | Where-Object { $_ }).Count -ge 2 -and [string]::IsNullOrEmpty([string]$Vnic.MappedAdapter)) {
            [PSCustomObject]@{ Check = 'VnicTeamMapping'; Object = [string]$Vnic.Name }
        }
    }
}
