function Resolve-HvHostSecurity {
    <#
    .SYNOPSIS
        Evaluates the hypervisor scheduler and the platform security settings of a Hyper-V host.
    .DESCRIPTION
        Pure function without remote calls. Input properties: SchedulerType (event 2 of the hypervisor),
        VbsStatus and SecurityServicesRunning (Win32_DeviceGuard), SecureBoot (UEFISecureBootEnabled, $null
        when the registry value is missing).

        SchedulerKey: ClassicNoSmt (1), Classic (2), Core (3), Root (4), Unknown. Names from the boot configuration
        (Classic, Core, Root) are accepted as well. Without event and boot setting (SchedulerSource Default) the
        Windows default applies: CoreDefault from build 17763 (Windows Server 2019), ClassicDefault before.
        VbsKey: Off (0), Configured (1, enabled but not running), Running (2), Unknown
        ServiceKeys: CredentialGuard, Hvci, SystemGuard, SmmProtection, KernelShadowStack, Hvpt, Service<n>
        SecureBootKey: On, Off, Unknown
        Findings: ClassicScheduler, SecureBootOff

        The classic scheduler is only reported with SMT enabled (type 2). With SMT disabled (type 1) virtual
        processors do not share a core, so the classic scheduler is not a security concern.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [Object] $HostSetting
    )

    $SchedulerKey = switch ([string]$HostSetting.SchedulerType) {
        '1' { 'ClassicNoSmt' }
        { $_ -in '2', 'Classic' } { 'Classic'; break }
        { $_ -in '3', 'Core' } { 'Core'; break }
        { $_ -in '4', 'Root' } { 'Root'; break }
        default { 'Unknown' }
    }
    if ($SchedulerKey -eq 'Unknown' -and [string]$HostSetting.SchedulerSource -eq 'Default' -and [int]$HostSetting.OsBuild -gt 0) {
        $SchedulerKey = $(if ([int]$HostSetting.OsBuild -ge 17763) { 'CoreDefault' } else { 'ClassicDefault' })
    }
    $VbsKey = switch ([string]$HostSetting.VbsStatus) {
        '0' { 'Off' }
        '1' { 'Configured' }
        '2' { 'Running' }
        default { 'Unknown' }
    }
    $ServiceKeys = @(foreach ($Service in @($HostSetting.SecurityServicesRunning | Where-Object { $null -ne $_ })) {
            switch ([string]$Service) {
                '0' { continue }
                '1' { 'CredentialGuard' }
                '2' { 'Hvci' }
                '3' { 'SystemGuard' }
                '4' { 'SmmProtection' }
                '5' { 'KernelShadowStack' }
                '6' { 'Hvpt' }
                default { "Service$Service" }
            }
        })
    $SecureBootKey = switch ([string]$HostSetting.SecureBoot) {
        { $_ -in '1', 'True' } { 'On'; break }
        { $_ -in '0', 'False' } { 'Off'; break }
        default { 'Unknown' }
    }

    $Findings = New-Object -TypeName System.Collections.Generic.List[String]
    if ($SchedulerKey -eq 'Classic') {
        $Findings.Add('ClassicScheduler')
    }
    if ($SecureBootKey -eq 'Off') {
        $Findings.Add('SecureBootOff')
    }

    [PSCustomObject]@{
        SchedulerKey = $SchedulerKey
        VbsKey = $VbsKey
        ServiceKeys = [String[]]$ServiceKeys
        SecureBootKey = $SecureBootKey
        Findings = [String[]]$Findings.ToArray()
    }
}
