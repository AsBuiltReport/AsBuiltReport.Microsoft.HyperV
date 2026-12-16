function Resolve-HvCauState {
    <#
    .SYNOPSIS
        Evaluates the Cluster-Aware Updating configuration.
    .DESCRIPTION
        Pure function without remote calls. RoleParameter is the list of name/value pairs returned by
        Get-CauClusterRole (or a hashtable); LastRunResult is the result of the most recent updating run.

        Findings: NoSelfUpdatingRole, SelfUpdatingRoleOffline, LastRunNotSucceeded
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [AllowNull()]
        [Object] $RoleParameter,

        [AllowNull()]
        [AllowEmptyString()]
        [String] $LastRunResult
    )

    $Settings = [ordered]@{}
    if ($RoleParameter -is [System.Collections.IDictionary]) {
        foreach ($Key in $RoleParameter.Keys) {
            $Settings[[string]$Key] = $RoleParameter[$Key]
        }
    } else {
        foreach ($Item in @($RoleParameter | Where-Object { $_ })) {
            if ($Item.PSObject.Properties['Name']) {
                $Settings[[string]$Item.Name] = $Item.Value
            }
        }
    }

    $HasRole = ($Settings.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$Settings['ResourceGroupName']))
    $RoleOnline = ($HasRole -and [string]$Settings['Status'] -eq 'Online')

    $Findings = New-Object -TypeName System.Collections.Generic.List[String]
    if (-not $HasRole) {
        $Findings.Add('NoSelfUpdatingRole')
    } elseif (-not $RoleOnline) {
        $Findings.Add('SelfUpdatingRoleOffline')
    }
    if (-not [string]::IsNullOrWhiteSpace($LastRunResult) -and $LastRunResult -ne 'Succeeded') {
        $Findings.Add('LastRunNotSucceeded')
    }

    [PSCustomObject]@{
        HasSelfUpdatingRole = $HasRole
        SelfUpdatingRoleOnline = $RoleOnline
        Settings = $Settings
        Findings = [String[]]$Findings.ToArray()
    }
}
