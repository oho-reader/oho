param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $TestArgs
)

$ErrorActionPreference = 'Stop'
$previousLibrary = $env:JSF_LIBRARY_PATH
Push-Location (Join-Path $PSScriptRoot '..')
try {
    if ($env:OS -eq 'Windows_NT' -and -not $env:JSF_LIBRARY_PATH) {
        $configFile = (Resolve-Path '.dart_tool/package_config.json').Path
        $config = Get-Content -Raw $configFile | ConvertFrom-Json
        $package = $config.packages | Where-Object name -eq 'jsf'
        $root = [Uri]::new([Uri]::new($configFile), $package.rootUri).LocalPath
        $env:JSF_LIBRARY_PATH = Join-Path $root 'windows/jsf.dll'
        if (-not (Test-Path $env:JSF_LIBRARY_PATH)) {
            throw 'jsf.dll missing; run flutter pub get first or set JSF_LIBRARY_PATH.'
        }
    }
    & flutter test @TestArgs
    $result = $LASTEXITCODE
}
finally {
    $env:JSF_LIBRARY_PATH = $previousLibrary
    Pop-Location
}
exit $result
