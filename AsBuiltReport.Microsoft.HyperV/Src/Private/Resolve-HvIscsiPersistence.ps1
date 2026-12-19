function Resolve-HvIscsiPersistence {
    <#
    .SYNOPSIS
        Marks the iSCSI sessions of a host as persistent when the host has persistent logins for their target.
    .DESCRIPTION
        Pure function without remote calls. Input: the iSCSI sessions of one host (TargetNodeAddress,
        IsPersistent as 'True' or 'False') and the target names of its persistent logins (favorite targets,
        one entry per login).

        A session restored from a persistent login after a restart reports IsPersistent False. When a host has
        at least as many persistent logins for a target as sessions to it, all sessions to that target are
        persistent. Otherwise the sessions keep their own IsPersistent value.

        Returns a copy of every session with the resulting IsPersistent value.
    .NOTES
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowEmptyCollection()]
        [Object[]] $Session = @(),

        [AllowEmptyCollection()]
        [String[]] $PersistentTarget = @()
    )

    $Sessions = @($Session | Where-Object { $_ })
    $Logins = @{}
    foreach ($Target in @($PersistentTarget | Where-Object { $_ })) {
        $Key = ([string]$Target).ToLowerInvariant()
        $Logins[$Key] = 1 + $(if ($Logins.ContainsKey($Key)) { $Logins[$Key] } else { 0 })
    }
    $Counts = @{}
    foreach ($Item in $Sessions) {
        $Key = ([string]$Item.TargetNodeAddress).ToLowerInvariant()
        $Counts[$Key] = 1 + $(if ($Counts.ContainsKey($Key)) { $Counts[$Key] } else { 0 })
    }
    foreach ($Item in $Sessions) {
        $Copy = $Item.PSObject.Copy()
        $Key = ([string]$Item.TargetNodeAddress).ToLowerInvariant()
        if ($Logins.ContainsKey($Key) -and $Logins[$Key] -ge $Counts[$Key]) {
            $Copy | Add-Member -MemberType NoteProperty -Name 'IsPersistent' -Value 'True' -Force
        }
        $Copy
    }
}
