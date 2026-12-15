function Get-HvReportCulture {
    <#
    .SYNOPSIS
        Returns the culture of the report language.
    .DESCRIPTION
        Numbers and dates follow the report language (Report.Language), not the culture of the machine that
        generates the report. Falls back to the current culture.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([System.Globalization.CultureInfo])]
    param ()

    $ReportConfig = Get-Variable -Name 'Report' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($ReportConfig -and $ReportConfig.Language) {
        try {
            return [System.Globalization.CultureInfo]::GetCultureInfo([string]$ReportConfig.Language)
        } catch {
            Write-Verbose "Unknown report language '$($ReportConfig.Language)', using the current culture."
        }
    }
    Get-Culture
}
