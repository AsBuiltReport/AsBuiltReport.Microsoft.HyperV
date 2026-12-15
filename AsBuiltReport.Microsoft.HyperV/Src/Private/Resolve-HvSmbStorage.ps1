function Resolve-HvSmbStorage {
    <#
    .SYNOPSIS
        Evaluates the SMB 3 storage connection of one host (Hyper-V over SMB).
    .DESCRIPTION
        Pure function without remote calls. Input properties of SmbData:
        Shares (Server, Share), Connections (ServerName, ShareName, Dialect, ContinuouslyAvailable),
        Channels (ServerName, ClientRdmaCapable, ServerRdmaCapable, Selected), MultichannelEnabled and
        RdmaEnabled (number of adapters of the host with RDMA enabled). Boolean values arrive as strings
        'True'/'False' (remoting).

        Server names are compared without the domain, because a share path and an SMB connection may use the
        short name or the FQDN. Connections and channels that are not visible to the reporting session are
        not rated.

        Returns one object per finding with Check, Object and Severity:
        MultichannelDisabled     SMB Multichannel is disabled in the SMB client configuration (Warning)
        SingleChannel            file server reached over fewer than two selected channels (Warning)
        NotContinuouslyAvailable share connection that is not continuously available (Warning)
        OldDialect               share connection with an SMB dialect below 3.0 (Critical)
        SmbDirectNotUsed         host with RDMA enabled, but no RDMA channel to the file server (Warning)
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [Object] $SmbData
    )

    $Short = { param ($Name) ([string]$Name).Split('.')[0].ToLowerInvariant() }
    $Shares = @($SmbData.Shares | Where-Object { $_ -and $_.Server })
    if ($Shares.Count -eq 0) {
        return
    }

    if ([string]$SmbData.MultichannelEnabled -eq 'False') {
        [PSCustomObject]@{ Check = 'MultichannelDisabled'; Object = ''; Severity = 'Warning' }
    }

    $Connections = @($SmbData.Connections | Where-Object { $_ })
    foreach ($Share in $Shares) {
        $Connection = $Connections | Where-Object {
            (& $Short $_.ServerName) -eq (& $Short $Share.Server) -and ([string]$_.ShareName) -eq ([string]$Share.Share)
        } | Select-Object -First 1
        if (-not $Connection) {
            continue
        }
        $Name = '\\{0}\{1}' -f $Share.Server, $Share.Share
        $Dialect = $null
        if ([string]$Connection.Dialect -match '^(\d+)\.(\d+)') {
            $Dialect = [version]('{0}.{1}' -f $Matches[1], $Matches[2])
        }
        if ($Dialect -and $Dialect -lt [version]'3.0') {
            [PSCustomObject]@{ Check = 'OldDialect'; Object = $Name; Severity = 'Critical' }
        } elseif ([string]$Connection.ContinuouslyAvailable -ne 'True') {
            [PSCustomObject]@{ Check = 'NotContinuouslyAvailable'; Object = $Name; Severity = 'Warning' }
        }
    }

    $Channels = @($SmbData.Channels | Where-Object { $_ })
    foreach ($Server in @($Shares | ForEach-Object { & $Short $_.Server } | Sort-Object -Unique)) {
        $ServerChannels = @($Channels | Where-Object { (& $Short $_.ServerName) -eq $Server })
        if ($ServerChannels.Count -eq 0) {
            continue
        }
        $Selected = @($ServerChannels | Where-Object { [string]$_.Selected -ne 'False' })
        if ([string]$SmbData.MultichannelEnabled -ne 'False' -and $Selected.Count -lt 2) {
            [PSCustomObject]@{ Check = 'SingleChannel'; Object = $Server; Severity = 'Warning' }
        }
        $RdmaChannels = @($Selected | Where-Object { [string]$_.ClientRdmaCapable -eq 'True' -and [string]$_.ServerRdmaCapable -eq 'True' })
        if ([int]$SmbData.RdmaEnabled -gt 0 -and $RdmaChannels.Count -eq 0) {
            [PSCustomObject]@{ Check = 'SmbDirectNotUsed'; Object = $Server; Severity = 'Warning' }
        }
    }
}
