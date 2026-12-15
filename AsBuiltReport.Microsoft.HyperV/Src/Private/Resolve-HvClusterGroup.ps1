function Resolve-HvClusterGroup {
    <#
    .SYNOPSIS
        Selects the cluster roles and rates their state.
    .DESCRIPTION
        Pure function without remote calls. Returns the roles as Failover Cluster Manager shows them: core
        groups (cluster core resources, available storage, storage pool, SDDC) are left out.

        PriorityKey: High (3000), Medium (2000), Low (1000), NoAutoStart (0), or the raw value
        StateSeverity: Ok (Online or Offline), Warning (partially online or pending), Critical (Failed)

        A role that is offline is not rated, because virtual machines are often shut down on purpose.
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
        [Object[]] $Group
    )

    $InfrastructureTypes = @('Cluster', 'AvailableStorage', 'ClusterStoragePool', 'CoreSddc', 'ClusterUpdate')
    foreach ($Item in @($Group | Where-Object { $_ })) {
        if ([string]$Item.IsCoreGroup -eq 'True' -or $InfrastructureTypes -contains [string]$Item.GroupType) {
            continue
        }
        $PriorityKey = switch ([string]$Item.Priority) {
            '3000' { 'High' }
            '2000' { 'Medium' }
            '1000' { 'Low' }
            '0' { 'NoAutoStart' }
            default { [string]$Item.Priority }
        }
        $State = [string]$Item.State
        $StateSeverity = switch ($State) {
            { $_ -in 'Online', 'Offline' } { 'Ok'; break }
            'Failed' { 'Critical'; break }
            default { 'Warning' }
        }
        [PSCustomObject]@{
            Name = [string]$Item.Name
            GroupType = [string]$Item.GroupType
            OwnerNode = [string]$Item.OwnerNode
            State = $State
            StateSeverity = $StateSeverity
            PriorityKey = $PriorityKey
        }
    }
}
