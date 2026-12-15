function Connect-HvNode {
    <#
    .SYNOPSIS
        Opens a read-only WinRM session to a Hyper-V host or failover cluster name.
    .DESCRIPTION
        Thin wrapper around New-PSSession so every connection in the report uses the same
        authentication, SSL and port settings from the report configuration.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.Runspaces.PSSession])]
    param (
        [Parameter(Mandatory)]
        [String] $ComputerName,

        [PSCredential] $Credential,

        [ValidateSet('Default', 'Kerberos', 'Negotiate')]
        [String] $Authentication = 'Negotiate',

        [Switch] $UseSSL,

        [Int] $Port = 0
    )

    $SessionParams = @{
        ComputerName = $ComputerName
        Authentication = $Authentication
        ErrorAction = 'Stop'
    }
    if ($Credential) {
        $SessionParams['Credential'] = $Credential
    }
    if ($UseSSL) {
        $SessionParams['UseSSL'] = $true
    }
    if ($Port -gt 0) {
        $SessionParams['Port'] = $Port
    }
    New-PSSession @SessionParams
}
