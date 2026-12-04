# Shared public library publication

Repository-owned GitHub workflows retain their filename, triggers, job permissions, protected environments, validation policy, publication lock and runner selection. Pinned composite actions share preparation, freezing and publication. Keeping the steps in the caller workflow preserves its NuGet Trusted Publishing identity. This component does not create or broaden a trust policy.

The normal path is:

1. Check out the exact workflow commit. Validate a canonical `MAJOR.MINOR.PATCH`, maintained project version, linked changelog, versioned notes, existing tag identity and unpublished package versions.
2. Run the existing shared validation policy. Explicit desktop/processor reuse inputs retain their evidence requirements; this component grants no test waiver.
3. Use Cake's `release-assets` recipe to run repository-specific prerequisites and the common local `Stage-Release.ps1`. The Cake bootstrap supplies `BUILD_AUTOMATION_COMPONENT_ROOT`; `RELEASE_VERSION` is the explicit caller input.
4. Verify all configured NuGet identities, versions, DLL/XML framework assets and README/release-note presence. Freeze the exact flat asset set, hashes, source commit and configuration hash. Retain it as a GitHub artifact before requesting publishing credentials.
5. A separate publication job downloads that artifact, verifies it, obtains a short-lived NuGet credential through the caller's trust policy, and creates or verifies the matching GitHub draft before any NuGet push. It then publishes the packages, uploads and verifies the GitHub assets, and only then publishes that draft.

The three composite actions live at `.github/actions/release-prepare`, `release-freeze` and `release-publish`. Every consumer must pin their reviewed full commit. The publication job needs `contents: write` and `id-token: write`; build jobs need only their existing read/check permissions. Locks remain repository-scoped, queued and non-cancelling. Other repositories and independent processors are not locked by this component.

## Configuration

`build/release.json` uses schema 1:

```json
{
  "schema": 1,
  "name": "ExampleClient",
  "versionFile": "Directory.Build.props",
  "versionXPath": "/Project/PropertyGroup/Version",
  "notesFile": "release-notes/v{version}.md",
  "packages": [
    { "id": "ExampleClient", "project": "src/ExampleClient/ExampleClient.csproj", "frameworks": ["net472", "net10.0"], "symbols": true }
  ],
  "applications": [],
  "documents": ["README.md", "CHANGELOG.md", "LICENSE"],
  "rawLibraries": false,
  "libraryArchive": false
}
```

The notes start with `# ExampleClient 1.2.3` and a non-empty explanation. A metapackage declares an empty framework list. Applications declare a repository-relative `project`, an artifact `name`, and an optional `framework`. Application output is framework dependent; the component does not install or bundle a runtime. `rawLibraries` extracts the DLL/XML bytes from the actual nupkg rather than selecting potentially stale build outputs. `libraryArchive` creates a library ZIP from those same packages. Optional `documentationArchive` names an already-validated HTML site; repository documentation recipes remain authoritative.

Pass the same `config` path to prepare, freeze and publish when a repository ships multiple products. The optional `tagPrefix` defaults to `v`; a prefix such as `native-v2-v` gives the product its own tag and changelog link format. Set `makeLatest` to `false` to keep the release from taking over GitHub's Latest marker.

Every maintained binary library package declares `"symbols": true` and imports the [portable symbol policy](../LibrarySymbols/README.md). Its separate `.snupkg` is frozen and uploaded to GitHub with the other assets, then published to NuGet's symbol server. Validation checks each framework's DLL against the portable PDB's actual build identity before staging, freezing and publication. Dependency-only metapackages contain no compiled code and have no symbol package. Older frozen configurations without this requirement remain recoverable; existing published releases are unchanged.

Common staging is local-only and refuses non-empty output directories. It never uses device pairings, creates tags, obtains credentials or publishes. It can be called directly for diagnostics, but normal local and CI usage is the same Cake `release-assets` task. Existing specialized package checks remain prerequisites/postchecks in the repository recipe.

## Interrupted publication

Use **Re-run failed jobs** on the original run. Do not rerun its successful build job. The publication job redownloads the exact retained artifact and revalidates it. An existing NuGet version is accepted only after comparing every logical ZIP payload entry with the frozen package; the repository signature is the only excluded entry. A different payload stops recovery. Existing GitHub assets must match their SHA-256 and size; missing draft assets may be added, but existing files are never overwritten or removed. A tag pointing to different source is never moved. A published release is never silently edited.

If the original artifact expired or was deleted, stop and recover the exact retained bytes/provenance before another attempt. A fresh build is not evidence that it reproduces already-published bytes. Do not use `--skip-duplicate` to conceal an ambiguous main-package upload. Symbol packages use that switch only after the main package has been submitted or its exact logical payload verified.

If the publishing implementation itself needs repair, the caller's recovery job accepts the original `artifact_run_id` and full `source_commit`. It skips the build, verifies the completed run belongs to the same repository and workflow and contains a successful build, checks out that original source, and downloads its retained artifact. The corrected shared publisher still checks every frozen byte and existing NuGet payload. Permissions include `actions: read` for this cross-run artifact lookup. The workflow execution revision may differ from the original build revision; the release tag and payload remain bound to the original build revision.

Every repository uses the same execution-ref policy: publication and recovery run from the repository's default branch or the matching canonical `vMAJOR.MINOR.PATCH` tag. Feature branches, mismatched tags and special execution tags are rejected before requesting NuGet credentials. The standard caller and package-scoped NuGet policy have no environment binding. Older callers with an environment remain supported, but require a matching NuGet binding; the shared checks require neither environments nor deployment restriction rules. No RainPoint-specific execution tag or publication exception is used.

For optional inspection, run `./ReleasePublishing/Test-RepositoryPolicy.ps1 -Repository OWNER/REPOSITORY`, adding `-Environment NAME` only when the caller already uses one. This read-only checker reports unrestricted, selected-ref or protected-branch mode without mandating a particular configuration. An empty selected-ref list is reported distinctly because it blocks deployment. It never creates environments, changes protection settings or retries rejected security-control writes through another route.

GitHub drafts are resolved by release ID. A newly created draft can have the requested `tag_name` before its physical Git tag exists; the publisher verifies its exact target commit, verifies an existing tag when present, and requires the final published tag to resolve to the original source. The regression fixture models this behavior and rejects attempts to look up a tagless draft through the published-release-by-tag endpoint.

GitHub can refuse draft creation by a workflow token when recovering an older commit whose workflow files differ from the default branch. Draft access is checked before NuGet publication, so this failure does not create a new partial publication. An authorized operator can create the exact matching draft using the original source commit, title and frozen notes, then rerun the failed job; do not rebuild, move the release tag or broaden workflow token permissions. See [GitHub's release permissions](https://docs.github.com/en/rest/releases/releases#create-a-release). If NuGet accepted an earlier push but its public version index has not caught up, wait for validation/indexing before retrying. A 409 is a failure until the downloaded package payload is verified; it is never hidden with a main-package skip-duplicate option.

`publication-receipt.json` records partial progress without credentials, allowing failures after NuGet publication to be reconciled. This does not promise transactional publication across GitHub and NuGet.

Run `./ReleasePublishing/Test-ReleasePublishing.ps1` for mocked package/hash, path, metadata, interrupted-upload, retry, mismatched-existing-version and secret-exclusion regressions. Tests use no real credentials or external mutations. The normal shared component CI runs them on Windows, Linux and macOS.
