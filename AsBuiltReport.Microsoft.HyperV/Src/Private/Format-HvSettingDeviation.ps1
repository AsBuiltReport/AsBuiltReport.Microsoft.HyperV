function Format-HvSettingDeviation {
    <#
    .SYNOPSIS
        Formats the values of one setting with the hosts that use them, e.g. 'CredSSP (node01), Kerberos (node02)'.
    .DESCRIPTION
        Pure function. Groups the hosts by the value of the property (collections are joined with ', ') in
        the order of the first appearance; the hosts of a value are sorted. Empty values are shown as '--'.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([String])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [Object[]] $InputObject,

        [Parameter(Mandatory)]
        [String] $Property,

        [String] $NameProperty = 'Name'
    )

    $Groups = [ordered]@{}
    foreach ($Item in @($InputObject | Where-Object { $_ })) {
        $Value = $Item.$Property
        $Text = if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
            (@($Value) | ForEach-Object { [string]$_ }) -join ', '
        } else {
            [string]$Value
        }
        if ($Text -eq '') {
            $Text = '--'
        }
        if (-not $Groups.Contains($Text)) {
            $Groups[$Text] = New-Object -TypeName System.Collections.Generic.List[String]
        }
        $Groups[$Text].Add([string]$Item.$NameProperty)
    }
    (@(foreach ($Key in @($Groups.Keys)) {
            '{0} ({1})' -f $Key, ((@($Groups[$Key]) | Sort-Object) -join ', ')
        })) -join ', '
}
