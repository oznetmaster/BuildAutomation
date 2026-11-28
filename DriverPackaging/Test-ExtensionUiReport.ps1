# Copyright (c) 2026 Neil Colvin. MIT License with Commons Clause; see LICENSE in this directory.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$work = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('extension-ui-' + [guid]::NewGuid().ToString('N')))
try {
    $staging = Join-Path $work.FullName 'staging'
    $assetRoot = Join-Path $staging 'child'
    $ui = New-Item -ItemType Directory -Path (Join-Path $assetRoot 'uidefinitions')
    $sharedTranslations = New-Item -ItemType Directory -Path (Join-Path $staging 'translations')
    $translations = New-Item -ItemType Directory -Path (Join-Path $assetRoot 'translations')
    $schema = Join-Path $work.FullName 'test.xsd'
    @'
<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema">
  <xs:element name="uidefinition"><xs:complexType>
    <xs:sequence><xs:any minOccurs="1" maxOccurs="unbounded" processContents="skip"/></xs:sequence>
  </xs:complexType></xs:element>
</xs:schema>
'@ | Set-Content -LiteralPath $schema -Encoding utf8NoBOM
    @'
<uidefinition>
  <tile navigation="show:main" status="^Status|{known}"/>
  <layouts><layout id="main" isdefaultlayout="#true"><controls>
    <toggle value="{known}" label="^ChildLabel"/>
    <toggle value="{wrongcase}"/>
    <button action="command:launch" navigation="showalert:missing" label="^Missing"/>
  </controls></layout></layouts>
</uidefinition>
'@ | Set-Content -LiteralPath (Join-Path $ui.FullName 'UiDefinition.xml') -Encoding utf8BOM
    '<!DOCTYPE uidefinition><uidefinition/>' | Set-Content -LiteralPath (Join-Path $ui.FullName 'Dtd.xml')
    '<uidefinition/>' | Set-Content -LiteralPath (Join-Path $ui.FullName 'MissingLayout.xml')
    '{"Status":"Ready"}' | Set-Content -LiteralPath (Join-Path $sharedTranslations.FullName 'en-US.json')
    '{"ChildLabel":"Switch"}' | Set-Content -LiteralPath (Join-Path $translations.FullName 'en-US.json')
    $contract = Join-Path $work.FullName 'contract.json'
    '{"child/uidefinitions/UiDefinition.xml":{"properties":["known","wrongCase"],"commands":{"Launch":[],"setKnown":["value"]}}}' |
        Set-Content -LiteralPath $contract
    $package = Join-Path $work.FullName 'fixture.pkg'
    [IO.Compression.ZipFile]::CreateFromDirectory($staging, $package)
    $schemaHash = (Get-FileHash -LiteralPath $schema -Algorithm SHA256).Hash
    foreach ($inputPath in @($staging, $package)) {
        $report = & "$PSScriptRoot/Report-ExtensionUi.ps1" -Path $inputPath -SchemaPath $schema -SchemaSha256 $schemaHash -ContractPath $contract
        if ($report.mode -ne 'report-only' -or $report.definitions.Count -ne 3) { throw 'Unexpected fixture report.' }
        $definition = $report.definitions | Where-Object path -Match 'UiDefinition\.xml$'
        $codes = @($definition.findings.code | Sort-Object)
        $expected = @('MissingSetter', 'MissingTranslationKey', 'UnknownAlert', 'UnknownCommand', 'UnknownProperty', 'Utf8Bom')
        if (!$definition.entityContractChecked -or (Compare-Object $expected $codes)) {
            throw "Unexpected definition findings: $($codes -join ', ')."
        }
        $dtd = $report.definitions | Where-Object path -Match 'Dtd\.xml$'
        if ($dtd.findings.code -ne 'InvalidXml') { throw 'DTD rejection was not reported.' }
        $invalid = $report.definitions | Where-Object path -Match 'MissingLayout\.xml$'
        if ('Schema' -notin $invalid.findings.code -or 'DefaultLayout' -notin $invalid.findings.code) {
            throw 'Schema or default layout error was not reported.'
        }
    }
    Write-Output 'Extension UI report tested against a staging directory and package archive.'
}
finally {
    $fullPath = [IO.Path]::GetFullPath($work.FullName)
    if ([IO.Path]::GetDirectoryName($fullPath) -eq [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar)) {
        Remove-Item -LiteralPath $fullPath -Recurse -Force
    }
}
