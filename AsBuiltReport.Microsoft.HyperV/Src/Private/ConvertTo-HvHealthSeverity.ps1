function ConvertTo-HvHealthSeverity {
    <#
    .SYNOPSIS
        Maps a storage health status to a severity.
    .DESCRIPTION
        Pure function. Healthy = Ok, Unhealthy = Critical, every other value (Warning, Unknown) = Warning.
        Integer values of the Storage module (0 Healthy, 1 Warning, 2 Unhealthy) are accepted as well.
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
        [Object] $HealthStatus
    )

    switch ([string]$HealthStatus) {
        { $_ -in 'Healthy', '0' } { return 'Ok' }
        { $_ -in 'Unhealthy', '2' } { return 'Critical' }
        default { return 'Warning' }
    }
}
