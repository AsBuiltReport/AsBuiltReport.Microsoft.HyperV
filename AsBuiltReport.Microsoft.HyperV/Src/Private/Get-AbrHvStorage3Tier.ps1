function Get-AbrHvStorage3Tier {
    <#
    .SYNOPSIS
        Used by As Built Report to document shared block storage (3-tier) of a cluster or host.
    .DESCRIPTION
        Documents the iSCSI initiator, the sessions (with authentication, digests and bound initiator address),
        the paths per target and initiator network and the iSCSI network interfaces, Fibre Channel initiator
        ports, the Multipath I/O configuration, the shared disks with their number of paths and load balance
        policy, and the physical disk resources of the cluster.
        InfoLevel 2 adds the iSCSI target portals, further MPIO settings and the supported hardware list.
        Health checks highlight shared disks with a single path or without MPIO, targets reached over a single
        initiator network, iSCSI sessions that are not connected or not persistent, a different number of
        iSCSI sessions per target between the nodes, an iSCSI Initiator service that does not start
        automatically, iSCSI interfaces without jumbo frames or with DNS registration, and cluster disks that
        are not online.
    .NOTES
        Author:         Silas Süßmilch
        Twitter:        @AsBuiltReport
        Github:         ex0th
        Credits:        Iain Brighton (@iainbrighton) - PScribo module

    .LINK
        https://github.com/AsBuiltReport/AsBuiltReport.Microsoft.HyperV
    #>
    [CmdletBinding()]
    param (
    )

    begin {
        $LocalizedData = $reportTranslate.GetAbrHvStorage3Tier
        Write-PScriboMessage ($LocalizedData.InfoLevel -f $InfoLevel.Storage3Tier)
    }

    process {
        try {
            $SharedTopology = @(@($HvEnvironment.StorageTopology) | Where-Object { $_ -in 'iSCSI', 'FibreChannel', 'SharedSAS' })
            if ($InfoLevel.Storage3Tier -ge 1 -and $HvNodeSessions.Count -gt 0 -and $SharedTopology.Count -gt 0) {
                Write-PScriboMessage ($LocalizedData.Collecting -f $HvObjectName)
                $IsCluster = [bool]$HvClusterSession

                #region Collection
                $StorageData = @(Invoke-HvNodeCommand -FailureMessage $LocalizedData.HostFailed -ArgumentList $IsCluster -ScriptBlock {
                        param ($IsCluster)
                        $InitiatorPorts = @(Get-InitiatorPort -ErrorAction SilentlyContinue)
                        $HasIscsi = [bool](Get-Command -Name 'Get-IscsiSession' -ErrorAction SilentlyContinue)
                        $MpioFeature = Get-WindowsFeature -Name 'Multipath-IO' -ErrorAction SilentlyContinue
                        $MpioInstalled = [bool]($MpioFeature -and $MpioFeature.Installed)

                        # MPIO disks with their number of paths (read-only WMI class of the MPIO driver) and the assignment of
                        # MPIO disks to system disks with the load balance policy of every disk (mpclaim only reads with -s).
                        $MpioDrives = @()
                        $Mpclaim = @()
                        if ($MpioInstalled) {
                            $MpioDrives = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MPIO_DISK_INFO' -ErrorAction SilentlyContinue |
                                    ForEach-Object { @($_.DriveInfo | Where-Object { $_ }) } | ForEach-Object {
                                        [PSCustomObject]@{
                                            Name = [string]$_.Name
                                            SerialNumber = [string]$_.SerialNumber
                                            NumberPaths = [string]$_.NumberPaths
                                        }
                                    })
                            if (Get-Command -Name 'mpclaim.exe' -ErrorAction SilentlyContinue) {
                                $Mpclaim = [string[]]@(& mpclaim.exe -s -d 2>$null)
                            }
                        }

                        $Mpio = $null
                        if ($MpioInstalled -and (Get-Command -Name 'Get-MSDSMGlobalDefaultLoadBalancePolicy' -ErrorAction SilentlyContinue)) {
                            $Setting = Get-MPIOSetting -ErrorAction SilentlyContinue
                            $AutoClaim = Get-MSDSMAutomaticClaimSettings -ErrorAction SilentlyContinue
                            $Mpio = [PSCustomObject]@{
                                LoadBalancePolicy = [string](Get-MSDSMGlobalDefaultLoadBalancePolicy -ErrorAction SilentlyContinue)
                                AutoClaimBusTypes = [string[]]@($(if ($AutoClaim) {
                                            $AutoClaim.Keys | Where-Object { $AutoClaim[$_] } | ForEach-Object { [string]$_ }
                                        }))
                                PathVerification = [string]$Setting.PathVerificationState
                                PathVerificationPeriod = [string]$Setting.PathVerificationPeriod
                                PdoRemovePeriod = [string]$Setting.PDORemovePeriod
                                RetryCount = [string]$Setting.RetryCount
                                DiskTimeout = [string]$Setting.DiskTimeoutValue
                                SupportedHardware = [string[]]@(Get-MSDSMSupportedHW -ErrorAction SilentlyContinue | ForEach-Object {
                                        '{0} {1}' -f ([string]$_.VendorId).Trim(), ([string]$_.ProductId).Trim()
                                    })
                            }
                        }

                        # Shared disks: iSCSI and Fibre Channel always, SAS only when the disk is clustered.
                        $Disks = @(Get-Disk -ErrorAction SilentlyContinue | Where-Object {
                                $Bus = [string]$_.BusType
                                $Bus -in 'iSCSI', 'FibreChannel', 'Fibre Channel' -or ($Bus -eq 'SAS' -and $IsCluster -and $_.IsClustered)
                            } | ForEach-Object {
                                [PSCustomObject]@{
                                    Number = [string]$_.Number
                                    FriendlyName = [string]$_.FriendlyName
                                    SerialNumber = ([string]$_.SerialNumber).Trim()
                                    Path = [string]$_.Path
                                    BusType = [string]$_.BusType
                                    Size = [double]$_.Size
                                    IsClustered = [string][bool]$_.IsClustered
                                }
                            })

                        $IscsiSessions = @()
                        $IscsiPortals = @()
                        $IscsiPersistentTargets = [string[]]@()
                        $IscsiAdapters = @()
                        $IscsiService = $null
                        if ($HasIscsi) {
                            $Service = Get-Service -Name 'MSiSCSI' -ErrorAction SilentlyContinue
                            if ($Service) {
                                $IscsiService = [PSCustomObject]@{ Status = [string]$Service.Status; StartType = [string]$Service.StartType }
                            }
                            $IscsiSessions = @(Get-IscsiSession -ErrorAction SilentlyContinue | ForEach-Object {
                                    $Session = $_
                                    $Connections = @(Get-IscsiConnection -IscsiSession $Session -ErrorAction SilentlyContinue)
                                    [PSCustomObject]@{
                                        TargetNodeAddress = [string]$Session.TargetNodeAddress
                                        IsConnected = [string][bool]$Session.IsConnected
                                        IsPersistent = [string][bool]$Session.IsPersistent
                                        AuthenticationType = [string]$Session.AuthenticationType
                                        IsHeaderDigest = [string][bool]$Session.IsHeaderDigest
                                        IsDataDigest = [string][bool]$Session.IsDataDigest
                                        InitiatorPortalAddress = [string]$Session.InitiatorPortalAddress
                                        Connections = $Connections.Count
                                        InitiatorAddresses = [string[]]@($Connections | ForEach-Object { [string]$_.InitiatorAddress } | Select-Object -Unique)
                                        TargetAddresses = [string[]]@($Connections | ForEach-Object {
                                                '{0}:{1}' -f $_.TargetAddress, $_.TargetPortNumber
                                            } | Select-Object -Unique)
                                    }
                                })
                            # Network interfaces with the initiator addresses of the sessions.
                            $IscsiAdapters = @(foreach ($Address in @($IscsiSessions | ForEach-Object { @($_.InitiatorAddresses) } | Where-Object { $_ } | Sort-Object -Unique)) {
                                    $IpInfo = Get-NetIPAddress -IPAddress $Address -ErrorAction SilentlyContinue | Select-Object -First 1
                                    if (-not $IpInfo) {
                                        continue
                                    }
                                    $Alias = [string]$IpInfo.InterfaceAlias
                                    $Jumbo = Get-NetAdapterAdvancedProperty -Name $Alias -RegistryKeyword '*JumboPacket' -ErrorAction SilentlyContinue | Select-Object -First 1
                                    $Dns = Get-DnsClient -InterfaceAlias $Alias -ErrorAction SilentlyContinue | Select-Object -First 1
                                    [PSCustomObject]@{
                                        Name = $Alias
                                        IPAddress = '{0}/{1}' -f $IpInfo.IPAddress, $IpInfo.PrefixLength
                                        Mtu = [string](Get-NetIPInterface -InterfaceAlias $Alias -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1).NlMtu
                                        JumboPacket = $(if ($Jumbo) { [string](@($Jumbo.RegistryValue) | Select-Object -First 1) } else { '' })
                                        RegisterInDns = $(if ($Dns) { [string][bool]$Dns.RegisterThisConnectionsAddress } else { '' })
                                    }
                                })
                            # Persistent logins (favorite targets); sessions restored from them report IsPersistent False.
                            $IscsiPersistentTargets = [string[]]@(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSiSCSIInitiator_PersistentLoginClass' -ErrorAction SilentlyContinue |
                                    ForEach-Object { [string]$_.TargetName } | Where-Object { $_ })
                            $IscsiPortals = @(Get-IscsiTargetPortal -ErrorAction SilentlyContinue | ForEach-Object {
                                    [PSCustomObject]@{
                                        Address = [string]$_.TargetPortalAddress
                                        Port = [string]$_.TargetPortalPortNumber
                                        InitiatorAddress = [string]$_.InitiatorPortalAddress
                                    }
                                })
                        }

                        [PSCustomObject]@{
                            MpioInstalled = [string]$MpioInstalled
                            Mpio = $Mpio
                            MpioDrives = $MpioDrives
                            Mpclaim = $Mpclaim
                            Disks = $Disks
                            IscsiSessions = $IscsiSessions
                            IscsiPortals = $IscsiPortals
                            IscsiPersistentTargets = $IscsiPersistentTargets
                            IscsiAdapters = $IscsiAdapters
                            IscsiService = $IscsiService
                            IscsiInitiator = [string[]]@($InitiatorPorts | Where-Object { [string]$_.ConnectionType -eq 'iSCSI' } |
                                    ForEach-Object { [string]$_.NodeAddress })
                            FcPorts = @($InitiatorPorts | Where-Object { [string]$_.ConnectionType -match '^Fibre ?Channel$' } | ForEach-Object {
                                    [PSCustomObject]@{
                                        NodeAddress = [string]$_.NodeAddress
                                        PortAddress = [string]$_.PortAddress
                                        OperationalStatus = [string](@($_.OperationalStatus) -join ', ')
                                    }
                                })
                        }
                    } | Sort-Object -Property NodeName)

                $ClusterDisks = @()
                if ($IsCluster) {
                    $ClusterDisks = @(Invoke-Command -Session $HvClusterSession -ErrorAction Stop -ScriptBlock {
                            Get-ClusterResource -ErrorAction Stop | Where-Object { [string]$_.ResourceType -eq 'Physical Disk' } | ForEach-Object {
                                [PSCustomObject]@{
                                    Name = [string]$_.Name
                                    OwnerGroup = [string]$_.OwnerGroup
                                    OwnerNode = [string]$_.OwnerNode
                                    State = [string]$_.State
                                    IsCsv = 'False'
                                }
                            }
                            # Disks added to Cluster Shared Volumes are no longer listed as cluster resources.
                            Get-ClusterSharedVolume -ErrorAction SilentlyContinue | ForEach-Object {
                                [PSCustomObject]@{
                                    Name = [string]$_.Name
                                    OwnerGroup = ''
                                    OwnerNode = [string]$_.OwnerNode
                                    State = [string]$_.State
                                    IsCsv = 'True'
                                }
                            }
                        } | Sort-Object -Property Name)
                }

                $ClusterNetworks = @()
                if ($IsCluster) {
                    $ClusterNetworks = @(Invoke-Command -Session $HvClusterSession -ErrorAction SilentlyContinue -ScriptBlock {
                            Get-ClusterNetwork -ErrorAction SilentlyContinue | ForEach-Object {
                                $Network = $_
                                [PSCustomObject]@{
                                    Name = [string]$Network.Name
                                    Subnets = [string[]]@(for ($Index = 0; $Index -lt @($Network.Ipv4Addresses).Count; $Index++) {
                                            '{0}/{1}' -f @($Network.Ipv4Addresses)[$Index], @($Network.Ipv4PrefixLengths)[$Index]
                                        })
                                }
                            }
                        })
                }

                # MPIO claim, number of paths and load balance policy of every shared disk.
                foreach ($HostItem in $StorageData) {
                    $MpioDisks = @(Resolve-HvMpioDisk -Disk @($HostItem.Disks) -MpioDrive @($HostItem.MpioDrives) -MpclaimOutput @($HostItem.Mpclaim))
                    foreach ($Disk in @($HostItem.Disks | Where-Object { $_ })) {
                        $State = $MpioDisks | Where-Object { $_.Number -eq [string]$Disk.Number } | Select-Object -First 1
                        $Disk | Add-Member -MemberType NoteProperty -Name 'Claimed' -Value $(if ($State) { $State.Claimed } else { 'False' }) -Force
                        $Disk | Add-Member -MemberType NoteProperty -Name 'Paths' -Value $(if ($State) { $State.Paths } else { $null }) -Force
                        $Disk | Add-Member -MemberType NoteProperty -Name 'Policy' -Value $(if ($State) { $State.Policy } else { '' }) -Force
                    }
                }

                # Sessions restored from persistent logins count as persistent.
                foreach ($HostItem in $StorageData) {
                    $HostItem | Add-Member -MemberType NoteProperty -Name 'IscsiSessions' -Force -Value @(
                        Resolve-HvIscsiPersistence -Session @($HostItem.IscsiSessions) -PersistentTarget @($HostItem.IscsiPersistentTargets))
                }

                # iSCSI paths per target and initiator network; the initiator addresses get the prefix length of their interface.
                $PathInput = @(foreach ($HostItem in $StorageData) {
                        $Prefixes = @{}
                        foreach ($Adapter in @($HostItem.IscsiAdapters | Where-Object { $_ })) {
                            $Prefixes[([string]$Adapter.IPAddress).Split('/')[0]] = [string]$Adapter.IPAddress
                        }
                        [PSCustomObject]@{
                            NodeName = $HostItem.NodeName
                            IscsiSessions = @(foreach ($Session in @($HostItem.IscsiSessions | Where-Object { $_ })) {
                                    [PSCustomObject]@{
                                        TargetNodeAddress = $Session.TargetNodeAddress
                                        IsConnected = $Session.IsConnected
                                        InitiatorAddresses = [string[]]@(@($Session.InitiatorAddresses) | Where-Object { $_ } | ForEach-Object {
                                                if ($Prefixes.ContainsKey([string]$_)) { $Prefixes[[string]$_] } else { [string]$_ }
                                            })
                                        TargetAddresses = [string[]]@($Session.TargetAddresses)
                                    }
                                })
                            IscsiPortals = @($HostItem.IscsiPortals)
                        }
                    })
                $IscsiPaths = @(Resolve-HvIscsiPath -StorageData $PathInput -ClusterNetwork $ClusterNetworks)
                $PortalFindings = @(Resolve-HvIscsiPortal -StorageData $PathInput)
                $AdapterFindings = @(foreach ($HostItem in $StorageData) {
                        Resolve-HvIscsiAdapter -Adapter @($HostItem.IscsiAdapters) | ForEach-Object {
                            $_ | Add-Member -MemberType NoteProperty -Name 'NodeName' -Value $HostItem.NodeName -PassThru
                        }
                    })

                $Findings = @(foreach ($HostItem in $StorageData) {
                        Resolve-HvStoragePath -StorageData $HostItem | ForEach-Object {
                            $_ | Add-Member -MemberType NoteProperty -Name 'NodeName' -Value $HostItem.NodeName -PassThru
                        }
                    })
                $InitiatorFindings = @(Resolve-HvIscsiInitiator -StorageData $StorageData -IsCluster:$IsCluster)
                #endregion Collection

                #region Objects
                # The operational status of the software initiator port is left out: it often reports 'Port Error'
                # while all sessions are connected, because the port has no link state of its own.
                $InitiatorObj = @(foreach ($HostItem in $StorageData) {
                        $Sessions = @($HostItem.IscsiSessions | Where-Object { $_ })
                        if ($Sessions.Count -eq 0 -and @($HostItem.IscsiPortals | Where-Object { $_ }).Count -eq 0) {
                            continue
                        }
                        [PSCustomObject][ordered]@{
                            $LocalizedData.HostName = $HostItem.NodeName
                            $LocalizedData.InitiatorName = ConvertTo-HvDisplayValue $HostItem.IscsiInitiator
                            $LocalizedData.ServiceStatus = $(if ($HostItem.IscsiService) { ConvertTo-HvDisplayValue $HostItem.IscsiService.Status -Label } else { '--' })
                            $LocalizedData.StartType = $(if ($HostItem.IscsiService) { ConvertTo-HvDisplayValue $HostItem.IscsiService.StartType -Label } else { '--' })
                            $LocalizedData.Targets = @($Sessions | ForEach-Object { [string]$_.TargetNodeAddress } | Sort-Object -Unique).Count
                            $LocalizedData.Sessions = $Sessions.Count
                        }
                    })
                # Sorted by host, target, initiator address and target address; addresses sort by their numeric octets.
                $AddressKey = {
                    param ($Value)
                    $First = [string](@($Value | Where-Object { $_ }) | Select-Object -First 1)
                    (($First -split '[.:]') | ForEach-Object { if ($_ -match '^\d+$') { '{0:D5}' -f [int]$_ } else { $_ } }) -join '.'
                }
                $SessionObj = @(foreach ($HostItem in $StorageData) {
                        $Sorted = @($HostItem.IscsiSessions | Where-Object { $_ } | Sort-Object -Property @{ Expression = { [string]$_.TargetNodeAddress } },
                            @{ Expression = { & $AddressKey $_.InitiatorAddresses } }, @{ Expression = { & $AddressKey $_.TargetAddresses } })
                        foreach ($Session in $Sorted) {
                            $Auth = [string]$Session.AuthenticationType
                            $AuthLabel = if ($Auth) { $LocalizedData["Auth$($Auth.ToUpperInvariant())"] }
                            $Digests = @()
                            if ($Session.IsHeaderDigest -eq 'True') { $Digests += $LocalizedData.DigestHeader }
                            if ($Session.IsDataDigest -eq 'True') { $Digests += $LocalizedData.DigestData }
                            $Bound = [string]$Session.InitiatorPortalAddress
                            [PSCustomObject][ordered]@{
                                $LocalizedData.HostName = $HostItem.NodeName
                                $LocalizedData.Target = $Session.TargetNodeAddress
                                $LocalizedData.InitiatorAddress = ConvertTo-HvDisplayValue $Session.InitiatorAddresses
                                $LocalizedData.TargetAddress = ConvertTo-HvDisplayValue $Session.TargetAddresses
                                $LocalizedData.Connections = $Session.Connections
                                $LocalizedData.Authentication = $(if ($AuthLabel) { $AuthLabel } else { ConvertTo-HvDisplayValue $Auth })
                                $LocalizedData.Digest = $(if ($Digests.Count -gt 0) { $Digests -join ', ' } else { $LocalizedData.DigestNone })
                                $LocalizedData.BoundInitiator = $(if ($Bound -and $Bound -notin '0.0.0.0', '::') { $Bound } else { $LocalizedData.ValueDefaultInitiator })
                                $LocalizedData.Persistent = ConvertTo-HvDisplayValue ($Session.IsPersistent -eq 'True')
                                $LocalizedData.Connected = ConvertTo-HvDisplayValue ($Session.IsConnected -eq 'True')
                            }
                        }
                    })
                $PathObj = @(foreach ($PathItem in $IscsiPaths) {
                        [PSCustomObject][ordered]@{
                            $LocalizedData.HostName = $PathItem.NodeName
                            $LocalizedData.Target = $PathItem.Target
                            $LocalizedData.Networks = ConvertTo-HvDisplayValue $PathItem.Networks
                            $LocalizedData.ConnectedSessions = $LocalizedData.ValueOf -f $PathItem.Connected, $PathItem.Sessions
                        }
                    })
                $IscsiAdapterObj = @(foreach ($HostItem in $StorageData) {
                        foreach ($Adapter in @($HostItem.IscsiAdapters | Where-Object { $_ } | Sort-Object -Property Name)) {
                            [PSCustomObject][ordered]@{
                                $LocalizedData.HostName = $HostItem.NodeName
                                $LocalizedData.Interface = $Adapter.Name
                                $LocalizedData.IPAddress = ConvertTo-HvDisplayValue $Adapter.IPAddress
                                $LocalizedData.Mtu = ConvertTo-HvDisplayValue $Adapter.Mtu
                                $LocalizedData.JumboPacket = ConvertTo-HvDisplayValue $Adapter.JumboPacket
                                $LocalizedData.RegisterInDns = $(if ($Adapter.RegisterInDns -eq '') { '--' } else { ConvertTo-HvDisplayValue ($Adapter.RegisterInDns -eq 'True') })
                            }
                        }
                    })
                $PortalObj = @()
                if ($InfoLevel.Storage3Tier -ge 2) {
                    $PortalObj = @(foreach ($HostItem in $StorageData) {
                            foreach ($Portal in @($HostItem.IscsiPortals)) {
                                [PSCustomObject][ordered]@{
                                    $LocalizedData.HostName = $HostItem.NodeName
                                    $LocalizedData.Portal = '{0}:{1}' -f $Portal.Address, $Portal.Port
                                    $LocalizedData.InitiatorAddress = ConvertTo-HvDisplayValue $Portal.InitiatorAddress
                                }
                            }
                        })
                }

                $FcObj = @(foreach ($HostItem in $StorageData) {
                        foreach ($Port in @($HostItem.FcPorts)) {
                            [PSCustomObject][ordered]@{
                                $LocalizedData.HostName = $HostItem.NodeName
                                $LocalizedData.Wwnn = ConvertTo-HvDisplayValue $Port.NodeAddress
                                $LocalizedData.Wwpn = ConvertTo-HvDisplayValue $Port.PortAddress
                                $LocalizedData.Status = ConvertTo-HvDisplayValue $Port.OperationalStatus -Label
                            }
                        }
                    })

                $MpioObj = @(foreach ($HostItem in $StorageData) {
                        $Mpio = $HostItem.Mpio
                        $PolicyLabel = if ($Mpio -and $Mpio.LoadBalancePolicy) { $LocalizedData["Policy$($Mpio.LoadBalancePolicy)"] }
                        $InObj = [ordered]@{
                            $LocalizedData.HostName = $HostItem.NodeName
                            $LocalizedData.MpioInstalled = ConvertTo-HvDisplayValue ($HostItem.MpioInstalled -eq 'True')
                            $LocalizedData.LoadBalancePolicy = $(if ($PolicyLabel) { $PolicyLabel } elseif ($Mpio) { ConvertTo-HvDisplayValue $Mpio.LoadBalancePolicy } else { '--' })
                            $LocalizedData.AutoClaim = $(if ($Mpio) { ConvertTo-HvDisplayValue $Mpio.AutoClaimBusTypes } else { '--' })
                            $LocalizedData.PathVerification = $(if ($Mpio) { ConvertTo-HvDisplayValue $Mpio.PathVerification } else { '--' })
                        }
                        if ($InfoLevel.Storage3Tier -ge 2) {
                            $InObj[$LocalizedData.PdoRemovePeriod] = $(if ($Mpio) { ConvertTo-HvDisplayValue $Mpio.PdoRemovePeriod } else { '--' })
                            $InObj[$LocalizedData.DiskTimeout] = $(if ($Mpio) { ConvertTo-HvDisplayValue $Mpio.DiskTimeout } else { '--' })
                            $InObj[$LocalizedData.SupportedHardware] = $(if ($Mpio) {
                                    ConvertTo-HvDisplayValue @(Format-HvMpioHardware -Hardware @($Mpio.SupportedHardware) -IscsiLabel $LocalizedData.IscsiAutoClaim)
                                } else { '--' })
                        }
                        [PSCustomObject]$InObj
                    })

                $DiskObj = @(foreach ($HostItem in $StorageData) {
                        foreach ($Disk in @($HostItem.Disks | Sort-Object -Property { [int]$_.Number })) {
                            [PSCustomObject][ordered]@{
                                $LocalizedData.HostName = $HostItem.NodeName
                                $LocalizedData.DiskNumber = $Disk.Number
                                $LocalizedData.DiskName = ConvertTo-HvDisplayValue $Disk.FriendlyName
                                $LocalizedData.BusType = ConvertTo-HvDisplayValue $Disk.BusType
                                $LocalizedData.Size = ConvertTo-HvSize $Disk.Size
                                $LocalizedData.Paths = $(if ($null -ne $Disk.Paths -and [string]$Disk.Paths -ne '') {
                                        [string]$Disk.Paths
                                    } elseif ($Disk.Claimed -eq 'True') {
                                        $LocalizedData.ValueClaimedUnknown
                                    } else {
                                        $LocalizedData.ValueNotClaimed
                                    })
                                $LocalizedData.DiskPolicy = $(if ($Disk.Policy -and $LocalizedData["Policy$($Disk.Policy)"]) {
                                        $LocalizedData["Policy$($Disk.Policy)"]
                                    } else {
                                        ConvertTo-HvDisplayValue $Disk.Policy
                                    })
                                $LocalizedData.Clustered = ConvertTo-HvDisplayValue ($Disk.IsClustered -eq 'True')
                            }
                        }
                    })

                $ClusterDiskObj = @(foreach ($Disk in $ClusterDisks) {
                        [PSCustomObject][ordered]@{
                            $LocalizedData.ResourceName = $Disk.Name
                            $LocalizedData.OwnerGroup = ConvertTo-HvDisplayValue $Disk.OwnerGroup
                            $LocalizedData.OwnerNode = ConvertTo-HvDisplayValue $Disk.OwnerNode
                            $LocalizedData.State = ConvertTo-HvDisplayValue $Disk.State -Label
                            $LocalizedData.Csv = ConvertTo-HvDisplayValue ($Disk.IsCsv -eq 'True')
                        }
                    })
                #endregion Objects

                #region Health checks
                $PathFindings = @($Findings | Where-Object { $_.Check -in 'MpioMissing', 'SinglePath' })
                $ShowPathCheck = ($Healthcheck.Storage3Tier.PathRedundancy -and $PathFindings.Count -gt 0)
                if ($ShowPathCheck) {
                    foreach ($Finding in @($PathFindings | Where-Object { $_.Check -eq 'MpioMissing' })) {
                        $MpioObj | Where-Object { $_.$($LocalizedData.HostName) -eq $Finding.NodeName } |
                            Set-Style -Style Warning -Property $LocalizedData.MpioInstalled
                    }
                    foreach ($Finding in @($PathFindings | Where-Object { $_.Check -eq 'SinglePath' })) {
                        $Number = ([string]$Finding.Object).Split(' ')[0]
                        $DiskObj | Where-Object { $_.$($LocalizedData.HostName) -eq $Finding.NodeName -and $_.$($LocalizedData.DiskNumber) -eq $Number } |
                            Set-Style -Style Warning -Property $LocalizedData.Paths
                    }
                }
                $SessionFindings = @($Findings | Where-Object { $_.Check -in 'IscsiNotConnected', 'IscsiNotPersistent' })
                $ShowSessionCheck = ($Healthcheck.Storage3Tier.IscsiSession -and ($SessionFindings.Count -gt 0 -or $PortalFindings.Count -gt 0))
                if ($ShowSessionCheck) {
                    foreach ($Finding in $SessionFindings) {
                        $Column = if ($Finding.Check -eq 'IscsiNotConnected') { $LocalizedData.Connected } else { $LocalizedData.Persistent }
                        $SessionObj | Where-Object { $_.$($LocalizedData.HostName) -eq $Finding.NodeName -and $_.$($LocalizedData.Target) -eq $Finding.Object } |
                            Set-Style -Style $Finding.Severity -Property $Column
                    }
                    foreach ($Finding in $PortalFindings) {
                        $SessionObj | Where-Object {
                            $_.$($LocalizedData.HostName) -eq $Finding.NodeName -and $_.$($LocalizedData.Target) -eq $Finding.Target -and
                            $_.$($LocalizedData.InitiatorAddress) -eq $Finding.InitiatorAddress -and $_.$($LocalizedData.TargetAddress) -eq $Finding.TargetAddress
                        } | Set-Style -Style Warning -Property $LocalizedData.TargetAddress
                        $PortalObj | Where-Object { $_.$($LocalizedData.HostName) -eq $Finding.NodeName -and $_.$($LocalizedData.Portal) -in $Finding.UnusedPortals } |
                            Set-Style -Style Warning -Property $LocalizedData.Portal
                    }
                }
                $ShowInitiatorCheck = ($Healthcheck.Storage3Tier.IscsiSession -and $InitiatorFindings.Count -gt 0)
                if ($ShowInitiatorCheck) {
                    foreach ($Finding in @($InitiatorFindings | Where-Object { $_.Check -eq 'IscsiServiceState' })) {
                        $InitiatorObj | Where-Object { $_.$($LocalizedData.HostName) -eq $Finding.NodeName } |
                            Set-Style -Style Warning -Property $LocalizedData.ServiceStatus, $LocalizedData.StartType
                    }
                    if (@($InitiatorFindings | Where-Object { $_.Check -eq 'IscsiUnevenSessions' }).Count -gt 0) {
                        $InitiatorObj | Set-Style -Style Warning -Property $LocalizedData.Sessions
                    }
                }
                $SingleNetworkPaths = @($IscsiPaths | Where-Object { $_.SingleNetwork })
                $ShowNetworkCheck = ($Healthcheck.Storage3Tier.PathRedundancy -and $SingleNetworkPaths.Count -gt 0)
                if ($ShowNetworkCheck) {
                    foreach ($PathItem in $SingleNetworkPaths) {
                        $PathObj | Where-Object { $_.$($LocalizedData.HostName) -eq $PathItem.NodeName -and $_.$($LocalizedData.Target) -eq $PathItem.Target } |
                            Set-Style -Style Warning -Property $LocalizedData.Networks
                    }
                }
                if ($Healthcheck.Storage3Tier.IscsiSession) {
                    foreach ($PathItem in @($IscsiPaths | Where-Object { $_.Disconnected })) {
                        $PathObj | Where-Object { $_.$($LocalizedData.HostName) -eq $PathItem.NodeName -and $_.$($LocalizedData.Target) -eq $PathItem.Target } |
                            Set-Style -Style Critical -Property $LocalizedData.ConnectedSessions
                    }
                }
                $ShowAdapterCheck = ($Healthcheck.Storage3Tier.IscsiAdapter -and $AdapterFindings.Count -gt 0)
                if ($ShowAdapterCheck) {
                    foreach ($Finding in $AdapterFindings) {
                        $Column = if ($Finding.Check -eq 'IscsiNoJumbo') { $LocalizedData.JumboPacket } else { $LocalizedData.RegisterInDns }
                        $IscsiAdapterObj | Where-Object { $_.$($LocalizedData.HostName) -eq $Finding.NodeName -and $_.$($LocalizedData.Interface) -eq $Finding.Object } |
                            Set-Style -Style Warning -Property $Column
                    }
                }
                $DiskIssues = @($ClusterDisks | Where-Object { (ConvertTo-HvResourceSeverity $_.State) -ne 'Ok' })
                $ShowClusterDiskCheck = ($Healthcheck.Storage3Tier.ClusterDiskState -and $DiskIssues.Count -gt 0)
                if ($ShowClusterDiskCheck) {
                    foreach ($Disk in $DiskIssues) {
                        $ClusterDiskObj | Where-Object { $_.$($LocalizedData.ResourceName) -eq $Disk.Name } |
                            Set-Style -Style (ConvertTo-HvResourceSeverity $Disk.State) -Property $LocalizedData.State
                    }
                }
                # One entry per object and host; several sessions to the same target are counted instead of repeated.
                $FindingList = {
                    param ([String[]] $CheckNames)
                    (@($Findings | Where-Object { $_.Check -in $CheckNames } | Group-Object -Property Object, NodeName | ForEach-Object {
                                $First = $_.Group[0]
                                $Where = if ($_.Count -gt 1) { '{0}, {1}x' -f $First.NodeName, $_.Count } else { $First.NodeName }
                                if ($First.Object) { '{0} ({1})' -f $First.Object, $Where } else { $Where }
                            }) -join ', ')
                }
                #endregion Health checks

                Section -Style Heading2 $LocalizedData.Heading {
                    Paragraph ($LocalizedData.ParagraphSummary -f $HvObjectName)
                    BlankLine

                    if ($SessionObj.Count -gt 0 -or $PortalObj.Count -gt 0 -or $InitiatorObj.Count -gt 0) {
                        Section -Style Heading3 $LocalizedData.HeadingIscsi {
                            if ($InitiatorObj.Count -gt 0) {
                                $TableParams = @{
                                    Name = "$($LocalizedData.TableIscsiInitiator) - $HvObjectName"
                                    List = $false
                                    ColumnWidths = 15, 41, 12, 12, 10, 10
                                }
                                if ($Report.ShowTableCaptions) {
                                    $TableParams['Caption'] = "- $($TableParams.Name)"
                                }
                                $InitiatorObj | Table @TableParams
                                if ($ShowInitiatorCheck) {
                                    Paragraph $LocalizedData.HealthCheck -Bold -Underline
                                    BlankLine
                                    $ServiceHosts = @($InitiatorFindings | Where-Object { $_.Check -eq 'IscsiServiceState' } | ForEach-Object { $_.NodeName })
                                    if ($ServiceHosts.Count -gt 0) {
                                        Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiServiceFinding -f ($ServiceHosts -join ', ')) -Recommendation $LocalizedData.IscsiServiceBP
                                    }
                                    $Uneven = @($InitiatorFindings | Where-Object { $_.Check -eq 'IscsiUnevenSessions' } | ForEach-Object { '{0} ({1})' -f $_.Object, $_.NodeName })
                                    if ($Uneven.Count -gt 0) {
                                        Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiUnevenFinding -f ($Uneven -join '; ')) -Recommendation $LocalizedData.IscsiUnevenBP
                                    }
                                }
                                BlankLine
                            }
                            if ($SessionObj.Count -gt 0) {
                                $TableParams = @{
                                    Name = "$($LocalizedData.TableIscsiSessions) - $HvObjectName"
                                    List = $false
                                    ColumnWidths = 10, 19, 10, 12, 7, 9, 8, 9, 8, 8
                                }
                                if ($Report.ShowTableCaptions) {
                                    $TableParams['Caption'] = "- $($TableParams.Name)"
                                }
                                $SessionObj | Table @TableParams
                            } else {
                                Paragraph $LocalizedData.NoIscsiSessions
                            }
                            if ($ShowSessionCheck) {
                                Paragraph $LocalizedData.HealthCheck -Bold -Underline
                                BlankLine
                                if (@($SessionFindings | Where-Object { $_.Check -eq 'IscsiNotConnected' }).Count -gt 0) {
                                    Write-HvHealthCheck -Area $LocalizedData.Heading -Severity Critical -Finding ($LocalizedData.IscsiNotConnectedFinding -f (& $FindingList 'IscsiNotConnected')) -Recommendation $LocalizedData.IscsiNotConnectedBP
                                }
                                if (@($SessionFindings | Where-Object { $_.Check -eq 'IscsiNotPersistent' }).Count -gt 0) {
                                    Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiNotPersistentFinding -f (& $FindingList 'IscsiNotPersistent')) -Recommendation $LocalizedData.IscsiNotPersistentBP
                                }
                                if ($PortalFindings.Count -gt 0) {
                                    $Shared = @($PortalFindings | ForEach-Object {
                                            $LocalizedData.IscsiSharedPortalItem -f $_.NodeName, $_.InitiatorAddress, $_.TargetAddress, $_.Sessions, ($_.UnusedPortals -join ', ')
                                        })
                                    Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiSharedPortalFinding -f ($Shared -join '; ')) -Recommendation $LocalizedData.IscsiSharedPortalBP
                                }
                            }
                            if ($PathObj.Count -gt 0) {
                                BlankLine
                                Paragraph $LocalizedData.ParagraphIscsiPaths
                                BlankLine
                                $TableParams = @{
                                    Name = "$($LocalizedData.TableIscsiPaths) - $HvObjectName"
                                    List = $false
                                    ColumnWidths = 16, 34, 34, 16
                                }
                                if ($Report.ShowTableCaptions) {
                                    $TableParams['Caption'] = "- $($TableParams.Name)"
                                }
                                $PathObj | Table @TableParams
                                if ($ShowNetworkCheck) {
                                    Paragraph $LocalizedData.HealthCheck -Bold -Underline
                                    BlankLine
                                    $Single = @($SingleNetworkPaths | ForEach-Object { '{0} ({1})' -f $_.Target, $_.NodeName })
                                    Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiSingleNetworkFinding -f ($Single -join ', ')) -Recommendation $LocalizedData.IscsiSingleNetworkBP
                                }
                            }
                            if ($IscsiAdapterObj.Count -gt 0) {
                                BlankLine
                                $TableParams = @{
                                    Name = "$($LocalizedData.TableIscsiAdapters) - $HvObjectName"
                                    List = $false
                                    ColumnWidths = 16, 26, 20, 10, 14, 14
                                }
                                if ($Report.ShowTableCaptions) {
                                    $TableParams['Caption'] = "- $($TableParams.Name)"
                                }
                                $IscsiAdapterObj | Table @TableParams
                                if ($ShowAdapterCheck) {
                                    Paragraph $LocalizedData.HealthCheck -Bold -Underline
                                    BlankLine
                                    $NoJumbo = @($AdapterFindings | Where-Object { $_.Check -eq 'IscsiNoJumbo' } | ForEach-Object { '{0} ({1})' -f $_.Object, $_.NodeName })
                                    if ($NoJumbo.Count -gt 0) {
                                        Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiNoJumboFinding -f ($NoJumbo -join ', ')) -Recommendation $LocalizedData.IscsiNoJumboBP
                                    }
                                    $DnsRegistration = @($AdapterFindings | Where-Object { $_.Check -eq 'IscsiDnsRegistration' } | ForEach-Object { '{0} ({1})' -f $_.Object, $_.NodeName })
                                    if ($DnsRegistration.Count -gt 0) {
                                        Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.IscsiDnsFinding -f ($DnsRegistration -join ', ')) -Recommendation $LocalizedData.IscsiDnsBP
                                    }
                                }
                            }
                            if ($PortalObj.Count -gt 0) {
                                BlankLine
                                $TableParams = @{
                                    Name = "$($LocalizedData.TableIscsiPortals) - $HvObjectName"
                                    List = $false
                                    ColumnWidths = 30, 35, 35
                                }
                                if ($Report.ShowTableCaptions) {
                                    $TableParams['Caption'] = "- $($TableParams.Name)"
                                }
                                $PortalObj | Table @TableParams
                            }
                        }
                    }

                    if ($FcObj.Count -gt 0) {
                        Section -Style Heading3 $LocalizedData.HeadingFc {
                            $TableParams = @{
                                Name = "$($LocalizedData.TableFc) - $HvObjectName"
                                List = $false
                                ColumnWidths = 22, 28, 28, 22
                            }
                            if ($Report.ShowTableCaptions) {
                                $TableParams['Caption'] = "- $($TableParams.Name)"
                            }
                            $FcObj | Table @TableParams
                        }
                    }

                    Section -Style Heading3 $LocalizedData.HeadingMpio {
                        $TableParams = @{
                            Name = "$($LocalizedData.TableMpio) - $HvObjectName"
                            List = $false
                        }
                        if ($InfoLevel.Storage3Tier -ge 2) {
                            $TableParams['ColumnWidths'] = 12, 9, 13, 12, 11, 10, 10, 23
                        } else {
                            $TableParams['ColumnWidths'] = 20, 14, 24, 22, 20
                        }
                        if ($Report.ShowTableCaptions) {
                            $TableParams['Caption'] = "- $($TableParams.Name)"
                        }
                        $MpioObj | Table @TableParams
                    }

                    Section -Style Heading3 $LocalizedData.HeadingDisks {
                        if ($DiskObj.Count -eq 0) {
                            Paragraph $LocalizedData.NoDisks
                        } else {
                            Paragraph $LocalizedData.ParagraphDisks
                            BlankLine
                            $TableParams = @{
                                Name = "$($LocalizedData.TableDisks) - $HvObjectName"
                                List = $false
                                ColumnWidths = 14, 7, 21, 10, 11, 13, 13, 11
                            }
                            if ($Report.ShowTableCaptions) {
                                $TableParams['Caption'] = "- $($TableParams.Name)"
                            }
                            $DiskObj | Table @TableParams
                        }
                        if ($ShowPathCheck) {
                            Paragraph $LocalizedData.HealthCheck -Bold -Underline
                            BlankLine
                            if (@($PathFindings | Where-Object { $_.Check -eq 'MpioMissing' }).Count -gt 0) {
                                Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.MpioMissingFinding -f (& $FindingList 'MpioMissing')) -Recommendation $LocalizedData.MpioMissingBP
                            }
                            if (@($PathFindings | Where-Object { $_.Check -eq 'SinglePath' }).Count -gt 0) {
                                Write-HvHealthCheck -Area $LocalizedData.Heading -Finding ($LocalizedData.SinglePathFinding -f (& $FindingList 'SinglePath')) -Recommendation $LocalizedData.SinglePathBP
                            }
                        }
                    }

                    if ($ClusterDiskObj.Count -gt 0) {
                        Section -Style Heading3 $LocalizedData.HeadingClusterDisks {
                            $TableParams = @{
                                Name = "$($LocalizedData.TableClusterDisks) - $HvObjectName"
                                List = $false
                                ColumnWidths = 28, 24, 18, 15, 15
                            }
                            if ($Report.ShowTableCaptions) {
                                $TableParams['Caption'] = "- $($TableParams.Name)"
                            }
                            $ClusterDiskObj | Table @TableParams
                            if ($ShowClusterDiskCheck) {
                                Paragraph $LocalizedData.HealthCheck -Bold -Underline
                                BlankLine
                                Write-HvHealthCheck -Area $LocalizedData.Heading -Severity (Get-HvMaxSeverity @($DiskIssues | ForEach-Object { ConvertTo-HvResourceSeverity $_.State })) -Finding ($LocalizedData.ClusterDiskStateFinding -f (($DiskIssues | ForEach-Object { $_.Name }) -join ', ')) -Recommendation $LocalizedData.ClusterDiskStateBP
                            }
                        }
                    }
                }
            }
        } catch {
            Write-PScriboMessage -IsWarning $_.Exception.Message
        }
    }

    end {}
}
