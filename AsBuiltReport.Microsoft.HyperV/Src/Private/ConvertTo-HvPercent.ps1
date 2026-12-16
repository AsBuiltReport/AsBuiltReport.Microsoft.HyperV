function ConvertTo-HvPercent {
    <#
    .SYNOPSIS
        Formats a percentage for a report table cell, for example '97.4 %'. Empty values become '--'.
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
        [Object] $Value,

        [Int] $Decimals = 1,

        [System.Globalization.CultureInfo] $Culture = (Get-HvReportCulture)
    )

    if ($null -eq $Value -or [string]$Value -eq '') {
        return '--'
    }
    [string]::Format($Culture, '{0} %', [math]::Round([double]$Value, $Decimals))
}
