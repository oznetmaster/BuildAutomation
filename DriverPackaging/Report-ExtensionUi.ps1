# Copyright (c) 2026 Neil Colvin. MIT License with Commons Clause; see LICENSE in this directory.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]]$Path,
    [Parameter(Mandatory)][string]$SchemaPath,
    [ValidatePattern('^[0-9a-fA-F]{64}$')][string]$SchemaSha256 = '3B0EEF4EAF15A2D1CA000029E7FD109A1D75B228DA697ED0394156B5E1754B77',
    [string]$ContractPath
)

$ErrorActionPreference = 'Stop'
$schemaFile = (Get-Item -LiteralPath $SchemaPath).FullName
if ((Get-FileHash -LiteralPath $schemaFile -Algorithm SHA256).Hash -ne $SchemaSha256) {
    throw "Unexpected extension UI schema hash: $schemaFile"
}

$schemas = [Xml.Schema.XmlSchemaSet]::new()
$schemas.XmlResolver = $null
$xmlSettings = [Xml.XmlReaderSettings]::new()
$xmlSettings.DtdProcessing = 'Prohibit'
$xmlSettings.XmlResolver = $null
$xmlSettings.MaxCharactersInDocument = 4MB
$schemaReader = [Xml.XmlReader]::Create($schemaFile, $xmlSettings)
try { [void]$schemas.Add($null, $schemaReader) }
finally { $schemaReader.Dispose() }
$schemas.Compile()
if ($ContractPath -and $Path.Count -ne 1) { throw 'Select one package or staging directory when providing an entity contract.' }
$contracts = if ($ContractPath) { Get-Content -LiteralPath $ContractPath -Raw | ConvertFrom-Json -AsHashtable } else { @{} }

