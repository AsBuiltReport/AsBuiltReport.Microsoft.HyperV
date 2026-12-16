function Resolve-HvEnvironmentType {
    <#
    .SYNOPSIS
        Classifies a Hyper-V environment from the facts collected by Get-HvClusterFact and Get-HvNodeFact.
    .DESCRIPTION
        Pure function without remote calls, so the classification can be unit tested with synthetic facts.
        Returns language-independent keys; report sections translate them for display.

        EnvironmentType: Standalone, S2D, AzureLocal, ThreeTier, SMB, Mixed, NoSharedStorage
        StorageTopology: S2D, iSCSI, FibreChannel, SharedSAS, SMB, Local
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowNull()]
        [PSObject] $ClusterFact,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [Object[]] $NodeFact,

        [ValidateSet('Auto', 'S2D', 'iSCSI', 'FibreChannel', 'SharedSAS', 'SMB', 'Local')]
        [String[]] $StorageTopology = @('Auto')
    )

    $Evidence = New-Object -TypeName System.Collections.Generic.List[PSObject]
    $Detected = New-Object -TypeName System.Collections.Generic.List[String]

    $IsCluster = [bool]($ClusterFact -and $ClusterFact.IsCluster)
    $ClusterScope = if ($IsCluster) { [string]$ClusterFact.Name } else { $null }
    $NodeList = @($NodeFact | Where-Object { $_ })
    $ReachableNodes = @($NodeList | Where-Object { $_.Reachable })
    $TargetScope = if ($IsCluster) { $ClusterScope } else { [string]($NodeList | Select-Object -First 1).ComputerName }

    # Evidence values are language-independent. ValueKey/ValueArgs let the report section translate fixed wording.
    $Membership = if ($IsCluster) { 'Cluster' } else { 'None' }
    $Evidence.Add([PSCustomObject]@{ Check = 'ClusterMembership'; Scope = $TargetScope; Value = $Membership; ValueKey = $Membership; Indicates = $(if ($IsCluster) { 'Cluster' } else { 'Standalone' }) })
    $Evidence.Add([PSCustomObject]@{ Check = 'NodeReachability'; Scope = $TargetScope; Value = ('{0}/{1}' -f $ReachableNodes.Count, $NodeList.Count); Indicates = '' })

    # Every documented host is expected to run the Hyper-V role.
    $NodesWithoutHyperV = @($ReachableNodes | Where-Object { -not $_.HyperVInstalled } | ForEach-Object { [string]$_.ComputerName })
    foreach ($Node in $ReachableNodes) {
        $RoleState = if ($Node.HyperVInstalled) { 'Installed' } else { 'NotInstalled' }
        $Evidence.Add([PSCustomObject]@{ Check = 'HyperVRole'; Scope = [string]$Node.ComputerName; Value = $RoleState; ValueKey = $RoleState; Indicates = '' })
    }

    # Platform: Azure Local (formerly Azure Stack HCI) reports its own edition on every node.
    $AzureLocalNodes = @($ReachableNodes | Where-Object { $_.EditionId -match 'AzureStackHCI' -or $_.OSCaption -match 'Azure Stack HCI|Azure Local' })
    $IsAzureLocal = ($AzureLocalNodes.Count -gt 0)
    foreach ($Node in $ReachableNodes) {
        $Evidence.Add([PSCustomObject]@{ Check = 'OSEdition'; Scope = [string]$Node.ComputerName; Value = ('{0} ({1})' -f $Node.OSCaption, $Node.OSBuild); Indicates = $(if ($AzureLocalNodes -contains $Node) { 'AzureLocal' } else { '' }) })
    }
    if ($IsCluster -and $ClusterFact.AzureRegistrationStatus) {
        $Evidence.Add([PSCustomObject]@{ Check = 'AzureRegistration'; Scope = $ClusterScope; Value = ('{0} / {1}' -f $ClusterFact.AzureRegistrationStatus, $ClusterFact.AzureConnectionStatus); Indicates = 'AzureLocal' })
    }

    # Storage Spaces Direct, or clustered Storage Spaces on shared SAS enclosures (pool present, S2D disabled).
    $PoolNames = @($ClusterFact.StoragePools | Where-Object { $_ } | ForEach-Object { $_.FriendlyName })
    if ($IsCluster -and $ClusterFact.S2DEnabled) {
        $Detected.Add('S2D')
        $Evidence.Add([PSCustomObject]@{ Check = 'S2DEnabled'; Scope = $ClusterScope; Value = $(if ($PoolNames) { $PoolNames -join ', ' } else { '-' }); Indicates = 'S2D' })
    } elseif ($IsCluster -and $PoolNames.Count -gt 0) {
        $Detected.Add('SharedSAS')
        $Evidence.Add([PSCustomObject]@{ Check = 'StoragePool'; Scope = $ClusterScope; Value = ($PoolNames -join ', '); Indicates = 'SharedSAS' })
    }

    # Cluster storage objects, for context only: S2D volumes are 'Physical Disk' resources and CSVs as well.
    if ($IsCluster) {
        $Evidence.Add([PSCustomObject]@{ Check = 'ClusterDiskResource'; Scope = $ClusterScope; Value = [string][int]$ClusterFact.ClusterDiskCount; Indicates = '' })
        $Evidence.Add([PSCustomObject]@{ Check = 'ClusterSharedVolume'; Scope = $ClusterScope; Value = [string][int]$ClusterFact.CsvCount; Indicates = '' })
        if ($ClusterFact.ScaleOutFileServerCount -gt 0) {
            $Evidence.Add([PSCustomObject]@{ Check = 'ScaleOutFileServer'; Scope = $ClusterScope; Value = [string]$ClusterFact.ScaleOutFileServerCount; Indicates = '' })
        }
    }

    # Shared block storage. In a cluster only clustered disks count; local SAS on a standalone host is direct-attached, not shared.
    # Bus type names follow the Storage module enum (e.g. 'FibreChannel', 'Spaces').
    foreach ($Node in $ReachableNodes) {
        $RelevantDisks = @($Node.DataDisks | Where-Object { $_ -and ((-not $IsCluster) -or $_.IsClustered) })
        foreach ($Group in @($RelevantDisks | Group-Object -Property BusType | Sort-Object -Property Name)) {
            $Topology = switch ($Group.Name) {
                'iSCSI' { 'iSCSI' }
                'FibreChannel' { 'FibreChannel' }
                'SAS' { if ($IsCluster) { 'SharedSAS' } else { '' } }
                # Clustered Storage Spaces volumes: S2D when enabled, otherwise a pool on shared SAS enclosures.
                'Spaces' {
                    if (-not $IsCluster) { '' } elseif ($ClusterFact.S2DEnabled) { 'S2D' } else { 'SharedSAS' }
                }
                default { '' }
            }
            if ($Topology -and -not $Detected.Contains($Topology)) {
                $Detected.Add($Topology)
            }
            $Evidence.Add([PSCustomObject]@{ Check = $(if ($IsCluster) { 'ClusteredDisk' } else { 'DataDisk' }); Scope = [string]$Node.ComputerName; Value = ('{0} x{1}' -f $Group.Name, $Group.Count); Indicates = $Topology })
        }
        if ($Node.IscsiSessionCount -gt 0) {
            $Evidence.Add([PSCustomObject]@{ Check = 'IscsiSession'; Scope = [string]$Node.ComputerName; Value = [string]$Node.IscsiSessionCount; Indicates = '' })
        }
        if ($Node.FcInitiatorPortCount -gt 0) {
            $Evidence.Add([PSCustomObject]@{ Check = 'FcInitiatorPort'; Scope = [string]$Node.ComputerName; Value = [string]$Node.FcInitiatorPortCount; Indicates = '' })
        }
    }

    # SMB 3 storage: virtual disks or the default virtual disk path on a UNC share.
    foreach ($Node in $ReachableNodes) {
        $DefaultOnSmb = ([string]$Node.DefaultVhdPath).StartsWith('\\')
        if ($Node.VhdOnSmbCount -gt 0 -or $DefaultOnSmb) {
            if (-not $Detected.Contains('SMB')) {
                $Detected.Add('SMB')
            }
        }
        $VhdCounts = @([int]$Node.VhdOnSmbCount, [int]$Node.VhdOnCsvCount, [int]$Node.VhdLocalCount)
        $Evidence.Add([PSCustomObject]@{ Check = 'VhdLocation'; Scope = [string]$Node.ComputerName; Value = ('SMB {0}, CSV {1}, Local {2}' -f $VhdCounts); ValueKey = 'VhdLocation'; ValueArgs = $VhdCounts; Indicates = $(if ($Node.VhdOnSmbCount -gt 0) { 'SMB' } else { '' }) })
        if ($DefaultOnSmb) {
            $Evidence.Add([PSCustomObject]@{ Check = 'DefaultVhdPath'; Scope = [string]$Node.ComputerName; Value = [string]$Node.DefaultVhdPath; Indicates = 'SMB' })
        }
        if (@($Node.SmbShares | Where-Object { $_ }).Count -gt 0) {
            $Evidence.Add([PSCustomObject]@{ Check = 'SmbShare'; Scope = [string]$Node.ComputerName; Value = (@($Node.SmbShares | Where-Object { $_ }) -join ', '); Indicates = 'SMB' })
        }
    }

    if ($Detected.Count -eq 0) {
        $Detected.Add('Local')
    }

    # Manual override from the report configuration wins, but the automatic result stays visible in the evidence.
    $Requested = @($StorageTopology | Where-Object { $_ -and $_ -ne 'Auto' } | Select-Object -Unique)
    if ($Requested.Count -gt 0) {
        $Topologies = $Requested
        $DetectionMode = 'Override'
        $OverrideArgs = @(($Requested -join ', '), ($Detected -join ', '))
        $Evidence.Add([PSCustomObject]@{ Check = 'Override'; Scope = $TargetScope; Value = ('{0} (auto: {1})' -f $OverrideArgs); ValueKey = 'Override'; ValueArgs = $OverrideArgs; Indicates = '' })
    } else {
        $Topologies = @($Detected)
        $DetectionMode = 'Automatic'
    }

    $IsS2D = $Topologies -contains 'S2D'
    $HasSharedBlock = [bool]($Topologies | Where-Object { @('iSCSI', 'FibreChannel', 'SharedSAS') -contains $_ })
    $HasSmb = $Topologies -contains 'SMB'
    $StorageClassCount = @($IsS2D, $HasSharedBlock, $HasSmb | Where-Object { $_ }).Count

    $EnvironmentType = if (-not $IsCluster) {
        'Standalone'
    } elseif ($StorageClassCount -gt 1) {
        'Mixed'
    } elseif ($IsS2D -and $IsAzureLocal) {
        'AzureLocal'
    } elseif ($IsS2D) {
        'S2D'
    } elseif ($HasSharedBlock) {
        'ThreeTier'
    } elseif ($HasSmb) {
        'SMB'
    } else {
        'NoSharedStorage'
    }

    # Feature flags drive which host networking and storage sections are relevant.
    foreach ($Node in $ReachableNodes) {
        if ($Node.MpioInstalled) {
            $Evidence.Add([PSCustomObject]@{ Check = 'MpioFeature'; Scope = [string]$Node.ComputerName; Value = 'Installed'; ValueKey = 'Installed'; Indicates = '' })
        }
        if (@($Node.RdmaAdapters).Count -gt 0) {
            $Evidence.Add([PSCustomObject]@{ Check = 'RdmaAdapter'; Scope = [string]$Node.ComputerName; Value = (@($Node.RdmaAdapters) -join ', '); Indicates = '' })
        }
        if ($Node.DcbInstalled) {
            $Evidence.Add([PSCustomObject]@{ Check = 'DcbFeature'; Scope = [string]$Node.ComputerName; Value = 'Installed'; ValueKey = 'Installed'; Indicates = '' })
        }
        if (@($Node.SetSwitches).Count -gt 0) {
            $Evidence.Add([PSCustomObject]@{ Check = 'SetSwitch'; Scope = [string]$Node.ComputerName; Value = (@($Node.SetSwitches) -join ', '); Indicates = '' })
        }
    }

    [PSCustomObject]@{
        EnvironmentType = $EnvironmentType
        Platform = $(if ($IsAzureLocal) { 'AzureLocal' } else { 'WindowsServer' })
        IsCluster = $IsCluster
        IsAzureLocal = $IsAzureLocal
        StorageTopology = [String[]]$Topologies
        IsS2D = $IsS2D
        HasSharedBlock = $HasSharedBlock
        HasSmb = $HasSmb
        UsesMpio = [bool]($ReachableNodes | Where-Object { $_.MpioInstalled })
        UsesRdma = [bool]($ReachableNodes | Where-Object { @($_.RdmaAdapters).Count -gt 0 })
        UsesDcb = [bool]($ReachableNodes | Where-Object { $_.DcbInstalled })
        UsesSet = [bool]($ReachableNodes | Where-Object { @($_.SetSwitches).Count -gt 0 })
        DetectionMode = $DetectionMode
        NodeCount = $NodeList.Count
        ReachableNodeCount = $ReachableNodes.Count
        NodesWithoutHyperV = [String[]]$NodesWithoutHyperV
        Evidence = $Evidence.ToArray()
    }
}
