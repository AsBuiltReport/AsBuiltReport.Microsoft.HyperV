function Invoke-HvNodeCommand {
    <#
    .SYNOPSIS
        Runs a read-only script block on every node session of the current target.
    .DESCRIPTION
        Uses the sessions from the discovery ($HvNodeSessions) and adds the property NodeName (node name as
        in the discovery) to every returned object. A node that fails is reported as warning with
        FailureMessage ({0} = node FQDN, {1} = error) and does not stop the section.
    .NOTES
        Version:        0.1.0
        Author:         Silas Süßmilch
        Github:         ex0th
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ScriptBlock] $ScriptBlock,

        [Object[]] $ArgumentList,

        [Parameter(Mandatory)]
        [String] $FailureMessage
    )

    foreach ($Fqdn in @($HvNodeSessions.Keys)) {
        $CommandParams = @{
            Session = $HvNodeSessions[$Fqdn]
            ScriptBlock = $ScriptBlock
            ErrorAction = 'Stop'
        }
        if ($PSBoundParameters.ContainsKey('ArgumentList')) {
            $CommandParams['ArgumentList'] = $ArgumentList
        }
        try {
            $Result = Invoke-Command @CommandParams
            $NodeName = Get-HvNodeName -Fqdn $Fqdn
            foreach ($Item in @($Result | Where-Object { $_ })) {
                $Item | Add-Member -MemberType NoteProperty -Name 'NodeName' -Value $NodeName -Force
                $Item
            }
        } catch {
            Write-PScriboMessage -IsWarning ($FailureMessage -f $Fqdn, $_.Exception.Message)
        }
    }
}
