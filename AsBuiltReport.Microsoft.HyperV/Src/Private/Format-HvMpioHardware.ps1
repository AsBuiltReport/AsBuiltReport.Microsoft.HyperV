function Format-HvMpioHardware {
    <#
    .SYNOPSIS
        Prepares the list of hardware supported by the Microsoft DSM for the report.
    .DESCRIPTION
        Pure function. Hardware holds the entries of Get-MSDSMSupportedHW as 'VendorId ProductId'.
        The placeholder entry 'Vendor 8 Product 16' that Windows lists without any claimed hardware is
        left out. The entry of the automatic claim of iSCSI disks ('MSFT2005 iSCSIBusType_0x9') is replaced
        by IscsiLabel. Duplicates are removed; the order is kept.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [AllowEmptyCollection()]
        [AllowNull()]
        [String[]] $Hardware = @(),

        [String] $IscsiLabel = 'iSCSI (automatic claim)'
    )

    $Seen = @()
    foreach ($Entry in @($Hardware | Where-Object { $_ })) {
        $Text = ([string]$Entry -replace '\s+', ' ').Trim()
        $Key = ($Text -replace '\s', '').ToUpperInvariant()
        if (-not $Text -or $Key -eq 'VENDOR8PRODUCT16') {
            continue
        }
        if ($Key -eq 'MSFT2005ISCSIBUSTYPE_0X9') {
            $Text = $IscsiLabel
        }
        if ($Seen -notcontains $Text) {
            $Seen += $Text
            $Text
        }
    }
}
