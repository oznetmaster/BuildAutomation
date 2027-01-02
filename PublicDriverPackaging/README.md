# Public driver packaging

All new driver packages, including prereleases and betas, require a single root UTF-8 `THIRD-PARTY-NOTICES.txt` containing the complete driver repository LICENSE, including copyright, Commons Clause and integration exception. Stage the reviewed notices with the driver resources before building the package. Preserve the applicable dependency notices. The guard compares the full license text after normalizing line endings in each loose and nested driver. A wrapper license or DLL attribute alone cannot satisfy this check. Use the DevTools dependency inventory and verification receipt to also check the exact merged dependencies.

Crestron submission help PDFs belong only in separately prepared Crestron submission packages. Public driver `.pkg` files, NuGet wrappers, documentation ZIPs and other public downloads must not include them. Public documentation is the repository README and normal public documentation.

Driver projects filter PDF entries from `IncludeInPkgFiles` before staging resources for ManifestUtil. The source help PDF can remain in the repository for submission preparation. Release workflows run `Assert-PublicDriverArtifacts.ps1` against the actual assets before any publication; the guard inspects nested `.pkg`, `.nupkg`, `.snupkg` and `.zip` archives. It fails on PDFs, unreadable archives, missing paths and an empty asset selection.

The two scripts in this directory are distributed byte-for-byte into each driver's `tools` directory. `build/public-driver-packaging.json` records the shared source commit and file hashes so a later task can update them consistently. Keep the local scripts available to ordinary clones; release checks must not depend on a sibling checkout.

Run the regression suite with:

```powershell
pwsh -File PublicDriverPackaging/Test-PublicDriverArtifacts.ps1
```

## Changelog before release packaging

Before building any public release candidate, including stable, beta and RC packages and installer kits, finalize the changelog entry for the exact public version. Remove unreleased or unpublished status, record the intended release date or link, and include the final changelog in the frozen artifacts. Run this check against the release source before packaging:

```powershell
pwsh -File ReleasePublishing/Assert-ReleaseChangelog.ps1 -Path /path/to/driver/CHANGELOG.md -Version 0.2.0-beta.1
```

Use the driver-specific changelog path in multi-driver repositories. The guard accepts an explicit version heading, including linked headings, and rejects a missing, duplicate or unreleased heading for that version. A separate Unreleased section for future work may remain. Do not rename or rebuild previously frozen or published artifacts to correct historical documentation.

## Online documentation for driver betas

Every public driver beta and release candidate must include a prominent **Read online** line in its GitHub release description. Link directly to the README and CHANGELOG files at the exact release tag, and include the online installation or help guide when one exists. Keep the corresponding documentation files in the release assets as usual.

Use GitHub's browser-visible `blob` URLs with the published tag and actual repository-relative file paths. For a repository containing V1 and V2 drivers, use the documentation directory for the released driver.

```markdown
**Read online:** [README](https://github.com/OWNER/REPO/blob/RELEASE_TAG/PATH/README.md) · [Changelog](https://github.com/OWNER/REPO/blob/RELEASE_TAG/PATH/CHANGELOG.md)
```

Before publication, verify that both Markdown files exist at the exact candidate source commit and that the GitHub draft description contains both links for the intended release tag. After publication, read back the public release and verify that the tag resolves to the reviewed commit and both linked documents are accessible in the browser without downloading the assets. Treat a missing or incorrect link as an incomplete release verification. Preserve the frozen package and documentation asset hashes when adding or correcting the release description.

For a Crestron submission, prepare a separate copy of the frozen public package with the maintained DevTools `submission package-help` command and a pinned help profile. Add the required PDF and submission metadata there, then compare all entries: runtime DLL, UI resources, translations and other runtime bytes must remain unchanged. Run the submission-specific validator, review/signing and approval steps. Never rebuild or silently replace an already published package to add submission material.

Existing GitHub/NuGet releases and prior submission receipts remain immutable. This policy applies to future public artifacts; it does not rewrite historical assets or change their recorded hashes. Processor test-package documentation remains normal public documentation and is permitted when it contains no submission PDF.
