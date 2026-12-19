# Unit tests for the persistence of iSCSI sessions restored from persistent logins. All data is synthetic; no data from real environments.
#
# Run from the repository root: Invoke-Pester -Path .\Tests\Resolve-HvIscsiPersistence.Tests.ps1

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The New-* test helpers only build in-memory test objects')]
param ()

BeforeAll {
    # Helper functions: one file per function in Src\Private (the Get-Abr* section functions need PScribo and are not loaded)
    foreach ($HelperFile in Get-ChildItem -Path (Join-Path $PSScriptRoot '..\AsBuiltReport.Microsoft.HyperV\Src\Private') -Filter '*.ps1' | Where-Object { $_.Name -notlike 'Get-Abr*' }) {
        . $HelperFile.FullName
    }

    function New-TestSession {
        param ([String] $Target = 'iqn.2000-01.com.example:array01', [String] $Persistent = 'False')
        [PSCustomObject]@{ TargetNodeAddress = $Target; IsPersistent = $Persistent; IsConnected = 'True' }
    }
}

Describe 'Resolve-HvIscsiPersistence' {

    It 'marks all sessions of a target as persistent when there are as many persistent logins' {
        $Sessions = @(1..4 | ForEach-Object { New-TestSession })
        $Logins = @(1..4 | ForEach-Object { 'iqn.2000-01.com.example:array01' })
        $Result = @(Resolve-HvIscsiPersistence -Session $Sessions -PersistentTarget $Logins)
        $Result.Count | Should -Be 4
        $Result.IsPersistent | Should -Be @('True', 'True', 'True', 'True')
    }

    It 'compares the target names without case' {
        $Result = @(Resolve-HvIscsiPersistence -Session @(New-TestSession) -PersistentTarget @('IQN.2000-01.COM.EXAMPLE:ARRAY01'))
        $Result.IsPersistent | Should -Be 'True'
    }

    It 'keeps the session value when there are fewer persistent logins than sessions' {
        $Sessions = @((New-TestSession), (New-TestSession -Persistent 'True'))
        $Result = @(Resolve-HvIscsiPersistence -Session $Sessions -PersistentTarget @('iqn.2000-01.com.example:array01'))
        $Result.IsPersistent | Should -Be @('False', 'True')
    }

    It 'does not use the persistent logins of another target' {
        $Result = @(Resolve-HvIscsiPersistence -Session @(New-TestSession) -PersistentTarget @('iqn.2000-01.com.example:array02'))
        $Result.IsPersistent | Should -Be 'False'
    }

    It 'keeps the session value without persistent logins' {
        $Result = @(Resolve-HvIscsiPersistence -Session @(New-TestSession) -PersistentTarget @())
        $Result.IsPersistent | Should -Be 'False'
    }

    It 'does not change the input sessions' {
        $Session = New-TestSession
        $null = Resolve-HvIscsiPersistence -Session @($Session) -PersistentTarget @('iqn.2000-01.com.example:array01')
        $Session.IsPersistent | Should -Be 'False'
    }

    It 'returns nothing without sessions' {
        Resolve-HvIscsiPersistence -Session @() -PersistentTarget @('iqn.2000-01.com.example:array01') | Should -BeNullOrEmpty
    }
}
