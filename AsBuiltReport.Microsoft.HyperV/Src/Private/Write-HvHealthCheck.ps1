function Write-HvHealthCheck {
    <#
    .SYNOPSIS
        Writes the text of a health check finding and records it for the Health Check Summary.
    .DESCRIPTION
        Outputs a paragraph with finding and recommendation (and a blank line) for the section, and adds the
        finding to $HvHealthFindings, which the Health Check Summary at the end of the report lists.
        Area is the heading of the section that reports the finding.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [String] $Area,

        [ValidateSet('Critical', 'Warning')]
        [String] $Severity = 'Warning',

        [Parameter(Mandatory)]
        [String] $Finding,

        [AllowEmptyString()]
        [String] $Recommendation = ''
    )

    $Findings = Get-Variable -Name 'HvHealthFindings' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -ne $Findings) {
        $Findings.Add([PSCustomObject]@{
                Area = $Area
                Severity = $Severity
                Finding = $Finding
                Recommendation = $Recommendation
            })
    }
    Paragraph ((@($Finding, $Recommendation) | Where-Object { $_ }) -join ' ')
    BlankLine
}
