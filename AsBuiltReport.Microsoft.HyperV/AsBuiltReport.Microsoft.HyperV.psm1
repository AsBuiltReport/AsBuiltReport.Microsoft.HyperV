# Dot source the public and private function files.
# Exports are controlled by FunctionsToExport in the module manifest, so no Export-ModuleMember call is needed.
foreach ($Folder in @('Public', 'Private')) {
    $FolderPath = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'Src') -ChildPath $Folder
    if (Test-Path -Path $FolderPath) {
        foreach ($File in @(Get-ChildItem -Path $FolderPath -Filter '*.ps1' -Recurse)) {
            try {
                . $File.FullName
            } catch {
                Write-Warning "Failed to import function $($File.FullName): $_"
            }
        }
    }
}
