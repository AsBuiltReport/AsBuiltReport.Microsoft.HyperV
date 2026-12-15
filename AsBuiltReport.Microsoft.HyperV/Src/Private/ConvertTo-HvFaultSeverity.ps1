function ConvertTo-HvFaultSeverity {
    <#
    .SYNOPSIS
        Maps the perceived severity of a health fault (Get-HealthFault) to a severity.
    .DESCRIPTION
        Pure function. Major, critical and fatal faults are Critical, minor faults and degraded or warning
        states are Warning, information is Ok. Accepts the text and the numeric CIM values.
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
        [Object] $PerceivedSeverity
    )

    $Value = [string]$PerceivedSeverity
    if ($Value -match '^(5|6|7)$' -or $Value -match 'Major|Critical|Fatal|Non-recoverable') {
        return 'Critical'
    }
    if ($Value -match '^2$' -or $Value -match '^Information') {
        return 'Ok'
    }
    'Warning'
}
