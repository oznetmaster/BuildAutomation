# Copyright (c) 2026 Neil Colvin. MIT License with Commons Clause; see LICENSE in this directory.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$folder = Join-Path $tempRoot ('driver-release-check-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $folder
try {
    $project = Join-Path $folder 'Test.csproj'
    @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <PackageId>Fixture.Driver</PackageId>
    <IncludeBuildOutput>false</IncludeBuildOutput>
    <SuppressDependenciesWhenPacking>true</SuppressDependenciesWhenPacking>
  </PropertyGroup>
  <ItemGroup>
    <None Include="$(PackageDriverPkgPath)" Pack="true" PackagePath="/" />
    <None Include="$(PackageDriverManifestPath)" Pack="true" PackagePath="/" />
  </ItemGroup>
</Project>
'@ | Set-Content -LiteralPath $project
    $package = Join-Path $folder 'Fixture.pkg'
    $staging = Join-Path $folder 'staging'
    $null = New-Item -ItemType Directory -Path $staging
    '{}' | Set-Content -LiteralPath (Join-Path $staging 'fixture.dat')
    Copy-Item -LiteralPath "$PSScriptRoot/LICENSE" -Destination (Join-Path $folder 'LICENSE')
    Copy-Item -LiteralPath "$PSScriptRoot/LICENSE" -Destination (Join-Path $staging 'THIRD-PARTY-NOTICES.txt')
    [IO.Compression.ZipFile]::CreateFromDirectory($staging, $package)
    & "$PSScriptRoot/Write-ExtensionUiReport.ps1" -Root $folder -PackagePath $package -SchemaPath (Join-Path $folder 'missing.xsd') -ReportPath 'ui-report.json'
    $report = Get-Content -LiteralPath (Join-Path $folder 'ui-report.json') -Raw | ConvertFrom-Json
    if ($report.mode -ne 'report-only' -or $report.status -ne 'unavailable' -or !$report.reason) {
        throw 'An unavailable scanner should still produce an advisory report.'
    }
    & dotnet restore $project
    if ($LASTEXITCODE -ne 0) { throw 'Fixture restore failed.' }
    $output = Join-Path $folder 'nuget-package'
    $fixtureEnvironment = @{
        DRIVER_REPOSITORY = $folder
        DRIVER_PROJECT = $project
        DRIVER_PACKAGE = $package
        DRIVER_VERSION = $null
        DRIVER_INCLUDE_PAYLOAD_SHA256 = $null
        DRIVER_NUGET_ID = 'Fixture.Driver'
        DRIVER_DISPLAY_NAME = 'Fixture driver'
        DRIVER_VENDOR = 'Fixture'
        DRIVER_CATEGORY = 'Extension'
        DRIVER_MANIFEST_NAME = 'crestron-driver-extension-package.json'
        DRIVER_NOTES = $null
        GITHUB_OUTPUT = Join-Path $folder 'outputs.txt'
        RUNNER_TEMP = $folder
    }
    $previous = @{}
    try {
        foreach ($entry in $fixtureEnvironment.GetEnumerator()) {
            $previous[$entry.Key] = [Environment]::GetEnvironmentVariable($entry.Key)
            [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value)
        }
        $component = Split-Path -Parent $PSScriptRoot
        foreach ($version in '1.2.3-beta.1', '1.2.3') {
            $withDigest = $version -eq '1.2.3'
            $env:DRIVER_VERSION = $version
            $env:DRIVER_INCLUDE_PAYLOAD_SHA256 = if ($withDigest) { 'true' }
            & "$component/Invoke-Build.ps1" -Root $component -Recipe DriverPackaging/release.recipe.json -Task pack-driver-nuget
            $expected = Join-Path $output "Fixture.Driver.$version.nupkg"
            if ((Get-Content -LiteralPath $env:GITHUB_OUTPUT -Tail 1) -cne "nupkg_path=$expected") {
                throw 'NuGet wrapper output did not identify the verified artifact.'
            }
            $archive = [IO.Compression.ZipFile]::OpenRead($expected)
            try {
                $reader = [IO.StreamReader]::new($archive.GetEntry('crestron-driver-extension-package.json').Open())
                try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json -AsHashtable }
                finally { $reader.Dispose() }
                if ($manifest.packageId -cne 'Fixture.Driver' -or $manifest.packageVersion -cne $version -or
                    $manifest.payloadFile -cne 'Fixture.pkg' -or $manifest.containsManagedDllPayload -ne $false) {
                    throw 'Unexpected driver wrapper manifest.'
                }
                if ($withDigest) {
                    $hash = (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash.ToLowerInvariant()
                    if ($manifest.payloadSha256 -cne $hash) { throw 'Missing or incorrect opt-in digest.' }
                } elseif ($manifest.Contains('payloadSha256')) {
                    throw 'The default wrapper should omit the payload digest field.'
                }
            }
            finally { $archive.Dispose() }
        }
    }
    finally {
        foreach ($entry in $previous.GetEnumerator()) {
            [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value)
        }
    }
    Write-Output 'Verified advisory-report fallback and the shared NuGet wrapper.'
}
finally {
    $resolved = [IO.Path]::GetFullPath($folder)
    if ([IO.Path]::GetDirectoryName($resolved) -eq [IO.Path]::TrimEndingDirectorySeparator($tempRoot)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
