function Resolve-HvOwnerDistribution {
    <#
    .SYNOPSIS
        Finds cluster nodes that are up but own nothing while another node that is up owns roles or volumes.
    .DESCRIPTION
        Pure function. OwnerNode lists the owner node of every role (or Cluster Shared Volume), NodeState the
        nodes with Name and State. Only nodes in the state Up are rated, so paused or drained nodes are never
        reported. Returns the names of the nodes that are up and own nothing, if at least two nodes are up
        and another one owns something; otherwise nothing.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [AllowEmptyCollection()]
        [AllowNull()]
        [String[]] $OwnerNode = @(),

        [AllowEmptyCollection()]
        [Object[]] $NodeState = @()
    )

    $UpNodes = @($NodeState | Where-Object { $_ -and [string]$_.State -eq 'Up' } | ForEach-Object { [string]$_.Name } | Sort-Object -Unique)
    $Owners = @($OwnerNode | Where-Object { $_ })
    if ($UpNodes.Count -lt 2 -or -not ($UpNodes | Where-Object { $Owners -contains $_ })) {
        return
    }
    $UpNodes | Where-Object { $Owners -notcontains $_ }
}
