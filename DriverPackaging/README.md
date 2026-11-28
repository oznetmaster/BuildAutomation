# Shared modern driver packaging

Canonical copies of the identical modern ILRepack and Cecil patch workflows used by Easee, RainPoint, Tesla and the processor SDK. The scripts keep their existing parameters, merge-input order, resource/anonymous-type isolation, indexer repair, manifest ownership and NUnit metadata corrections. Inputs and SDK/tool locations remain explicit caller arguments.

Local forwarding entry points preserve MSBuild callers; copies record source commit and hashes in `build/driver-packaging.json`. The shared merger includes the SDK's explicit resolver for enum-valued attributes in other merge inputs, independent of the caller's directory, and disposes the resolver after writing. The Windows cross-assembly fixture tests this case; native metadata fixtures run on Windows, Linux and macOS. Other merge and patch algorithms remain unchanged. Legacy families require separate migration tests and are not replaced merely because their filenames match.

These are build-only tools. They never deploy, publish, operate a device or alter a frozen public/submission package. The original MIT License with Commons Clause remains in LICENSE.
## Extension UI reporting

`Report-ExtensionUi.ps1` inspects the UI definitions and translations in a finished
Crestron `.pkg` or a package staging directory, including child-device folders. It
returns report objects and does not fail a build for UI findings. Invalid inputs such as
an unreadable archive or a mismatched schema hash still produce an error. Run it on the
finished package when validating what will be distributed.

Download the [Crestron extension schema](https://prd-use-rad-assets.azurewebsites.net/ExtensionsSchemaDefinition.xsd)
once and supply it as a local file. The default hash pins the schema reviewed on
27 November 2026. The script never obtains a schema over the network. Review a new
schema before passing its SHA-256 explicitly.

```powershell
./DriverPackaging/Report-ExtensionUi.ps1 -Path artifacts/Driver.pkg -SchemaPath schema/ExtensionsSchemaDefinition.xsd |
    ConvertTo-Json -Depth 7
```

The report checks XML, schema rules, default layout, navigation targets and translation
keys. Child UIs can inherit package-root translations. For a driver that constructs its
UI dynamically, capture and check each emitted variant with its matching resources.

To check entity bindings as well, use `-ContractPath` with one package or staging
directory. Key the JSON by the package-relative UI path. Provide the exact case-sensitive
IDs from the matching SDK entity definition. Include only properties exposed to the
extension UI, and give each command's ordered parameter names.

```json
{
  "outlet/uidefinitions/UiDefinition.xml": {
    "properties": ["outletIsOn"],
    "commands": {
      "turnOutletOn": [],
      "setOutletIsOn": ["value"]
    }
  }
}
```

Without a matching entity contract the report marks those checks as unavailable.
Use the driver lifecycle tests and runtime checks for values that depend on selected
devices, object instances, or the processor.

### Driver release workflows

Use the pinned `.github/actions/driver-ui-report` action immediately after the
final product package is assembled and normalised. Use `continue-on-error: true`
on the caller step to keep report infrastructure and artifact upload advisory.
The action invokes the shared Cake recipe and retains `extension-ui-report.json`
as a separate GitHub Actions artifact. Its `status` is `inspected` or
`unavailable`; the report itself is never added to public release assets.

Workflows that create the standard NuGet wrapper can call the pinned
`.github/actions/pack-driver-nuget` action. It invokes the same Cake recipe,
uses the caller's existing package ID, version, manifest name and notes, and
verifies the embedded driver package against the chosen input bytes. It returns
`nupkg_path` for the caller's existing documentation, freeze and publication
steps. Set `include-payload-sha256: 'true'` (or
`DRIVER_INCLUDE_PAYLOAD_SHA256=true` when invoking Cake directly) to record the
lowercase SHA-256 of the embedded `.pkg` in `payloadSha256`. The packer verifies
the archived value against the input bytes. The field is optional and omitted
by default.
