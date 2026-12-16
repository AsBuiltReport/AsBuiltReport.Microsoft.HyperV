function Get-HvNodeName {
    <#
    .SYNOPSIS
        Returns the node name for a node FQDN, spelled as in the discovery (cluster node name).
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [Parameter(Mandatory)]
        [String] $Fqdn
    )

    $ShortName = $Fqdn.Split('.')[0]
    $NodeFact = @($HvNodeFacts) | Where-Object { $_ -and $_.ComputerName -eq $ShortName } | Select-Object -First 1
    if ($NodeFact) {
        return [string]$NodeFact.ComputerName
    }
    $ShortName
}
