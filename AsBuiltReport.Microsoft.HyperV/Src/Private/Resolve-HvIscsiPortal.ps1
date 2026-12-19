function Resolve-HvIscsiPortal {
    <#
    .SYNOPSIS
        Finds initiator addresses whose iSCSI sessions share one target portal while another portal in the same
        network has no session.
    .DESCRIPTION
        Pure function without remote calls. Input: the shared storage data of all hosts with NodeName,
        IscsiSessions (TargetNodeAddress, InitiatorAddresses as 'address/prefix length', TargetAddresses as
        'address:port') and IscsiPortals (Address, Port).

        Several sessions from one initiator address to the same target portal use the same storage port. If a
        discovered target portal in the network of that initiator address has no session of the host, the
        sessions do not use all storage ports of the network. Discovery portals that never carry sessions
        (for example group addresses) are only reported together with such a repeated session, so they do not
        raise a finding on their own. Initiator addresses without a prefix length are not rated.

        Returns one object per host, target and initiator address with NodeName, Target, InitiatorAddress
        (without prefix length), TargetAddress (the shared portal), Sessions (number of sessions to it) and
        UnusedPortals ('address:port' of the portals without a session).
    .NOTES
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [Object[]] $StorageData
    )

    foreach ($HostItem in @($StorageData | Where-Object { $_ })) {
        $Sessions = @($HostItem.IscsiSessions | Where-Object { $_ })
        $Used = @($Sessions | ForEach-Object { @($_.TargetAddresses) } | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
        $Portals = @($HostItem.IscsiPortals | Where-Object { $_ -and $_.Address } | ForEach-Object {
                '{0}:{1}' -f $_.Address, $(if ([string]$_.Port) { $_.Port } else { '3260' })
            } | Sort-Object -Unique)
        $Groups = @($Sessions | Where-Object { @($_.InitiatorAddresses).Count -eq 1 -and @($_.TargetAddresses).Count -eq 1 } |
                Group-Object -Property { '{0}|{1}|{2}' -f $_.TargetNodeAddress, @($_.InitiatorAddresses)[0], @($_.TargetAddresses)[0] } |
                Where-Object { $_.Count -gt 1 })
        foreach ($Group in $Groups) {
            $First = $Group.Group[0]
            $Initiator = [string]@($First.InitiatorAddresses)[0]
            if ($Initiator -notmatch '/\d+$') {
                continue
            }
            $Unused = @($Portals | Where-Object {
                    $Used -notcontains $_.ToLowerInvariant() -and (Test-HvIpInSubnet -IPAddress ($_ -replace ':\d+$', '') -Subnet $Initiator)
                })
            if ($Unused.Count -gt 0) {
                [PSCustomObject]@{
                    NodeName = $HostItem.NodeName
                    Target = [string]$First.TargetNodeAddress
                    InitiatorAddress = $Initiator.Split('/')[0]
                    TargetAddress = [string]@($First.TargetAddresses)[0]
                    Sessions = $Group.Count
                    UnusedPortals = [string[]]$Unused
                }
            }
        }
    }
}
