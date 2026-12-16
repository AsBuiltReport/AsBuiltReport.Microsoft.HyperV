function Get-HvNodeFact {
    <#
    .SYNOPSIS
        Collects the host-level facts used to classify a Hyper-V environment.
    .DESCRIPTION
        Runs read-only queries in the given session. Each probe is isolated so that a missing
        role or module on one host does not hide the remaining facts.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Management.Automation.Runspaces.PSSession] $Session
    )

    Invoke-Command -Session $Session -ErrorAction Stop -ScriptBlock {
        # MSFT_Disk.BusType and MSFT_InitiatorPort.ConnectionType can arrive as numbers depending on the type data loaded remotely.
        # The names match the enums of the Storage module (Disk.BusType, InitiatorPort.ConnectionType).
        $BusTypeMap = @{
            '0' = 'Unknown'; '1' = 'SCSI'; '2' = 'ATAPI'; '3' = 'ATA'; '4' = 'IEEE1394'; '5' = 'SSA'
            '6' = 'FibreChannel'; '7' = 'USB'; '8' = 'RAID'; '9' = 'iSCSI'; '10' = 'SAS'; '11' = 'SATA'
            '12' = 'SD'; '13' = 'MMC'; '14' = 'Virtual'; '15' = 'FileBackedVirtual'; '16' = 'Spaces'
            '17' = 'NVMe'; '18' = 'SCM'; '19' = 'UFS'
        }

        $Fact = [ordered]@{
            ComputerName = $env:COMPUTERNAME
            Reachable = $true
            OSCaption = $null
            OSBuild = $null
            EditionId = $null
            HyperVInstalled = $false
            MpioInstalled = $false
            DcbInstalled = $false
            DataDisks = @()
            IscsiSessionCount = 0
            FcInitiatorPortCount = 0
            RdmaAdapters = @()
            SetSwitches = @()
            DefaultVhdPath = $null
            VhdOnSmbCount = 0
            VhdOnCsvCount = 0
            VhdLocalCount = 0
            SmbShares = @()
            Errors = @()
        }

        try {
            $CurrentVersion = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
            $Fact.OSCaption = [string](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption
            $Fact.OSBuild = '{0}.{1}' -f $CurrentVersion.CurrentBuildNumber, $CurrentVersion.UBR
            $Fact.EditionId = [string]$CurrentVersion.EditionID
        } catch {
            $Fact.Errors += "OperatingSystem: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-WindowsFeature' -ErrorAction SilentlyContinue) {
                $Features = Get-WindowsFeature -Name 'Hyper-V', 'Multipath-IO', 'Data-Center-Bridging' -ErrorAction Stop
                $Fact.HyperVInstalled = [bool]($Features | Where-Object { $_.Name -eq 'Hyper-V' -and $_.Installed })
                $Fact.MpioInstalled = [bool]($Features | Where-Object { $_.Name -eq 'Multipath-IO' -and $_.Installed })
                $Fact.DcbInstalled = [bool]($Features | Where-Object { $_.Name -eq 'Data-Center-Bridging' -and $_.Installed })
            } else {
                # Images without the ServerManager module: fall back to the services behind the features.
                $Fact.HyperVInstalled = [bool](Get-Service -Name 'vmms' -ErrorAction SilentlyContinue)
                $Fact.MpioInstalled = [bool](Get-Service -Name 'msdsm' -ErrorAction SilentlyContinue)
            }
        } catch {
            $Fact.Errors += "WindowsFeature: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-Disk' -ErrorAction SilentlyContinue) {
                $Fact.DataDisks = @(Get-Disk -ErrorAction Stop | Where-Object { -not $_.IsBoot -and -not $_.IsSystem } | ForEach-Object {
                        $BusType = [string]$_.BusType
                        if ($BusTypeMap.ContainsKey($BusType)) {
                            $BusType = $BusTypeMap[$BusType]
                        }
                        [PSCustomObject]@{
                            Number = $_.Number
                            BusType = $BusType
                            IsClustered = [bool]$_.IsClustered
                            SizeGB = [math]::Round($_.Size / 1GB, 0)
                        }
                    })
            }
        } catch {
            $Fact.Errors += "Disk: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-IscsiSession' -ErrorAction SilentlyContinue) {
                $Fact.IscsiSessionCount = @(Get-IscsiSession -ErrorAction SilentlyContinue).Count
            }
        } catch {
            $Fact.Errors += "IscsiSession: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-InitiatorPort' -ErrorAction SilentlyContinue) {
                $Fact.FcInitiatorPortCount = @(Get-InitiatorPort -ErrorAction SilentlyContinue |
                        Where-Object { @('1', 'FibreChannel') -contains [string]$_.ConnectionType }).Count
            }
        } catch {
            $Fact.Errors += "InitiatorPort: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-NetAdapterRdma' -ErrorAction SilentlyContinue) {
                $Fact.RdmaAdapters = @(Get-NetAdapterRdma -ErrorAction SilentlyContinue | Where-Object { $_.Enabled } | ForEach-Object { [string]$_.Name } | Sort-Object)
            }
        } catch {
            $Fact.Errors += "NetAdapterRdma: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-VMSwitch' -ErrorAction SilentlyContinue) {
                $Fact.SetSwitches = @(Get-VMSwitch -ErrorAction Stop | Where-Object { $_.EmbeddedTeamingEnabled } | ForEach-Object { [string]$_.Name } | Sort-Object)
            }
        } catch {
            $Fact.Errors += "VMSwitch: $($_.Exception.Message)"
        }

        try {
            if (Get-Command -Name 'Get-VMHost' -ErrorAction SilentlyContinue) {
                $Fact.DefaultVhdPath = [string](Get-VMHost -ErrorAction Stop).VirtualHardDiskPath
                # Only the location class of each virtual disk is needed here, not the VM inventory itself.
                $VhdPaths = @(Get-VM -ErrorAction Stop | Get-VMHardDiskDrive -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.Path } | Where-Object { $_ })
                $SmbPaths = @($VhdPaths | Where-Object { $_.StartsWith('\\') })
                $Fact.VhdOnSmbCount = $SmbPaths.Count
                $Fact.VhdOnCsvCount = @($VhdPaths | Where-Object { $_ -match '^[A-Za-z]:\\ClusterStorage\\' }).Count
                $Fact.VhdLocalCount = $VhdPaths.Count - $Fact.VhdOnSmbCount - $Fact.VhdOnCsvCount
                $Fact.SmbShares = @($SmbPaths | ForEach-Object {
                        if ($_ -match '^(\\\\[^\\]+\\[^\\]+)') {
                            $Matches[1].ToLowerInvariant()
                        }
                    } | Sort-Object -Unique)
            }
        } catch {
            $Fact.Errors += "VMHost: $($_.Exception.Message)"
        }

        [PSCustomObject]$Fact
    }
}
