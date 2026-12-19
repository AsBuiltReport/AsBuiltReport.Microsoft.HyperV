<#
.SYNOPSIS
    Invoke Pester tests for AsBuiltReport.Microsoft.HyperV module

.DESCRIPTION
    This script runs Pester tests with optional code coverage analysis.
    It's designed to work with CI/CD pipelines and local development.

.PARAMETER CodeCoverage
    Enable code coverage analysis

.PARAMETER OutputFormat
    Specify the output format for test results (Console, NUnitXml, JUnitXml)

.EXAMPLE
    .\Invoke-Tests.ps1

.EXAMPLE
    .\Invoke-Tests.ps1 -CodeCoverage -OutputFormat NUnitXml
#>

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console test runner that writes coloured status output')]
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [switch]$CodeCoverage,

    [Parameter(Mandatory = $false)]
    [ValidateSet('Console', 'NUnitXml', 'JUnitXml')]
    [string]$OutputFormat = 'Console'
)

# Ensure we're in the Tests directory
$TestsPath = $PSScriptRoot
if (-not (Test-Path $TestsPath)) {
    Write-Error "Tests directory not found at: $TestsPath"
    exit 1
}

# Get the module root directory
$ModuleRoot = Split-Path -Path $TestsPath -Parent
$ModuleName = 'AsBuiltReport.Microsoft.HyperV'
$ModulePath = Join-Path -Path $ModuleRoot -ChildPath $ModuleName

Write-Host "Module Root: $ModuleRoot" -ForegroundColor Cyan
Write-Host "Module Path: $ModulePath" -ForegroundColor Cyan
Write-Host "Tests Path: $TestsPath" -ForegroundColor Cyan

# Check PowerShell version
$PSVersion = $PSVersionTable.PSVersion
Write-Host "PowerShell Version: $PSVersion" -ForegroundColor Cyan

# The module supports Windows PowerShell 5.1 and PowerShell 7; run the tests in both before a release.
if ($PSVersion.Major -lt 5 -or ($PSVersion.Major -eq 5 -and $PSVersion.Minor -lt 1)) {
    Write-Warning "Windows PowerShell 5.1 or PowerShell 7 is required"
}

# Install required modules
Write-Host "`nInstalling required modules..." -ForegroundColor Yellow

# Pester stays on 5.x: Pester 6 changes defaults the tests rely on.
# AsBuiltReport.Core must match RequiredModules in the module manifest.
$RequiredModules = @(
    @{ Name = 'Pester'; MinimumVersion = '5.0.0'; MaximumVersion = '5.99.99' }
    @{ Name = 'PScribo'; MinimumVersion = '0.11.1' }
    @{ Name = 'PSScriptAnalyzer'; MinimumVersion = '1.0.0' }
    @{ Name = 'AsBuiltReport.Core'; MinimumVersion = '1.6.5' }
)

