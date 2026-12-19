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
wp-sync-updater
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
UPDATER_VERSION=v1.2.3
UPDATER_DEST=inc/updater
```

| Key | Required | Notes |
| --- | --- | --- |
| `SLUG` | yes | Lowercase WordPress slug |
| `DEV_VERSION_PLACEHOLDER` | yes | Hyphenated SemVer pre-release such as `0.0.0-<slug>` |
| `PUBLISH_GITHUB_RELEASE` | no | Defaults to `false` |
| `ALLOW_PRIVATE_GITHUB_RELEASE` | no | Explicit override for private/internal repos; defaults to `false` |
| `UPDATER_VERSION` | no | SemVer of [`laubsterboy/wordpress-product-updater`](https://github.com/laubsterboy/wordpress-product-updater) to pin. A leading `v` is allowed. Empty or omitted skips updater sync and injection |
| `UPDATER_REPO` | no | Defaults to `laubsterboy/wordpress-product-updater`. Accepts `owner/repo`, an `https://` URL, or a `file://` URL |
| `UPDATER_DEST` | no | Relative drop-in directory. Defaults to `inc/updater`. Must not be absolute or contain `..` |

Optional matching quotes are stripped. Comments and blank lines are ignored.
Invalid keys are rejected. Keep `/.release.env` in `.distignore` so the file
does not ship in the zip.

The hyphen in the placeholder matters. `0.0.0-wp-rest-sync` is a SemVer
pre-release, so update servers accept a development install and PHP
`version_compare` treats it as older than a real release.

Product repos such as `wordpress-product-manager` can omit `UPDATER_VERSION`.
Repos that ship the updater, such as `infinitum`, `wp-content-aware`, and
`wp-rest-sync`, pin a tag and keep the drop-in out of git:

```gitignore
/inc/updater/
```

Keep product-owned files such as `inc/updater-config.php` outside
`UPDATER_DEST`. Add `/inc/updater/` to `.distignore` as well if a local
`wp-sync-updater` copy should not be packed from the working tree; the
release build injects the pinned tag either way.

## `wp-sync-updater`

`wp-sync-updater` copies the pinned `updater/` payload into the local working
tree for `wp-env` and PHPUnit. It reads `.release.env`, fetches
`v<semver>` (or the exact `UPDATER_VERSION` ref), replaces
`<UPDATER_DEST>/`, and stamps `0.0.0-wordpress-product-updater` in
`bootstrap.php` with the normalized SemVer.

```bash
wp-sync-updater
wp-sync-updater --repo /path/to/plugin
wp-sync-updater --updater-source /path/to/wordpress-product-updater
```

`--target-root` writes the drop-in somewhere other than `--repo`.
`wp-build-release` uses that flag to inject the updater into the release
staging directory after `.distignore` and before the zip is created, so the
zip always contains the pinned tag even when `UPDATER_DEST` is gitignored.
`--updater-source` and `WP_UPDATER_SOURCE` override `UPDATER_REPO` for
offline or test builds.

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
uploads the zip, zip checksum, bundle, and bundle checksum as Actions artifacts.

Callers grant `contents: read` and `actions: write`. The reusable workflow
requests only those permissions so artifact upload can succeed.

### GitHub Release publishing

The reusable workflow builds and uploads Actions artifacts only. It does not
create a GitHub Release. Current product callers keep
`PUBLISH_GITHUB_RELEASE=false`.

The git bundle is uploaded as an Actions artifact for local backup.

## Repository visibility

On a personal GitHub account, org-level private workflow sharing is not
available, and public repositories such as `infinitum` cannot call private
reusable workflows. Keep `laubsterboy/wp-release-tools` **public**. This
repository holds only generic scripts and zero secrets or product code.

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

After merging later updates, move the `v1` tag so callers pick up the new
workflow and action:

```bash
git tag -f v1 main && git push -f origin v1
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
shellcheck -x bin/release-lib.sh bin/wp-build-release bin/wp-sync-updater bin/wp-sync-release-to-backup tests/test-release-tools.sh
tests/test-release-tools.sh
```

CI runs the same checks on every push and pull request.
