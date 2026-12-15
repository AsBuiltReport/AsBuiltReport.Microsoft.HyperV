function ConvertTo-HvResourceSeverity {
    <#
    .SYNOPSIS
        Maps the state of a cluster resource to a severity: Online = Ok, Failed = Critical, other = Warning.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [Parameter(Position = 0)]
        [AllowNull()]
        [Object] $State
    )

    switch ([string]$State) {
        'Online' { return 'Ok' }
        'Failed' { return 'Critical' }
        default { return 'Warning' }
    }
}
