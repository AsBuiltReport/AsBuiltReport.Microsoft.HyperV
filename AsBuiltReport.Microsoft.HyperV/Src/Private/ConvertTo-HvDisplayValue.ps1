function ConvertTo-HvDisplayValue {
    <#
    .SYNOPSIS
        Formats a single value for a report table cell.
    .DESCRIPTION
        Booleans become the localized Yes/No, arrays are joined, empty values become '--'.
        Only formats values; the columns of every table stay visible in the section function.
        With -Label, status and enum values reported by Windows (for example Healthy, Up, NotInitiated,
        Minor failure) are translated with the HvCommon key 'State' + value without spaces and dashes
        (StateHealthy, StateMinorfailure). Values without a key are shown unchanged. Use -Label only for
        status and setting columns, never for names, so that an object named like a status stays unchanged.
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

        [Switch] $Label
    )

    $Common = $reportTranslate.HvCommon
    if ($null -eq $Value) {
        return '--'
    }
    if ($Value -is [bool]) {
        if ($Value) {
            return $(if ($Common.Yes) { $Common.Yes } else { 'Yes' })
        }
        return $(if ($Common.No) { $Common.No } else { 'No' })
    }
    if ($Label) {
        # Translate every item; multi-value status fields (e.g. 'OK, Degraded') are translated item by item.
        $Items = @(@($Value) | ForEach-Object { ([string]$_).Split(',') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($Items.Count -eq 0) {
            return '--'
        }
        return (@($Items | ForEach-Object {
                    $Key = 'State' + ($_ -replace '[^A-Za-z0-9]', '')
                    if ($Common -and $Common[$Key]) { [string]$Common[$Key] } else { $_ }
                }) -join ', ')
    }
    # Arrays arrive as ArrayList after remoting deserialization, so test for any non-string collection.
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $Items = @($Value | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        if ($Items.Count -eq 0) {
            return '--'
        }
        return ($Items -join ', ')
    }
    if ([string]::IsNullOrWhiteSpace([string]$Value)) {
        return '--'
    }
    [string]$Value
}
