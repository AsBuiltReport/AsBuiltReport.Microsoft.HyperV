function Get-HvMaxSeverity {
    <#
    .SYNOPSIS
        Returns Critical if any of the given severities is Critical, otherwise Warning.
    .NOTES
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [Parameter(Position = 0)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [String[]] $Severity
    )

    if (@($Severity) -contains 'Critical') {
        return 'Critical'
    }
    'Warning'
}
