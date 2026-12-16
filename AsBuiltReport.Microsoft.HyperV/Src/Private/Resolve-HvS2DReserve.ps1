function Resolve-HvS2DReserve {
    <#
    .SYNOPSIS
        Calculates the recommended reserve capacity of a Storage Spaces Direct pool.
    .DESCRIPTION
        Pure function. Microsoft recommends keeping the capacity of one capacity drive per node unallocated,
        up to four drives, so that the pool can repair in place after a drive failure. Cache drives (usage
        Journal) do not add capacity and are ignored.

        Returns FreeBytes, ReserveBytes, ReserveMet and the allocated percentage.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [Double] $PoolSize,

        [Parameter(Mandatory)]
        [Double] $AllocatedSize,

        # Pool disks: Size, Usage
        [AllowEmptyCollection()]
        [Object[]] $PhysicalDisk = @(),

        [Int] $NodeCount = 1
    )

    $CapacityDisks = @($PhysicalDisk | Where-Object { $_ -and [string]$_.Usage -ne 'Journal' -and [string]$_.Usage -ne 'Retired' })
    $LargestDisk = 0
    if ($CapacityDisks.Count -gt 0) {
        $LargestDisk = [double](($CapacityDisks | Measure-Object -Property Size -Maximum).Maximum)
    }
    $ReserveBytes = [math]::Min([math]::Max($NodeCount, 1), 4) * $LargestDisk
    $FreeBytes = [math]::Max($PoolSize - $AllocatedSize, 0)

    [PSCustomObject]@{
        FreeBytes = $FreeBytes
        ReserveBytes = $ReserveBytes
        ReserveMet = ($FreeBytes -ge $ReserveBytes)
        AllocatedPercent = $(if ($PoolSize -gt 0) { $AllocatedSize / $PoolSize * 100 } else { $null })
    }
}
