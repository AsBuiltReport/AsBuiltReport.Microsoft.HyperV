function Test-HvTargetName {
    <#
    .SYNOPSIS
        Tests whether a report target is a fully qualified domain name.
    .DESCRIPTION
        Pure function. The module connects with Kerberos, which needs a DNS name, and derives the node FQDNs
        from the DNS domain of the cluster. A target is accepted when it contains at least one dot and is not
        an IPv4 or IPv6 address. Returns $true or $false.
    .NOTES
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    param (
        [AllowNull()]
        [AllowEmptyString()]
        [String] $Name
    )

    $Value = ([string]$Name).Trim()
    $Address = $null
    if (-not $Value -or $Value -notmatch '\.' -or $Value -match '^\d{1,3}(\.\d{1,3}){3}$' -or [System.Net.IPAddress]::TryParse($Value, [ref]$Address)) {
        return $false
    }
    $true
}
