function ConvertTo-HvSize {
    <#
    .SYNOPSIS
        Formats a size in bytes as GB or TB for a report table cell.
    .DESCRIPTION
        Sizes from 1 TB are shown in TB with two decimals, smaller sizes in GB with up to one decimal.
        Uses binary units (1 GB = 1024^3 bytes), like the Windows storage tools. Empty values become '--'.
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
        [Object] $Bytes,

        [System.Globalization.CultureInfo] $Culture = (Get-HvReportCulture)
    )

    if ($null -eq $Bytes -or [string]$Bytes -eq '') {
        return '--'
    }
    $Value = [double]$Bytes
    if ($Value -ge 1TB) {
        return [string]::Format($Culture, '{0} TB', [math]::Round($Value / 1TB, 2))
    }
    [string]::Format($Culture, '{0} GB', [math]::Round($Value / 1GB, 1))
}
