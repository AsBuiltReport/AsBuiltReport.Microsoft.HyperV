function Resolve-HvMpioDisk {
    <#
    .SYNOPSIS
        Determines for every shared disk of one host whether MPIO claims it, its number of paths and its load balance policy.
    .DESCRIPTION
        Pure function without remote calls. Input:
        Disk           the disks of Get-Disk (Number, SerialNumber, Path)
        MpioDrive      the DriveInfo entries of the WMI class MPIO_DISK_INFO (Name, SerialNumber, NumberPaths)
        MpclaimOutput  the text lines of 'mpclaim -s -d'

        A disk is claimed by MPIO when its device path starts with \\?\mpio#, when 'mpclaim -s -d' lists it
        as a system disk of an MPIO disk, or when an MPIO_DISK_INFO entry belongs to it.
        The number of paths is taken from the MPIO_DISK_INFO entry of the MPIO disk that 'mpclaim -s -d'
        assigns to the disk (MPIO DiskN -> System Disk M). Without that assignment the serial numbers are
        compared after normalising them (no white space or punctuation, upper case, and the ASCII text of
        hex-encoded serial numbers); only a unique match counts.

        Returns one object per disk with Number, Claimed ('True' or 'False'), Paths (the number of paths
        or $null if unknown) and Policy (the mpclaim abbreviation FOO, RR, RRWS, LQD, WP or LB, or '').
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowEmptyCollection()]
        [Object[]] $Disk = @(),

        [AllowEmptyCollection()]
        [Object[]] $MpioDrive = @(),

        [AllowEmptyCollection()]
        [AllowNull()]
        [String[]] $MpclaimOutput = @()
    )

    # Comparable keys of a serial number: the plain text and, for hex-encoded values, the decoded ASCII text.
    $SerialKeys = {
        param ([String] $Serial)
        $Keys = @()
        $Plain = ([string]$Serial -replace '[^0-9A-Za-z]', '').ToUpperInvariant()
        if ($Plain) {
            $Keys += $Plain
        }
        $Hex = [string]$Serial -replace '\s', ''
        if ($Hex.Length -ge 8 -and $Hex.Length % 2 -eq 0 -and $Hex -match '^[0-9A-Fa-f]+$') {
            $Bytes = @(for ($Index = 0; $Index -lt $Hex.Length; $Index += 2) { [Convert]::ToByte($Hex.Substring($Index, 2), 16) })
            if (-not ($Bytes | Where-Object { $_ -lt 0x20 -or $_ -gt 0x7E })) {
                $Decoded = ((-join ($Bytes | ForEach-Object { [char]$_ })) -replace '[^0-9A-Za-z]', '').ToUpperInvariant()
                if ($Decoded -and $Keys -notcontains $Decoded) {
                    $Keys += $Decoded
                }
            }
        }
        $Keys
    }

    # MPIO_DISK_INFO entries by MPIO disk number (Name 'MPIO Disk0') and by serial key.
    $Drives = @($MpioDrive | Where-Object { $_ })
    $DriveByIndex = @{}
    $DriveBySerial = @{}
    # The serial key map holds positions in $Drives, so that a drive found under several keys counts once.
    for ($Position = 0; $Position -lt $Drives.Count; $Position++) {
        $Drive = $Drives[$Position]
        if ([string]$Drive.Name -match '(\d+)\s*$') {
            $DriveByIndex[$Matches[1]] = $Drive
        }
        foreach ($Key in @(& $SerialKeys ([string]$Drive.SerialNumber))) {
            if (-not $DriveBySerial.ContainsKey($Key)) {
                $DriveBySerial[$Key] = @()
            }
            if ($DriveBySerial[$Key] -notcontains $Position) {
                $DriveBySerial[$Key] += $Position
            }
        }
    }

    # 'mpclaim -s -d': MPIO disk, system disk, load balance policy and DSM per line. The words of the line
    # may be localised; the two numbers and the policy abbreviation are not.
    $ClaimByDisk = @{}
    foreach ($Line in @($MpclaimOutput | Where-Object { $_ })) {
        if ([string]$Line -match '^\s*\D*?(\d+)\s+\D*?(\d+)\s+(FOO|RRWS|RR|LQD|WP|LB)(\s|$)') {
            $ClaimByDisk[$Matches[2]] = [PSCustomObject]@{ MpioDisk = $Matches[1]; Policy = $Matches[3] }
        }
    }

    foreach ($Item in @($Disk | Where-Object { $_ })) {
        $Number = [string]$Item.Number
        $Claim = $ClaimByDisk[$Number]
        $Drive = $null
        if ($Claim -and $DriveByIndex.ContainsKey($Claim.MpioDisk)) {
            $Drive = $DriveByIndex[$Claim.MpioDisk]
        }
        if (-not $Drive) {
            $Positions = @()
            foreach ($Key in @(& $SerialKeys ([string]$Item.SerialNumber))) {
                if ($DriveBySerial.ContainsKey($Key)) {
                    foreach ($Position in $DriveBySerial[$Key]) {
                        if ($Positions -notcontains $Position) {
                            $Positions += $Position
                        }
                    }
                }
            }
            if ($Positions.Count -eq 1) {
                $Drive = $Drives[$Positions[0]]
            }
        }
        $Paths = $null
        if ($Drive -and $null -ne $Drive.NumberPaths -and [string]$Drive.NumberPaths -ne '') {
            $Paths = [int]$Drive.NumberPaths
        }
        $Claimed = ([string]$Item.Path -match '^\\\\\?\\mpio#') -or [bool]$Claim -or [bool]$Drive
        [PSCustomObject]@{
            Number = $Number
            Claimed = [string]$Claimed
            Paths = $Paths
            Policy = $(if ($Claim) { $Claim.Policy } else { '' })
        }
    }
}
