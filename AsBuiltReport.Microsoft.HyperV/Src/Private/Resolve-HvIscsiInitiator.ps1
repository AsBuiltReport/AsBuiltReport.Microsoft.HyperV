function Resolve-HvIscsiInitiator {
    <#
    .SYNOPSIS
        Evaluates the iSCSI initiator of every host: the iSCSI Initiator service and the number of sessions per target.
    .DESCRIPTION
        Pure function without remote calls. Input: the shared storage data of all hosts with the properties
        NodeName, IscsiService (Status, StartType) and IscsiSessions (TargetNodeAddress).

        The operational status of the Microsoft software initiator port (Get-InitiatorPort) is not evaluated:
        the port has no link state of its own and often reports 'Port Error' while all sessions are connected.

        Returns one object per finding with Check, Object, NodeName and Severity:
        IscsiServiceState    a host with iSCSI sessions whose iSCSI Initiator service (MSiSCSI) is not running
                             or not set to start automatically (Warning)
        IscsiUnevenSessions  cluster only: the hosts have a different number of sessions to the same target,
                             including hosts without a session to a target the other hosts use (Warning);
                             NodeName lists the session count of every host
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

        [Switch] $IsCluster
    )

    $Hosts = @($StorageData | Where-Object { $_ })
    foreach ($HostItem in $Hosts) {
        $Sessions = @($HostItem.IscsiSessions | Where-Object { $_ })
        if ($Sessions.Count -eq 0 -or -not $HostItem.IscsiService) {
            continue
        }
        $Status = [string]$HostItem.IscsiService.Status
        $StartType = [string]$HostItem.IscsiService.StartType
        if ($Status -ne 'Running' -or $StartType -ne 'Automatic') {
            [PSCustomObject]@{ Check = 'IscsiServiceState'; Object = '{0}, {1}' -f $Status, $StartType; NodeName = [string]$HostItem.NodeName; Severity = 'Warning' }
        }
    }

    if (-not $IsCluster -or $Hosts.Count -lt 2) {
        return
    }
    $Targets = @($Hosts | ForEach-Object { @($_.IscsiSessions | Where-Object { $_ }) } |
            ForEach-Object { [string]$_.TargetNodeAddress } | Where-Object { $_ } | Sort-Object -Unique)
    foreach ($Target in $Targets) {
        $Counts = @(foreach ($HostItem in ($Hosts | Sort-Object -Property NodeName)) {
                [PSCustomObject]@{
                    NodeName = [string]$HostItem.NodeName
                    Count = @($HostItem.IscsiSessions | Where-Object { $_ -and [string]$_.TargetNodeAddress -eq $Target }).Count
                }
            })
        if (@($Counts | ForEach-Object { $_.Count } | Sort-Object -Unique).Count -gt 1) {
            [PSCustomObject]@{
                Check = 'IscsiUnevenSessions'
                Object = $Target
                NodeName = (@($Counts | ForEach-Object { '{0}: {1}' -f $_.NodeName, $_.Count }) -join ', ')
                Severity = 'Warning'
            }
        }
    }
}
