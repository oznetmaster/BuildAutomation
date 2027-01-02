# Copyright (c) 2026 Neil Colvin. MIT License; see LICENSE.
# Validate the public version heading before creating any release package.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][string]$Version
)
$ErrorActionPreference = 'Stop'
if ($Version -cnotmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$') {
    throw 'Expected a three-part public release version, optionally with a prerelease suffix.'
}
$escaped = [regex]::Escape($Version)
$pattern = "^##[ \t]+(?:\[v?$escaped\](?:\([^)]*\))?|v?$escaped)(?=\s|$)"
$headings = @(Get-Content -LiteralPath $Path | Where-Object { $_ -cmatch $pattern })
if ($headings.Count -ne 1) { throw "Expected exactly one changelog heading for release $Version in $Path." }
if ($headings[0] -match '\b(?:unreleased|unpublished)\b|\bin preparation\b|\bpending release\b') {
    throw "Mark changelog release $Version as released before building packages: $($headings[0])"
}
