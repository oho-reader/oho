param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $TestArgs
)

$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
try {
    & flutter test @TestArgs
    $result = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $result