$writableValueControls = @('checkbox', 'toggle', 'toggleslider', 'segmentedslider', 'selectorbutton', 'textentry')
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Read-UiAsset([IO.Stream]$Stream) {
    # Bound decompressed reads and retain the byte-level encoding check.
    $memory = [IO.MemoryStream]::new()
    try {
        $buffer = [byte[]]::new(16384)
        while (($count = $Stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            if ($memory.Length + $count -gt 4MB) { throw 'Extension UI asset exceeds 4 MiB.' }
            $memory.Write($buffer, 0, $count)
        }
        $bytes = $memory.ToArray()
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
        $offset = if ($hasBom) { 3 } else { 0 }
        [pscustomobject]@{ Text = $utf8.GetString($bytes, $offset, $bytes.Length - $offset); HasBom = $hasBom }
    }
    finally { $memory.Dispose() }
}

function Test-UiAssetName([string]$Name) {
    $Name -match '(?i)(^|/)(uidefinitions/[^/]+\.xml|translations/[^/]+\.json)$'
}

function Read-UiAssets($Item) {
    $assets = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($Item.PSIsContainer) {
        foreach ($file in Get-ChildItem -LiteralPath $Item.FullName -File -Recurse) {
            $name = [IO.Path]::GetRelativePath($Item.FullName, $file.FullName).Replace('\', '/')
            if (!(Test-UiAssetName $name)) { continue }
            $stream = [IO.File]::OpenRead($file.FullName)
            try { Add-UiAsset $assets $name $stream }
            finally { $stream.Dispose() }
        }
    }
    elseif ($Item.Extension -eq '.pkg') {
        $archive = [IO.Compression.ZipFile]::OpenRead($Item.FullName)
        try {
            foreach ($entry in $archive.Entries) {
                $name = $entry.FullName.Replace('\', '/')
                if (!(Test-UiAssetName $name)) { continue }
                $stream = $entry.Open()
                try { Add-UiAsset $assets $name $stream }
                finally { $stream.Dispose() }
            }
        }
        finally { $archive.Dispose() }
    }
    else { throw "Expected a .pkg or package staging directory: $($Item.FullName)" }
    return ,$assets
}

function Add-UiAsset($Assets, [string]$Name, [IO.Stream]$Stream) {
    if ($Assets.ContainsKey($Name)) {
        $Assets[$Name] = @{ Error = 'Duplicate asset path.' }
        return
    }
    try { $Assets.Add($Name, (Read-UiAsset $Stream)) }
    catch { $Assets.Add($Name, @{ Error = $_.Exception.GetBaseException().Message }) }
}

function New-Finding([string]$Code, [string]$Message, $Node, [string]$Severity = 'Warning') {
    [pscustomobject]@{ severity = $Severity; code = $Code; line = if ($Node) { ([Xml.IXmlLineInfo]$Node).LineNumber } else { $null }; message = $Message }
}

function Test-TranslationFiles($Assets, [string]$Prefix, $Keys) {
    if (!$Keys.Count) { return }
    $localized = @{}
    $directories = @('')
    $parts = $Prefix.TrimEnd('/').Split('/', [StringSplitOptions]::RemoveEmptyEntries)
    for ($i = 1; $i -le $parts.Length; $i++) { $directories += ($parts[0..($i - 1)] -join '/') + '/' }
    foreach ($directory in $directories) {
        $translations = @($Assets.Keys | Where-Object { $_ -match "(?i)^$([regex]::Escape($directory))translations/[^/]+\.json$" } | Sort-Object)
        foreach ($name in $translations) {
            try {
                $asset = $Assets[$name]
                if ($asset.Error) { throw $asset.Error }
                $labels = ConvertFrom-Json -InputObject $asset.Text -AsHashtable
                if ($labels -isnot [Collections.IDictionary]) { throw 'Expected a JSON object.' }
                $locale = [IO.Path]::GetFileNameWithoutExtension($name)
                if (!$localized.ContainsKey($locale)) {
                    $localized[$locale] = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
                }
                foreach ($key in $labels.Keys) { $localized[$locale][$key] = $labels[$key] }
            }
            catch { New-Finding 'InvalidTranslations' "${name}: $($_.Exception.GetBaseException().Message)" }
        }
    }
    if (!$localized.Count) {
        New-Finding 'MissingTranslations' "No translations found for the UI asset. Referenced keys: $(@($Keys | Sort-Object) -join ', ')."
    }
    foreach ($locale in $localized.Keys | Sort-Object) {
        $labels = $localized[$locale]
        foreach ($key in $Keys | Sort-Object) {
            if (!$labels.ContainsKey($key) -or $labels[$key] -isnot [string] -or !$labels[$key].Length) {
                New-Finding 'MissingTranslationKey' "'$key' is missing or empty in the effective '$locale' translations."
            }
        }
    }
}

function Test-Definition([string]$Name, $Assets, $Contract) {
    $asset = $Assets[$Name]
    if ($asset.Error) { New-Finding 'UnreadableUi' $asset.Error; return }
    if ($asset.HasBom) { New-Finding 'Utf8Bom' 'UI definitions should use UTF-8 without a BOM.' }
    $textReader = [IO.StringReader]::new($asset.Text)
    $xmlReader = [Xml.XmlReader]::Create($textReader, $xmlSettings)
    try { $document = [Xml.Linq.XDocument]::Load($xmlReader, [Xml.Linq.LoadOptions]::SetLineInfo) }
    catch { New-Finding 'InvalidXml' $_.Exception.GetBaseException().Message; return }
    finally { $xmlReader.Dispose(); $textReader.Dispose() }

    $schemaFindings = [Collections.Generic.List[object]]::new()
    $onValidation = [Xml.Schema.ValidationEventHandler]{
        param($sender, $validation)
        $schemaFindings.Add((New-Finding 'Schema' $validation.Message $sender))
    }
    [Xml.Schema.Extensions]::Validate($document, $schemas, $onValidation)
    $schemaFindings
    if (!$document.Root -or $document.Root.Name.ToString() -cne 'uidefinition') { return }

    $layoutRoot = $document.Root.Element('layouts')
    $layouts = @(if ($layoutRoot) { $layoutRoot.Elements('layout') })
    $alerts = $document.Root.Element('alerts')
    $layoutIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $alertIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($layout in $layouts) { [void]$layoutIds.Add([string]$layout.Attribute('id').Value) }
    if ($alerts) { foreach ($alert in $alerts.Elements()) { [void]$alertIds.Add([string]$alert.Attribute('id').Value) } }
    $defaults = @($layouts | Where-Object { $_.Attribute('isdefaultlayout').Value -ceq '#true' })
    if ($defaults.Count -ne 1) { New-Finding 'DefaultLayout' "Expected one default layout, found $($defaults.Count)." }
    foreach ($layout in $defaults) {
        if ($layout.Attribute('inputparameters')) { New-Finding 'DefaultLayoutInputs' 'A default layout cannot accept input parameters.' $layout }
    }

    $properties = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $commands = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    if ($null -ne $Contract) {
        foreach ($id in $Contract.properties) { [void]$properties.Add($id) }
        foreach ($id in $Contract.commands.Keys) { $commands.Add($id, $Contract.commands[$id]) }
    }
    else { New-Finding 'EntityContractNotProvided' 'Property, command, and setter resolution requires the SDK entity contract for this UI.' $null 'Info' }

    $keys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($element in $document.Root.DescendantsAndSelf()) {
        foreach ($attr in $element.Attributes()) {
            $value = $attr.Value
            if ($value -cmatch '^\^([^|]+)') { [void]$keys.Add($Matches[1]) }
            if ($value -cmatch '^show:(.+)$' -and !$layoutIds.Contains($Matches[1])) {
                New-Finding 'UnknownLayout' "Unknown layout '$($Matches[1])'." $attr
            }
            if ($value -cmatch '^showalert:(.+)$' -and !$alertIds.Contains($Matches[1])) {
                New-Finding 'UnknownAlert' "Unknown alert '$($Matches[1])'." $attr
            }
            if ($null -eq $Contract) { continue }
            foreach ($binding in [regex]::Matches($value, '\{([A-Za-z][A-Za-z0-9_]*)(?:\.[^{}]+)?\}')) {
                $property = $binding.Groups[1].Value
                if (!$properties.Contains($property)) { New-Finding 'UnknownProperty' "Unexposed extension property '$property'." $attr }
            }
            if ($value -cmatch '^command:(.+)$' -and !$commands.ContainsKey($Matches[1])) {
                New-Finding 'UnknownCommand' "Unknown command '$($Matches[1])'." $attr
            }
            if ($attr.Name.LocalName -ne 'value' -or $element.Name.LocalName -notin $writableValueControls) { continue }
            if ($value -cmatch '^\{([A-Za-z][A-Za-z0-9_]*)\}$') {
                $property = $Matches[1]
                $setter = 'set' + $property.Substring(0, 1).ToUpperInvariant() + $property.Substring(1)
                if (!$commands.ContainsKey($setter) -or ($commands[$setter] -join ',') -cne 'value') {
                    New-Finding 'MissingSetter' "Expected '$setter(value)' for '$property'." $attr
                }
            }
        }
    }

    $prefix = [regex]::Replace($Name, '(?i)uidefinitions/[^/]+\.xml$', '')
    Test-TranslationFiles $Assets $prefix $keys
}

foreach ($selected in $Path) {
    $item = Get-Item -LiteralPath $selected
    $assets = Read-UiAssets $item
    $definitions = @(foreach ($name in ($assets.Keys | Sort-Object)) {
        if ($name -notmatch '(?i)(^|/)uidefinitions/[^/]+\.xml$') { continue }
        $contract = $contracts[$name]
        [pscustomobject]@{
            path = $name
            entityContractChecked = $null -ne $contract
            findings = @(Test-Definition $name $assets $contract)
        }
    })
    [pscustomobject]@{
        input = $item.FullName
        packageSha256 = if (!$item.PSIsContainer) { (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash }
        mode = 'report-only'
        schemaSha256 = $SchemaSha256.ToUpperInvariant()
        definitions = $definitions
    }
}
