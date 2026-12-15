function Get-HvClusterFact {
    <#
    .SYNOPSIS
        Collects the cluster-level facts used to classify a Hyper-V environment.
    .DESCRIPTION
        Runs read-only queries in the given session. Returns IsCluster = $false when the
        FailoverClusters module is missing or the host is not a cluster member.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Management.Automation.Runspaces.PSSession] $Session
    )

    Invoke-Command -Session $Session -ErrorAction Stop -ScriptBlock {
        $Fact = [ordered]@{
            IsCluster = $false
            Name = $null
            Domain = $null
            S2DEnabled = $false
            StoragePools = @()
            CsvCount = 0
            ClusterDiskCount = 0
            ScaleOutFileServerCount = 0
            AzureRegistrationStatus = $null
            AzureConnectionStatus = $null
            Nodes = @()
            Errors = @()
        }

        if (-not (Get-Command -Name 'Get-Cluster' -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]$Fact
        }
        try {
            $Cluster = Get-Cluster -ErrorAction Stop
        } catch {
            # Get-Cluster throws on hosts that are not cluster members; that is the standalone case.
            return [PSCustomObject]$Fact
        }

        $Fact.IsCluster = $true
        $Fact.Name = [string]$Cluster.Name
        $Fact.Domain = [string]$Cluster.Domain
        $Fact.S2DEnabled = ($Cluster.S2DEnabled -eq 1)

        try {
            $Fact.Nodes = @(Get-ClusterNode -ErrorAction Stop | ForEach-Object {
                    [PSCustomObject]@{
                        Name = [string]$_.Name
                        State = [string]$_.State
                    }
                })
        } catch {
            $Fact.Errors += "ClusterNode: $($_.Exception.Message)"
        }

        try {
            $Fact.CsvCount = @(Get-ClusterSharedVolume -ErrorAction Stop).Count
        } catch {
            $Fact.Errors += "ClusterSharedVolume: $($_.Exception.Message)"
        }

        try {
            # S2D virtual disks are 'Physical Disk' resources as well, so this count is evidence only.
            $Fact.ClusterDiskCount = @(Get-ClusterResource -ErrorAction Stop | Where-Object { [string]$_.ResourceType.Name -eq 'Physical Disk' }).Count
        } catch {
            $Fact.Errors += "ClusterResource: $($_.Exception.Message)"
        }

        try {
            $Fact.ScaleOutFileServerCount = @(Get-ClusterGroup -ErrorAction Stop | Where-Object { [string]$_.GroupType -eq 'ScaleOutFileServer' }).Count
        } catch {
            $Fact.Errors += "ClusterGroup: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-StorageSubSystem' -ErrorAction SilentlyContinue) {
                # Non-primordial pools on the clustered subsystem exist for S2D and for clustered Storage Spaces on shared SAS JBODs.
                $Fact.StoragePools = @(Get-StorageSubSystem -FriendlyName 'Clustered*' -ErrorAction SilentlyContinue |
                        Get-StoragePool -IsPrimordial $false -ErrorAction SilentlyContinue |
                        ForEach-Object {
                            [PSCustomObject]@{
                                FriendlyName = [string]$_.FriendlyName
                                HealthStatus = [string]$_.HealthStatus
                            }
                        })
            }
        } catch {
            $Fact.Errors += "StoragePool: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-AzureStackHCI' -ErrorAction SilentlyContinue) {
                $Registration = Get-AzureStackHCI -ErrorAction Stop
                $Fact.AzureRegistrationStatus = [string]$Registration.RegistrationStatus
                $Fact.AzureConnectionStatus = [string]$Registration.ConnectionStatus
            }
        } catch {
            $Fact.Errors += "AzureStackHCI: $($_.Exception.Message)"
        }

        [PSCustomObject]$Fact
    }
}
