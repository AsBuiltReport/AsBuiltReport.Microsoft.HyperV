function Resolve-HvCsvState {
    <#
    .SYNOPSIS
        Rates the state, I/O mode and free space of Cluster Shared Volumes.
    .DESCRIPTION
        Pure function without remote calls.

        StateSeverity: Ok (Online), Warning (maintenance mode or another state), Critical (Failed, Offline)
        IoModeKey: Direct, ReFsRedirected, Redirected, Unknown
        IoSeverity: Ok, Warning (redirected for a reason other than ReFS)
        FreeSeverity: Ok, Warning (below WarningFreePercent), Critical (below CriticalFreePercent)

        ReFS volumes always use file system redirected I/O on every node. That is the expected mode and is
        not rated.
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
        [Object[]] $Volume,

        # One entry per volume and node: Name, Node, StateInfo, FileSystemRedirectedIOReason, BlockRedirectedIOReason
        [AllowEmptyCollection()]
        [Object[]] $NodeState = @(),

        [Double] $WarningFreePercent = 20,

        [Double] $CriticalFreePercent = 10
    )

    foreach ($Item in @($Volume | Where-Object { $_ })) {
        $State = [string]$Item.State
        $StateSeverity = if ($State -in 'Failed', 'Offline') {
            'Critical'
        } elseif ($State -ne 'Online' -or [string]$Item.MaintenanceMode -eq 'True') {
            'Warning'
        } else {
            'Ok'
        }

        $States = @($NodeState | Where-Object { $_ -and [string]$_.Name -eq [string]$Item.Name })
        $Redirected = @($States | Where-Object { [string]$_.StateInfo -ne 'Direct' })
        $Unexpected = @($Redirected | Where-Object {
                -not ([string]$_.StateInfo -eq 'FileSystemRedirected' -and [string]$_.FileSystemRedirectedIOReason -eq 'FileSystemReFs')
            })
        $IoModeKey = if ($States.Count -eq 0) {
            'Unknown'
        } elseif ($Redirected.Count -eq 0) {
            'Direct'
        } elseif ($Unexpected.Count -eq 0) {
            'ReFsRedirected'
        } else {
            'Redirected'
        }

        $FreePercent = $null
        if ($null -ne $Item.FreePercent -and [string]$Item.FreePercent -ne '') {
            $FreePercent = [double]$Item.FreePercent
        }
        $FreeSeverity = if ($null -eq $FreePercent) {
            'Ok'
        } elseif ($FreePercent -lt $CriticalFreePercent) {
            'Critical'
        } elseif ($FreePercent -lt $WarningFreePercent) {
            'Warning'
        } else {
            'Ok'
        }

        [PSCustomObject]@{
            Name = [string]$Item.Name
            State = $State
            StateSeverity = $StateSeverity
            IoModeKey = $IoModeKey
            IoSeverity = $(if ($IoModeKey -eq 'Redirected') { 'Warning' } else { 'Ok' })
            RedirectedNodes = [String[]]@($Unexpected | ForEach-Object { [string]$_.Node } | Sort-Object -Unique)
            FreePercent = $FreePercent
            FreeSeverity = $FreeSeverity
        }
    }
}