# On Windows, Install-Module -Scope CurrentUser writes to this folder. Windows PowerShell 5.1 leaves it off
# PSModulePath when a user-level PSModulePath environment variable is set, so add it for this test run if missing.
$UserModuleFolder = Join-Path -Path ([Environment]::GetFolderPath('MyDocuments')) -ChildPath $(if ($PSVersion.Major -ge 6) { 'PowerShell\Modules' } else { 'WindowsPowerShell\Modules' })
$ModulePaths = @($env:PSModulePath -split [IO.Path]::PathSeparator | ForEach-Object { $_.TrimEnd('\', '/') })
$OnWindows = $PSVersion.Major -lt 6 -or $IsWindows
if ($OnWindows -and $ModulePaths -notcontains $UserModuleFolder.TrimEnd('\', '/')) {
    Write-Host "Adding $UserModuleFolder to PSModulePath for this test run" -ForegroundColor Yellow
    $env:PSModulePath = $UserModuleFolder + [IO.Path]::PathSeparator + $env:PSModulePath
    $ModulePaths = @($UserModuleFolder.TrimEnd('\', '/')) + $ModulePaths
}

# Get-Module -ListAvailable also finds a module nested deeper in a PSModulePath folder, such as the module folder
# inside a git clone, which Import-Module cannot load by name. Only count a module that Import-Module can load:
# one whose folder is <PSModulePath folder>\<Name> or <PSModulePath folder>\<Name>\<Version>.
function Get-ImportableModule {
    param ($Module)
    Get-Module -Name $Module.Name -ListAvailable |
        Where-Object {
            $ModuleBase = $_.ModuleBase.TrimEnd('\', '/')
            $NameFolder = if ((Split-Path -Path $ModuleBase -Leaf) -eq "$($_.Version)") { Split-Path -Path $ModuleBase -Parent } else { $ModuleBase }
            (Split-Path -Path $NameFolder -Leaf) -eq $Module.Name -and $ModulePaths -contains (Split-Path -Path $NameFolder -Parent)
        } |
        Where-Object { $_.Version -ge [Version]$Module.MinimumVersion -and (-not $Module.MaximumVersion -or $_.Version -le [Version]$Module.MaximumVersion) } |
        Sort-Object -Property Version -Descending |
        Select-Object -First 1
}

foreach ($Module in $RequiredModules) {
    $InstalledModule = Get-ImportableModule -Module $Module

    if (-not $InstalledModule) {
        # Resolve an exact version first: older PowerShellGet releases do not reliably install a version range.
        $Available = Find-Module -Name $Module.Name -Repository PSGallery -AllVersions -ErrorAction SilentlyContinue |
            Where-Object { [Version]$_.Version -ge [Version]$Module.MinimumVersion -and (-not $Module.MaximumVersion -or [Version]$_.Version -le [Version]$Module.MaximumVersion) } |
            Sort-Object -Property { [Version]$_.Version } -Descending |
            Select-Object -First 1
        if (-not $Available) {
            Write-Error "No version of $($Module.Name) between $($Module.MinimumVersion) and $(if ($Module.MaximumVersion) { $Module.MaximumVersion } else { 'latest' }) was found in the PowerShell Gallery"
            exit 1
        }

        Write-Host "Installing $($Module.Name) $($Available.Version)..." -ForegroundColor Yellow
        $InstallParams = @{
            Name = $Module.Name
            RequiredVersion = $Available.Version
            Repository = 'PSGallery'
            Force = $true
            AllowClobber = $true
            Scope = 'CurrentUser'
            ErrorAction = 'Stop'
        }
        if ($Module.Name -eq 'Pester') {
            # Windows ships Pester 3.4 signed by a different publisher.
            $InstallParams['SkipPublisherCheck'] = $true
        }
        try {
            Install-Module @InstallParams
        } catch {
            Write-Error "Failed to install $($Module.Name) $($Available.Version): $_"
            exit 1
        }

        # Confirm this PowerShell can now see the installed version
        $InstalledModule = Get-ImportableModule -Module $Module
        if (-not $InstalledModule) {
            Write-Error "$($Module.Name) $($Available.Version) was installed but is not in any folder on PSModulePath: $env:PSModulePath"
            exit 1
        }
    } else {
        Write-Host "$($Module.Name) version $($InstalledModule.Version) is already installed at $($InstalledModule.ModuleBase)" -ForegroundColor Green
    }
}

# Import Pester 5
try {
    Import-Module Pester -MinimumVersion 5.0.0 -MaximumVersion 5.99.99 -Force -ErrorAction Stop
} catch {
    Write-Error "Unable to load Pester 5: $_"
    exit 1
}

# Configure Pester
$PesterConfiguration = New-PesterConfiguration

# Run settings
$PesterConfiguration.Run.Path = $TestsPath
$PesterConfiguration.Run.Exit = $false
$PesterConfiguration.Run.PassThru = $true

# Output settings
$PesterConfiguration.Output.Verbosity = 'Detailed'

# TestResult settings
if ($OutputFormat -ne 'Console') {
    $PesterConfiguration.TestResult.Enabled = $true
    $ResultFile = Join-Path -Path $TestsPath -ChildPath 'testResults.xml'
    $PesterConfiguration.TestResult.OutputPath = $ResultFile

    if ($OutputFormat -eq 'NUnitXml') {
        $PesterConfiguration.TestResult.OutputFormat = 'NUnitXml'
    } elseif ($OutputFormat -eq 'JUnitXml') {
        $PesterConfiguration.TestResult.OutputFormat = 'JUnitXml'
    }

    Write-Host "Test results will be saved to: $ResultFile" -ForegroundColor Cyan
}

# Code Coverage settings
if ($CodeCoverage) {
    Write-Host "`nEnabling code coverage analysis..." -ForegroundColor Yellow

    $PesterConfiguration.CodeCoverage.Enabled = $true
    $PesterConfiguration.CodeCoverage.OutputFormat = 'JaCoCo'
    $CoverageFile = Join-Path -Path $TestsPath -ChildPath 'coverage.xml'
    $PesterConfiguration.CodeCoverage.OutputPath = $CoverageFile

    # Include all PowerShell files in the module
    $CoverageFiles = @(
        "$ModulePath\*.psm1"
        "$ModulePath\Src\Public\*.ps1"
        "$ModulePath\Src\Private\*.ps1"
    )

    $PesterConfiguration.CodeCoverage.Path = $CoverageFiles

    Write-Host "Code coverage will be saved to: $CoverageFile" -ForegroundColor Cyan
    Write-Host "Coverage files included:" -ForegroundColor Cyan
    foreach ($File in $CoverageFiles) {
        Write-Host "  - $File" -ForegroundColor Gray
    }
}

# Run Pester tests
Write-Host "`nRunning Pester tests..." -ForegroundColor Yellow
Write-Host "======================================" -ForegroundColor Cyan

$TestResults = Invoke-Pester -Configuration $PesterConfiguration
if (-not $TestResults) {
    Write-Error 'Pester returned no results'
    exit 1
}

# Display results
Write-Host "`n======================================" -ForegroundColor Cyan
Write-Host "Test Results Summary" -ForegroundColor Yellow
Write-Host "======================================" -ForegroundColor Cyan
Write-Host "Total Tests: $($TestResults.TotalCount)" -ForegroundColor White
Write-Host "Passed: $($TestResults.PassedCount)" -ForegroundColor Green
Write-Host "Failed: $($TestResults.FailedCount)" -ForegroundColor $(if ($TestResults.FailedCount -gt 0) { 'Red' } else { 'Green' })
Write-Host "Skipped: $($TestResults.SkippedCount)" -ForegroundColor Yellow
Write-Host "Failed Containers: $($TestResults.FailedContainersCount)" -ForegroundColor $(if ($TestResults.FailedContainersCount -gt 0) { 'Red' } else { 'Green' })
Write-Host "Duration: $($TestResults.Duration)" -ForegroundColor White

# Display failed tests
if ($TestResults.FailedCount -gt 0) {
    Write-Host "`nFailed Tests:" -ForegroundColor Red
    foreach ($FailedTest in $TestResults.Failed) {
        Write-Host "  - $($FailedTest.Name)" -ForegroundColor Red
        Write-Host "    $($FailedTest.ErrorRecord)" -ForegroundColor Gray
    }
}

# A test file that fails during discovery or setup counts as a failed container, not as a failed test
if ($TestResults.FailedContainersCount -gt 0) {
    Write-Host "`nFailed Containers:" -ForegroundColor Red
    foreach ($FailedContainer in $TestResults.FailedContainers) {
        Write-Host "  - $($FailedContainer.Item)" -ForegroundColor Red
        foreach ($ContainerError in @($FailedContainer.ErrorRecord)) {
            Write-Host "    $ContainerError" -ForegroundColor Gray
        }
    }
}

# Display code coverage summary
if ($CodeCoverage -and $TestResults.CodeCoverage) {
    Write-Host "`n======================================" -ForegroundColor Cyan
    Write-Host "Code Coverage Summary" -ForegroundColor Yellow
    Write-Host "======================================" -ForegroundColor Cyan

    # Pester 5 property names (Pester 4 used NumberOfCommandsAnalyzed and similar)
    $Coverage = $TestResults.CodeCoverage
    $Analyzed = [int]$Coverage.CommandsAnalyzedCount
    $Executed = [int]$Coverage.CommandsExecutedCount
    $CoveragePercent = if ($Analyzed -gt 0) { [math]::Round($Executed / $Analyzed * 100, 2) } else { 0 }

    Write-Host "Commands Analyzed: $Analyzed" -ForegroundColor White
    Write-Host "Commands Executed: $Executed" -ForegroundColor White
    Write-Host "Commands Missed: $($Coverage.CommandsMissedCount)" -ForegroundColor White
    Write-Host "Coverage: $CoveragePercent%" -ForegroundColor $(if ($CoveragePercent -ge 80) { 'Green' } elseif ($CoveragePercent -ge 60) { 'Yellow' } else { 'Red' })
}

Write-Host "`n======================================" -ForegroundColor Cyan

# Exit with appropriate code; Result also covers failed blocks that are neither failed tests nor failed containers
if ($TestResults.Result -ne 'Passed' -or $TestResults.FailedCount -gt 0 -or $TestResults.FailedContainersCount -gt 0) {
    Write-Host "Tests FAILED" -ForegroundColor Red
    exit 1
} else {
    Write-Host "All tests PASSED" -ForegroundColor Green
    exit 0
}
