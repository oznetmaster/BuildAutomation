# Copyright (c) 2026 Neil Colvin. MIT License with Commons Clause; see LICENSE in this directory.
[CmdletBinding()]
param(
    [string]$Root = $env:DRIVER_REPOSITORY,
    [string]$PackagePath = $env:DRIVER_PACKAGE,
    [string]$ReportPath = $env:DRIVER_UI_REPORT,
    [string]$SchemaPath
)

$ErrorActionPreference = 'Stop'
$schemaUri = 'https://prd-use-rad-assets.azurewebsites.net/ExtensionsSchemaDefinition.xsd'
$downloaded = $null
try {
    if (!$SchemaPath) {
        $downloaded = Join-Path ([IO.Path]::GetTempPath()) ("crestron-extension-" + [guid]::NewGuid().ToString('N') + '.xsd')
        Invoke-WebRequest -Uri $schemaUri -OutFile $downloaded -TimeoutSec 25
        $SchemaPath = $downloaded
    }
    $package = [IO.Path]::GetFullPath($PackagePath, $Root)
    $detail = & "$PSScriptRoot/Report-ExtensionUi.ps1" -Path $package -SchemaPath $SchemaPath
    if ($detail.definitions.Count -eq 0) { throw 'No extension UI definitions found in the selected package.' }
    $report = [ordered]@{ mode = 'report-only'; status = 'inspected'; result = $detail }
}
catch {
    $message = $_.Exception.GetBaseException().Message
    Write-Warning "Extension UI report unavailable: $message"
    $report = [ordered]@{ mode = 'report-only'; status = 'unavailable'; package = $PackagePath; reason = $message }
}
finally {
    if ($downloaded -and (Test-Path -LiteralPath $downloaded)) { Remove-Item -LiteralPath $downloaded -Force }
}

$output = [IO.Path]::GetFullPath($ReportPath, $Root)
$null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($output))
$report | ConvertTo-Json -Depth 9 | Set-Content -LiteralPath $output -Encoding utf8NoBOM
if ($report.status -eq 'inspected') {
    $warnings = @($report.result.definitions.findings | Where-Object severity -eq 'Warning')
    Write-Host "$($report.result.definitions.Count) extension UI definitions inspected, $($warnings.Count) warnings. See the extension UI report artifact."
}
