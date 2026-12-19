# Copyright (c) 2026 Neil Colvin. MIT License with Commons Clause; see LICENSE in this directory.
[CmdletBinding()]
param(
    [string]$Root = $env:DRIVER_REPOSITORY,
    [string]$Project = $env:DRIVER_PROJECT,
    [string]$PackagePath = $env:DRIVER_PACKAGE,
    [string]$Version = $env:DRIVER_VERSION,
    [string]$PackageId = $env:DRIVER_NUGET_ID,
    [string]$DisplayName = $env:DRIVER_DISPLAY_NAME,
    [string]$Vendor = $env:DRIVER_VENDOR,
    [string]$Category = $env:DRIVER_CATEGORY,
    [string]$ReleaseNotes = $env:DRIVER_NOTES,
    [string]$ManifestName = $env:DRIVER_MANIFEST_NAME,
    [switch]$IncludePayloadSha256 = ($env:DRIVER_INCLUDE_PAYLOAD_SHA256 -eq 'true'),
    [string]$OutputDirectory = (Join-Path $env:RUNNER_TEMP 'nuget-package')
)

$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$') { throw "Invalid driver release version: $Version" }
if ($PackageId -notmatch '^[a-zA-Z0-9]+[a-zA-Z0-9_.-]*$') { throw "Invalid NuGet package ID: $PackageId" }
if (!$ManifestName) { $ManifestName = 'crestron-driver-package.json' }
if ($ManifestName -notmatch '^[a-zA-Z0-9-]+\.json$') { throw "Invalid wrapper manifest filename: $ManifestName" }
$projectFile = Get-Item -LiteralPath ([IO.Path]::GetFullPath($Project, $Root))
$driver = Get-Item -LiteralPath ([IO.Path]::GetFullPath($PackagePath, $Root))
if ($driver.PSIsContainer -or $driver.Extension -ne '.pkg') { throw "Expected a driver .pkg: $PackagePath" }
$guard = Join-Path $PSScriptRoot '../PublicDriverPackaging/Assert-PublicDriverArtifacts.ps1'
$driverLicense = Join-Path $Root 'LICENSE'
& $guard -Path $driver.FullName -DriverLicensePath $driverLicense
$output = [IO.Path]::GetFullPath($OutputDirectory, $Root)
$null = [IO.Directory]::CreateDirectory($output)
$manifest = Join-Path ([IO.Path]::GetDirectoryName($output)) $ManifestName
$expected = Join-Path $output "$PackageId.$Version.nupkg"
if (Test-Path -LiteralPath $expected) { throw "NuGet staging already contains $expected." }

$manifestContent = @{
    standardVersion = '1.0'
    packageType = 'CrestronHomeDriver'
    driverPlatform = 'Crestron Home'
    payloadType = 'pkg'
    payloadFile = $driver.Name
    containsManagedDllPayload = $false
    packageId = $PackageId
    packageVersion = $Version
    displayName = $DisplayName
    vendor = $Vendor
    driverCategory = $Category
}
$expectedHash = (Get-FileHash -LiteralPath $driver.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
if ($IncludePayloadSha256) { $manifestContent.payloadSha256 = $expectedHash }
$manifestContent | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifest -Encoding utf8NoBOM

$packArguments = @('pack', $projectFile.FullName, '-c', 'Release', '--no-build', '--output', $output,
    "-p:PackageVersion=$Version", "-p:PackageDriverPkgPath=$($driver.FullName)", "-p:PackageDriverManifestPath=$manifest")
if ($ReleaseNotes) {
    $notesFile = Get-Item -LiteralPath ([IO.Path]::GetFullPath($ReleaseNotes, $Root))
    $packArguments += "-p:PackageReleaseNotesFile=$($notesFile.FullName)"
}
Push-Location -LiteralPath $Root
try {
    & dotnet @packArguments
    if ($LASTEXITCODE -ne 0) { throw 'Driver NuGet pack failed.' }
}
finally { Pop-Location }

$archive = [IO.Compression.ZipFile]::OpenRead($expected)
try {
    $payloads = @($archive.Entries | Where-Object FullName -CEQ $driver.Name)
    if ($payloads.Count -ne 1) { throw "Expected exactly one $($driver.Name) at the root of $expected." }
    $stream = $payloads[0].Open()
    try { $payloadHash = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
    finally { $stream.Dispose() }
    if ($payloadHash -ne $expectedHash) {
        throw "NuGet wrapper payload differs from $($driver.Name)."
    }
    $manifestEntry = $archive.GetEntry($ManifestName)
    if (!$manifestEntry) { throw "Missing $ManifestName in $expected." }
    if ($IncludePayloadSha256) {
        $reader = [IO.StreamReader]::new($manifestEntry.Open())
        try { $archivedManifest = $reader.ReadToEnd() | ConvertFrom-Json }
        finally { $reader.Dispose() }
        if ($archivedManifest.payloadSha256 -cne $expectedHash) { throw "Incorrect payloadSha256 in $ManifestName." }
    }
}
finally { $archive.Dispose() }

& $guard -Path $expected -DriverLicensePath $driverLicense
if ($env:GITHUB_OUTPUT) { "nupkg_path=$expected" | Add-Content -LiteralPath $env:GITHUB_OUTPUT -Encoding utf8NoBOM }
Write-Host "Verified driver NuGet payload: $expected"
