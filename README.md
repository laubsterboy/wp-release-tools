# wp-release-tools

Shared release tooling for WordPress themes and plugins, including
[`laubsterboy/infinitum`](https://github.com/laubsterboy/infinitum),
[`laubsterboy/wp-rest-sync`](https://github.com/laubsterboy/wp-rest-sync), and
[`laubsterboy/wp-content-aware`](https://github.com/laubsterboy/wp-content-aware).

Product repositories keep only:

- `.release.env` — slug and version placeholder
- `.distignore` — rsync-style exclude list for the store zip
- a thin caller workflow that invokes the reusable workflow in this repo at `@v1`

This repository owns the build, checksum, bundle, GitHub Actions, and local
backup commands.

## Local setup

Requirements: Bash, Git, `zip`, `unzip`, `rsync`, `perl`, and `sha256sum` or
`shasum -a 256`.

```bash
git clone https://github.com/laubsterboy/wp-release-tools.git
cd wp-release-tools
git checkout v1
export PATH="$PWD/bin:$PATH"
```

From a product repository root:

```bash
wp-build-release --version 1.10.0
wp-build-release --version v1.10.0 --bundle
wp-build-release --repo /path/to/plugin 1.2.3 --out-dir dist
```

`wp-build-release` reads `.release.env`, stages a clean copy of the repository,
applies `.distignore`, replaces `DEV_VERSION_PLACEHOLDER` in packaged text
files, writes `<slug>-<version>.zip` with a single top-level `<slug>/`
directory, and verifies the zip plus its `.sha256` file. `--bundle` also writes
and verifies `<slug>-<version>.bundle`.

The working tree is not rewritten. `build/` and `dist/` in product repos should
stay gitignored.

## `.release.env`

Place this file at the product repository root. The parser reads `KEY=VALUE`
lines only. It does not `source` or `eval` the file.

```dotenv
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
PUBLISH_GITHUB_RELEASE=false
```

| Key | Required | Notes |
| --- | --- | --- |
| `SLUG` | yes | Lowercase WordPress slug |
| `DEV_VERSION_PLACEHOLDER` | yes | Hyphenated SemVer pre-release such as `0.0.0-<slug>` |
| `PUBLISH_GITHUB_RELEASE` | no | Defaults to `false` |
| `ALLOW_PRIVATE_GITHUB_RELEASE` | no | Explicit override for private/internal repos; defaults to `false` |

Optional matching quotes are stripped. Comments and blank lines are ignored.
Invalid keys are rejected. Keep `/.release.env` in `.distignore` so the file
does not ship in the zip.

The hyphen in the placeholder matters. `0.0.0-wp-rest-sync` is a SemVer
pre-release, so update servers accept a development install and PHP
`version_compare` treats it as older than a real release.

## Caller workflow

Copy this into the product repository as `.github/workflows/release.yml`:

```yaml
name: Release

on:
  push:
    tags:
      - "v*.*.*"
      - "[0-9]+.[0-9]+.[0-9]+*"
  workflow_dispatch:
    inputs:
      version:
        description: "SemVer to stamp (leading v optional). Builds artifacts only."
        required: true
        type: string

permissions:
  contents: read

jobs:
  release:
    uses: laubsterboy/wp-release-tools/.github/workflows/release.yml@v1
    permissions:
      contents: read
      actions: write
    with:
      version: ${{ github.event_name == 'workflow_dispatch' && inputs.version || '' }}
```

The reusable workflow has no required inputs. On a tag push it reads the
SemVer from the `vX.Y.Z` (or `X.Y.Z`) ref. `workflow_dispatch` should pass
`version`. The build job checks out the caller, builds with `--bundle`, and
uploads the zip, checksum, and bundle as Actions artifacts.

Default `GITHUB_TOKEN` permissions stay `contents: read`. The reusable job
adds `actions: write` so it can upload artifacts.

### GitHub Release publishing

Publishing defaults to artifacts only.

A GitHub Release is created only when all of the following are true:

1. `PUBLISH_GITHUB_RELEASE=true` in the caller's `.release.env`
2. the run is a tag push
3. the caller repository is **public**, or publishing was explicitly overridden
   for a private/internal repository with workflow input
   `allow_private_github_release: true` or `ALLOW_PRIVATE_GITHUB_RELEASE=true`

Callers that publish a GitHub Release must also grant `contents: write` to the
reusable workflow. Current product callers keep `PUBLISH_GITHUB_RELEASE=false`.

The git bundle is uploaded as an Actions artifact for local backup. It is not
attached to a GitHub Release.

## Private repository access

`wp-release-tools` is private. Caller repositories owned by `laubsterboy` can
use the reusable workflow and composite action only after this setting is
enabled on **this** repository:

**Settings → Actions → General → Access → Accessible from repositories owned by 'laubsterboy'**

The composite action runs `bin/wp-build-release` through
`${{ github.action_path }}`, so the caller workflow can use GitHub's scoped
runner token. No personal access token is required.

## Tag `v1`

Caller workflows pin `@v1`. After this repository is reviewed and merged:

```bash
git checkout main
git pull origin main
git tag v1
git push origin v1
```

Move the `v1` tag only when the reusable workflow contract stays compatible
with existing callers.

## Proton Drive backup sync

Mount Proton Drive (or any local folder) on your machine. Do not put Proton
credentials, mount passwords, or tokens in Git or GitHub Actions. The sync
command reads only a local directory path and never calls a network API.

Download the Actions artifact, then:

```bash
PRODUCT_BACKUP_DIR="$HOME/ProtonDrive/products" \
  wp-sync-release-to-backup --version 1.10.0 --from-dir /path/to/downloaded-artifact
```

`--backup-dir` overrides `PRODUCT_BACKUP_DIR`. The backup root must already
exist. The command verifies `.sha256` files before and after the copy and
writes:

```text
$PRODUCT_BACKUP_DIR/<slug>/backups/releases/<version>/<slug>-<version>.zip
$PRODUCT_BACKUP_DIR/<slug>/backups/releases/<version>/<slug>-<version>.zip.sha256
$PRODUCT_BACKUP_DIR/<slug>/backups/releases/<version>/<slug>-<version>.bundle
$PRODUCT_BACKUP_DIR/<slug>/backups/releases/<version>/<slug>-<version>.bundle.sha256
```

The bundle files are copied when they are present in the artifact directory.

## Tests

```bash
shellcheck -x bin/release-lib.sh bin/wp-build-release bin/wp-sync-release-to-backup tests/test-release-tools.sh
tests/test-release-tools.sh
```

CI runs the same checks on every push and pull request.
