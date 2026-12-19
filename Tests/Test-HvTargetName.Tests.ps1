# Unit tests for the validation of report targets. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Test-HvTargetName.Tests.ps1

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }
}

Describe 'Test-HvTargetName' {

    It 'accepts the fully qualified name <Name>' -TestCases @(
        @{ Name = 'cluster01.example.com' }
        @{ Name = 'HV-NODE01.corp.example.com' }
        @{ Name = ' node02.example.local ' }
    ) {
        Test-HvTargetName -Name $Name | Should -BeTrue
    }

    It 'rejects <Name>' -TestCases @(
        @{ Name = 'cluster01' }
        @{ Name = '192.0.2.10' }
        @{ Name = '2001:db8::10' }
        @{ Name = '' }
        @{ Name = '   ' }
    ) {
        Test-HvTargetName -Name $Name | Should -BeFalse
    }

    It 'rejects a missing name' {
        Test-HvTargetName -Name $null | Should -BeFalse
    }
}

Describe 'Invoke-AsBuiltReport.Microsoft.HyperV target validation' {

    It 'validates the target inside the try block of the target loop' {
        # A throw before the try block would stop the whole report, because Core runs the module with -ErrorAction Stop.
        $Path = Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Public\Invoke-AsBuiltReport.Microsoft.HyperV.ps1'
        $Ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $Path).Path, [ref]$null, [ref]$null)
        $Loop = $Ast.Find({ param ($Node) $Node -is [System.Management.Automation.Language.ForEachStatementAst] -and $Node.Variable.VariablePath.UserPath -eq 'System' }, $true)
        $Loop | Should -Not -BeNullOrEmpty
        $Try = $Loop.Body.Find({ param ($Node) $Node -is [System.Management.Automation.Language.TryStatementAst] }, $true)
        $Try | Should -Not -BeNullOrEmpty
        $Check = $Loop.Body.Find({ param ($Node) $Node -is [System.Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -eq 'Test-HvTargetName' }, $true)
        $Check | Should -Not -BeNullOrEmpty
        $Check.Extent.StartOffset | Should -BeGreaterThan $Try.Body.Extent.StartOffset
        $Check.Extent.EndOffset | Should -BeLessThan $Try.Body.Extent.EndOffset
        @($Try.CatchClauses).Count | Should -BeGreaterThan 0
    }
}
