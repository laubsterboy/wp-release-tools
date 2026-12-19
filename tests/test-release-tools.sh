#!/usr/bin/env bash
# Automated tests for wp-release-tools.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="${ROOT}/bin/release-lib.sh"
BUILD="${ROOT}/bin/wp-build-release"
SYNC="${ROOT}/bin/wp-sync-release-to-backup"
SYNC_UPDATER="${ROOT}/bin/wp-sync-updater"

# shellcheck source=SCRIPTDIR/../bin/release-lib.sh
source "$LIB"

PASS=0
FAIL=0
WORKDIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

assert_eq() {
  local got="$1"
  local expected="$2"
  local msg="$3"
  if [[ "$got" == "$expected" ]]; then
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  %s\n' "$msg"
    printf '    expected: %s\n' "$expected"
    printf '    got:      %s\n' "$got"
  fi
}

assert_ok() {
  local msg="$1"
  shift
  if "$@"; then
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  %s\n' "$msg"
  fi
}

assert_fail() {
  local msg="$1"
  shift
  if "$@"; then
    FAIL=$((FAIL + 1))
    printf 'not ok  %s (expected failure)\n' "$msg"
  else
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  fi
}

assert_file() {
  local path="$1"
  local msg="$2"
  if [[ -f "$path" ]]; then
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  %s (missing %s)\n' "$msg" "$path"
  fi
}

assert_not_file() {
  local path="$1"
  local msg="$2"
  if [[ -e "$path" ]]; then
    FAIL=$((FAIL + 1))
    printf 'not ok  %s (found %s)\n' "$msg" "$path"
  else
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local msg="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  %s\n' "$msg"
    printf '    missing: %s\n' "$needle"
  fi
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local msg="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    FAIL=$((FAIL + 1))
    printf 'not ok  %s\n' "$msg"
    printf '    found: %s\n' "$needle"
  else
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "$msg"
  fi
}

git_init_repo() {
  local dir="$1"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.email "release-tools@example.test"
  git -C "$dir" config user.name "Release Tools"
  git -C "$dir" config commit.gpgsign false
}

write_plugin_fixture() {
  local dir="$1"
  local slug="$2"
  local placeholder="$3"
  local readme_name="$4"
  git_init_repo "$dir"
  cat >"${dir}/.release.env" <<EOF
# plugin release config
SLUG=${slug}
DEV_VERSION_PLACEHOLDER=${placeholder}
PUBLISH_GITHUB_RELEASE=false
EOF
  cat >"${dir}/.distignore" <<'EOF'
/.git/
/.github/
/.distignore
/.release.env
/bin/
/dist/
/secret-notes.txt
*.log
EOF
  cat >"${dir}/${slug}.php" <<EOF
<?php
/**
 * Plugin Name: ${slug}
 * Version: ${placeholder}
 */
define('EXAMPLE_VERSION', '${placeholder}');
EOF
  mkdir -p "${dir}/includes"
  cat >"${dir}/includes/class-main.php" <<EOF
<?php
\$version = '${placeholder}';
EOF
  cat >"${dir}/${readme_name}" <<EOF
=== ${slug} ===
Stable tag: ${placeholder}
EOF
  printf 'debug log\n' >"${dir}/debug.log"
  printf 'do not ship\n' >"${dir}/secret-notes.txt"
  printf 'keep me\n' >"${dir}/LICENSE.txt"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "plugin fixture"
}

write_theme_fixture() {
  local dir="$1"
  git_init_repo "$dir"
  cat >"${dir}/.release.env" <<'EOF'
SLUG="infinitum"
DEV_VERSION_PLACEHOLDER='0.0.0-infinitum'
# paid theme stays artifacts-only
PUBLISH_GITHUB_RELEASE=false
EOF
  cat >"${dir}/.distignore" <<'EOF'
/.git/
/.github/
/.distignore
/.release.env
/bin/
/dist/
/node_modules/
package*.json
/readme.md
EOF
  cat >"${dir}/style.css" <<'EOF'
/*
Theme Name: Infinitum
Version: 0.0.0-infinitum
*/
EOF
  cat >"${dir}/functions.php" <<'EOF'
<?php
define('INFINITUM_VERSION', '0.0.0-infinitum');
EOF
  cat >"${dir}/readme.txt" <<'EOF'
=== Infinitum ===
Stable tag: 1.10.0
EOF
  cat >"${dir}/README.txt" <<'EOF'
=== Infinitum alt ===
Version: 0.0.0-infinitum
EOF
  cat >"${dir}/package.json" <<'EOF'
{
  "name": "infinitum",
  "version": "0.0.0-infinitum"
}
EOF
  cat >"${dir}/composer.json" <<'EOF'
{
  "name": "laubsterboy/infinitum",
  "version": "0.0.0-infinitum"
}
EOF
  mkdir -p "${dir}/assets"
  printf 'body{}\n' >"${dir}/assets/theme.css"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "theme fixture"
}

write_updater_fixture() {
  local dir="$1"
  git_init_repo "$dir"
  mkdir -p "${dir}/updater"
  cat >"${dir}/updater/bootstrap.php" <<'EOF'
<?php
/**
 * wordpress-product-updater drop-in.
 * Version: 0.0.0-wordpress-product-updater
 */
define('WORDPRESS_PRODUCT_UPDATER_VERSION', '0.0.0-wordpress-product-updater');
EOF
  cat >"${dir}/updater/class-updater.php" <<'EOF'
<?php
// pinned updater payload
EOF
  printf 'do not copy\n' >"${dir}/README.md"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "updater fixture"
  git -C "$dir" tag v1.2.3
}

# ---------------------------------------------------------------------------
# Library: semver, slug, sha256
# ---------------------------------------------------------------------------

assert_ok "semver accepts 1.10.0" release_assert_semver "1.10.0"
assert_ok "semver accepts pre-release" release_assert_semver "1.0.0-rc.1"
assert_ok "semver accepts beta pre-release" release_assert_semver "1.0.0-beta.1"
assert_fail "semver rejects leading zero" release_assert_semver "01.0.0"
assert_fail "semver rejects missing patch" release_assert_semver "1.0"
assert_eq "$(release_normalize_version "v1.2.3")" "1.2.3" "normalize strips leading v"
assert_eq "$(release_normalize_version "V2.0.0")" "2.0.0" "normalize strips leading V"
assert_eq "$(release_normalize_version "v1.0.0-beta.1")" "1.0.0-beta.1" "normalize strips leading v from beta tag"

assert_ok "slug accepts wp-rest-sync" release_assert_slug "wp-rest-sync"
assert_fail "slug rejects uppercase" release_assert_slug "WP-Rest-Sync"
assert_fail "slug rejects spaces" release_assert_slug "not a slug"
# shellcheck disable=SC2016
assert_fail "slug rejects command substitution" release_assert_slug '$(touch /tmp/nope)'

sha_sample="${WORKDIR}/sha-sample.txt"
printf 'checksum me\n' >"$sha_sample"
sha_file="${WORKDIR}/sha-sample.txt.sha256"
release_sha256_write "$sha_sample" "$sha_file"
assert_ok "sha256 write/check round trip" release_sha256_check "$sha_file"
digest="$(release_sha256_compute "$sha_sample")"
assert_eq "${#digest}" "64" "sha256 compute returns 64 hex chars"

# Force the macOS shasum path by hiding sha256sum.
shasum_dir="${WORKDIR}/shasum-only"
mkdir -p "$shasum_dir"
if command -v shasum >/dev/null 2>&1; then
  ln -s "$(command -v shasum)" "${shasum_dir}/shasum"
  ln -s "$(command -v awk)" "${shasum_dir}/awk"
  ln -s "$(command -v basename)" "${shasum_dir}/basename"
  ln -s "$(command -v dirname)" "${shasum_dir}/dirname"
  # Keep a usable PATH for the helper's cd/pwd needs via bash builtins only.
  shasum_digest="$(PATH="$shasum_dir" release_sha256_compute "$sha_sample")"
  assert_eq "$shasum_digest" "$digest" "sha256 compute works with shasum when sha256sum is absent"
fi

# ---------------------------------------------------------------------------
# Safe .release.env parser
# ---------------------------------------------------------------------------

env_ok="${WORKDIR}/ok.env"
cat >"$env_ok" <<'EOF'
# comment

SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER="0.0.0-wp-rest-sync"
PUBLISH_GITHUB_RELEASE='false'
EOF
assert_ok "parser accepts comments, blanks, and quoted values" release_parse_env_file "$env_ok"
assert_eq "$RELEASE_CFG_SLUG" "wp-rest-sync" "parser reads SLUG"
assert_eq "$RELEASE_CFG_DEV_VERSION_PLACEHOLDER" "0.0.0-wp-rest-sync" "parser strips matching double quotes"
assert_eq "$RELEASE_CFG_PUBLISH_GITHUB_RELEASE" "false" "parser strips matching single quotes"

env_default="${WORKDIR}/default.env"
cat >"$env_default" <<'EOF'
SLUG=wp-content-aware
DEV_VERSION_PLACEHOLDER=0.0.0-wp-content-aware
EOF
assert_ok "parser defaults PUBLISH_GITHUB_RELEASE to false" release_parse_env_file "$env_default"
assert_eq "$RELEASE_CFG_PUBLISH_GITHUB_RELEASE" "false" "optional publish flag defaults to false"
assert_eq "$RELEASE_CFG_UPDATER_REPO" "laubsterboy/wordpress-product-updater" "parser defaults UPDATER_REPO"
assert_eq "$RELEASE_CFG_UPDATER_VERSION" "" "parser defaults UPDATER_VERSION to empty"
assert_eq "$RELEASE_CFG_UPDATER_DEST" "inc/updater" "parser defaults UPDATER_DEST to inc/updater"

env_updater_ok="${WORKDIR}/updater-ok.env"
cat >"$env_updater_ok" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_REPO=laubsterboy/wordpress-product-updater
UPDATER_VERSION=v1.2.3
UPDATER_DEST=inc/updater
EOF
assert_ok "parser accepts updater keys with a v-prefixed version" release_parse_env_file "$env_updater_ok"
assert_eq "$RELEASE_CFG_UPDATER_REPO" "laubsterboy/wordpress-product-updater" "parser reads UPDATER_REPO slug"
assert_eq "$RELEASE_CFG_UPDATER_VERSION" "v1.2.3" "parser reads v-prefixed UPDATER_VERSION"
assert_eq "$RELEASE_CFG_UPDATER_DEST" "inc/updater" "parser reads UPDATER_DEST"

env_updater_plain="${WORKDIR}/updater-plain.env"
cat >"$env_updater_plain" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_VERSION=1.2.3
UPDATER_REPO=https://github.com/laubsterboy/wordpress-product-updater.git
UPDATER_DEST="lib/updater"
EOF
assert_ok "parser accepts unprefixed UPDATER_VERSION and an https URL" release_parse_env_file "$env_updater_plain"
assert_eq "$RELEASE_CFG_UPDATER_VERSION" "1.2.3" "parser reads unprefixed UPDATER_VERSION"
assert_eq "$RELEASE_CFG_UPDATER_REPO" "https://github.com/laubsterboy/wordpress-product-updater.git" "parser reads https UPDATER_REPO"
assert_eq "$RELEASE_CFG_UPDATER_DEST" "lib/updater" "parser strips quotes from UPDATER_DEST"

env_updater_file="${WORKDIR}/updater-file.env"
cat >"$env_updater_file" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_REPO=file:///tmp/wordpress-product-updater
UPDATER_VERSION=1.0.0
EOF
assert_ok "parser accepts a file:// UPDATER_REPO" release_parse_env_file "$env_updater_file"

env_updater_bad_repo="${WORKDIR}/updater-bad-repo.env"
cat >"$env_updater_bad_repo" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_REPO=http://example.test/updater.git
UPDATER_VERSION=1.2.3
EOF
assert_fail "parser rejects a non-https, non-file UPDATER_REPO" release_parse_env_file "$env_updater_bad_repo"

env_updater_bad_version="${WORKDIR}/updater-bad-version.env"
cat >"$env_updater_bad_version" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_VERSION=not-a-version
EOF
assert_fail "parser rejects an invalid UPDATER_VERSION" release_parse_env_file "$env_updater_bad_version"

env_updater_traversal="${WORKDIR}/updater-traversal.env"
cat >"$env_updater_traversal" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_VERSION=1.2.3
UPDATER_DEST=../outside
EOF
assert_fail "parser rejects UPDATER_DEST path traversal" release_parse_env_file "$env_updater_traversal"

env_updater_abs="${WORKDIR}/updater-abs.env"
cat >"$env_updater_abs" <<'EOF'
SLUG=wp-rest-sync
DEV_VERSION_PLACEHOLDER=0.0.0-wp-rest-sync
UPDATER_DEST=/tmp/updater
EOF
assert_fail "parser rejects an absolute UPDATER_DEST" release_parse_env_file "$env_updater_abs"

assert_ok "updater repo slug is accepted" release_assert_updater_repo "laubsterboy/wordpress-product-updater"
assert_ok "https updater repo is accepted" release_assert_updater_repo "https://github.com/laubsterboy/wordpress-product-updater.git"
assert_ok "file updater repo is accepted" release_assert_updater_repo "file:///tmp/updater"
assert_fail "updater repo rejects owner without repo" release_assert_updater_repo "laubsterboy"
assert_fail "safe path rejects ../outside" release_assert_safe_relative_path "../outside"
assert_fail "safe path rejects nested traversal" release_assert_safe_relative_path "inc/../../outside"
assert_ok "safe path accepts inc/updater" release_assert_safe_relative_path "inc/updater"

env_bad_key="${WORKDIR}/bad-key.env"
cat >"$env_bad_key" <<'EOF'
SLUG=ok-slug
DEV_VERSION_PLACEHOLDER=0.0.0-ok
BAD-KEY=1
EOF
assert_fail "parser rejects invalid keys" release_parse_env_file "$env_bad_key"

env_missing="${WORKDIR}/missing.env"
cat >"$env_missing" <<'EOF'
SLUG=only-slug
EOF
assert_fail "parser rejects missing DEV_VERSION_PLACEHOLDER" release_parse_env_file "$env_missing"

env_inject="${WORKDIR}/inject.env"
marker="${WORKDIR}/injection-ran"
rm -f "$marker"
cat >"$env_inject" <<EOF
SLUG=\$(touch ${marker})
DEV_VERSION_PLACEHOLDER=0.0.0-inject
PUBLISH_GITHUB_RELEASE=false
EOF
assert_fail "parser/slug validation rejects command substitution" release_parse_env_file "$env_inject"
assert_not_file "$marker" "command substitution in SLUG is not executed"

env_backtick="${WORKDIR}/backtick.env"
cat >"$env_backtick" <<EOF
SLUG=\`touch ${marker}\`
DEV_VERSION_PLACEHOLDER=0.0.0-inject
EOF
assert_fail "parser/slug validation rejects backticks" release_parse_env_file "$env_backtick"
assert_not_file "$marker" "backticks in SLUG are not executed"

env_semi="${WORKDIR}/semi.env"
cat >"$env_semi" <<EOF
SLUG=ok-slug; touch ${marker}
DEV_VERSION_PLACEHOLDER=0.0.0-inject
EOF
assert_fail "parser/slug validation rejects shell metacharacters in SLUG" release_parse_env_file "$env_semi"
assert_not_file "$marker" "semicolon payload in SLUG is not executed"

env_unmatched="${WORKDIR}/unmatched.env"
cat >"$env_unmatched" <<'EOF'
SLUG="unterminated
DEV_VERSION_PLACEHOLDER=0.0.0-x
EOF
assert_fail "parser rejects unmatched quotes" release_parse_env_file "$env_unmatched"

# Confirm the library never uses source/eval on the env file.
if grep -E '^[[:space:]]*(source|eval)[[:space:]]' "$LIB" >/dev/null; then
  FAIL=$((FAIL + 1))
  printf 'not ok  release-lib.sh must not source or eval config\n'
else
  PASS=$((PASS + 1))
  printf 'ok  release-lib.sh does not source or eval config\n'
fi

# ---------------------------------------------------------------------------
# Plugin build: README.txt, distignore, no package.json
# ---------------------------------------------------------------------------

plugin_dir="${WORKDIR}/wp-rest-sync"
write_plugin_fixture "$plugin_dir" "wp-rest-sync" "0.0.0-wp-rest-sync" "README.txt"
plugin_out="${plugin_dir}/dist"

assert_ok "plugin build succeeds without package.json or composer.json" \
  "$BUILD" --repo "$plugin_dir" --version 1.2.3 --out-dir "$plugin_out"

assert_file "${plugin_out}/wp-rest-sync-1.2.3.zip" "plugin zip is written"
assert_file "${plugin_out}/wp-rest-sync-1.2.3.zip.sha256" "plugin zip checksum is written"
assert_ok "plugin zip checksum verifies" release_sha256_check "${plugin_out}/wp-rest-sync-1.2.3.zip.sha256"
assert_ok "plugin zip passes unzip -t" unzip -t "${plugin_out}/wp-rest-sync-1.2.3.zip"

plugin_list="$(unzip -Z1 "${plugin_out}/wp-rest-sync-1.2.3.zip")"
assert_contains "$plugin_list" "wp-rest-sync/wp-rest-sync.php" "plugin zip has a single top-level slug directory"
assert_contains "$plugin_list" "wp-rest-sync/README.txt" "plugin zip keeps case-insensitive README.txt"
assert_not_contains "$plugin_list" ".release.env" "plugin zip excludes .release.env"
assert_not_contains "$plugin_list" "secret-notes.txt" "plugin zip honors .distignore"
assert_not_contains "$plugin_list" "debug.log" "plugin zip excludes *.log"
assert_not_contains "$plugin_list" ".git/" "plugin zip excludes .git"

plugin_extract="${WORKDIR}/plugin-extract"
mkdir -p "$plugin_extract"
unzip -q "${plugin_out}/wp-rest-sync-1.2.3.zip" -d "$plugin_extract"
plugin_php="$(cat "${plugin_extract}/wp-rest-sync/wp-rest-sync.php")"
plugin_readme="$(cat "${plugin_extract}/wp-rest-sync/README.txt")"
assert_contains "$plugin_php" "Version: 1.2.3" "plugin PHP header is stamped"
assert_contains "$plugin_readme" "Stable tag: 1.2.3" "README.txt placeholder is stamped"
assert_not_contains "$plugin_php" "0.0.0-wp-rest-sync" "plugin zip PHP has no leftover placeholder"
assert_contains "$(cat "${plugin_dir}/wp-rest-sync.php")" "0.0.0-wp-rest-sync" "plugin working tree is not rewritten"

# Positional v-prefixed version
assert_ok "plugin build accepts positional vX.Y.Z" \
  "$BUILD" --repo "$plugin_dir" --out-dir "$plugin_out" v1.2.4
assert_file "${plugin_out}/wp-rest-sync-1.2.4.zip" "positional tag version writes the zip"

assert_ok "plugin build accepts 1.0.0-beta.1" \
  "$BUILD" --repo "$plugin_dir" --version 1.0.0-beta.1 --out-dir "$plugin_out"
assert_file "${plugin_out}/wp-rest-sync-1.0.0-beta.1.zip" "beta version writes the zip"
beta_extract="${WORKDIR}/beta-extract"
mkdir -p "$beta_extract"
unzip -q "${plugin_out}/wp-rest-sync-1.0.0-beta.1.zip" -d "$beta_extract"
assert_contains "$(cat "${beta_extract}/wp-rest-sync/wp-rest-sync.php")" "Version: 1.0.0-beta.1" "beta version is stamped into the plugin header"

assert_ok "plugin build accepts positional v1.0.0-beta.1" \
  "$BUILD" --repo "$plugin_dir" --out-dir "$plugin_out" v1.0.0-beta.1
assert_file "${plugin_out}/wp-rest-sync-1.0.0-beta.1.zip" "v-prefixed beta tag writes the zip"

# ---------------------------------------------------------------------------
# Theme build: style.css, readme.txt, README.txt, package.json, composer.json
# ---------------------------------------------------------------------------

theme_dir="${WORKDIR}/infinitum"
write_theme_fixture "$theme_dir"
theme_out="${WORKDIR}/theme-out"

assert_ok "theme build succeeds" \
  "$BUILD" --repo "$theme_dir" --version 1.10.0 --out-dir "$theme_out" --bundle

assert_file "${theme_out}/infinitum-1.10.0.zip" "theme zip is written"
assert_file "${theme_out}/infinitum-1.10.0.bundle" "theme bundle is written"
assert_file "${theme_out}/infinitum-1.10.0.bundle.sha256" "theme bundle checksum is written"
assert_ok "theme bundle verifies" git -C "$theme_dir" bundle verify "${theme_out}/infinitum-1.10.0.bundle"
assert_ok "theme bundle checksum verifies" release_sha256_check "${theme_out}/infinitum-1.10.0.bundle.sha256"

github_out="${WORKDIR}/github-output"
: >"$github_out"
assert_ok "theme build writes GitHub Actions outputs" \
  env GITHUB_OUTPUT="$github_out" "$BUILD" --repo "$theme_dir" --version 1.10.0 --out-dir "$theme_out" --bundle
github_outputs="$(cat "$github_out")"
assert_contains "$github_outputs" "slug=infinitum" "GITHUB_OUTPUT includes slug"
assert_contains "$github_outputs" "version=1.10.0" "GITHUB_OUTPUT includes version"
assert_contains "$github_outputs" "artifact=infinitum-1.10.0" "GITHUB_OUTPUT includes artifact"
assert_contains "$github_outputs" "zip_path=${theme_out}/infinitum-1.10.0.zip" "GITHUB_OUTPUT includes zip_path"
assert_contains "$github_outputs" "sha256_path=${theme_out}/infinitum-1.10.0.zip.sha256" "GITHUB_OUTPUT includes sha256_path"
assert_contains "$github_outputs" "bundle_path=${theme_out}/infinitum-1.10.0.bundle" "GITHUB_OUTPUT includes bundle_path"
assert_contains "$github_outputs" "bundle_sha256_path=${theme_out}/infinitum-1.10.0.bundle.sha256" "GITHUB_OUTPUT includes bundle_sha256_path"

plugin_github_out="${WORKDIR}/plugin-github-output"
: >"$plugin_github_out"
assert_ok "plugin build writes GitHub Actions outputs without a bundle" \
  env GITHUB_OUTPUT="$plugin_github_out" "$BUILD" --repo "$plugin_dir" --version 1.2.3 --out-dir "$plugin_out"
plugin_github_outputs="$(cat "$plugin_github_out")"
assert_contains "$plugin_github_outputs" "artifact=wp-rest-sync-1.2.3" "plugin GITHUB_OUTPUT includes artifact"
assert_contains "$plugin_github_outputs" $'bundle_sha256_path=\n' "plugin GITHUB_OUTPUT leaves bundle_sha256_path empty without --bundle"

theme_extract="${WORKDIR}/theme-extract"
mkdir -p "$theme_extract"
unzip -q "${theme_out}/infinitum-1.10.0.zip" -d "$theme_extract"
assert_contains "$(cat "${theme_extract}/infinitum/style.css")" "Version: 1.10.0" "style.css Version header is stamped"
assert_contains "$(cat "${theme_extract}/infinitum/functions.php")" "1.10.0" "theme PHP is stamped"
assert_contains "$(cat "${theme_extract}/infinitum/README.txt")" "Version: 1.10.0" "theme README.txt is stamped"
# package.json and composer.json are distignored in the theme fixture, matching product repos.
theme_list="$(unzip -Z1 "${theme_out}/infinitum-1.10.0.zip")"
assert_not_contains "$theme_list" "package.json" "theme zip excludes package.json via distignore"
assert_contains "$(cat "${theme_dir}/style.css")" "0.0.0-infinitum" "theme working tree style.css is unchanged"

# Stamp package.json / composer.json when they are packaged.
meta_dir="${WORKDIR}/meta-plugin"
write_plugin_fixture "$meta_dir" "meta-plugin" "0.0.0-meta-plugin" "readme.txt"
cat >"${meta_dir}/.distignore" <<'EOF'
/.git/
/.release.env
/dist/
EOF
cat >"${meta_dir}/package.json" <<'EOF'
{ "name": "meta-plugin", "version": "0.0.0-meta-plugin" }
EOF
cat >"${meta_dir}/composer.json" <<'EOF'
{ "name": "laubsterboy/meta-plugin", "version": "0.0.0-meta-plugin" }
EOF
git -C "$meta_dir" add -A
git -C "$meta_dir" commit -q -m "add package metadata"
assert_ok "build stamps package.json and composer.json when present" \
  "$BUILD" --repo "$meta_dir" --version 3.0.0 --out-dir "${meta_dir}/dist"
meta_extract="${WORKDIR}/meta-extract"
mkdir -p "$meta_extract"
unzip -q "${meta_dir}/dist/meta-plugin-3.0.0.zip" -d "$meta_extract"
assert_contains "$(cat "${meta_extract}/meta-plugin/package.json")" '"version": "3.0.0"' "package.json placeholder is stamped"
assert_contains "$(cat "${meta_extract}/meta-plugin/composer.json")" '"version": "3.0.0"' "composer.json placeholder is stamped"
assert_contains "$(cat "${meta_extract}/meta-plugin/readme.txt")" "Stable tag: 3.0.0" "lowercase readme.txt is stamped"

# ---------------------------------------------------------------------------
# Backup sync
# ---------------------------------------------------------------------------

backup_root="${WORKDIR}/proton-drive"
mkdir -p "$backup_root"
assert_ok "sync copies verified plugin artifacts" \
  env PRODUCT_BACKUP_DIR="$backup_root" "$SYNC" --repo "$plugin_dir" --version 1.2.3 --from-dir "$plugin_out"

backup_plugin="${backup_root}/wp-rest-sync/backups/releases/1.2.3"
assert_file "${backup_plugin}/wp-rest-sync-1.2.3.zip" "sync writes zip under slug/backups/releases/version"
assert_file "${backup_plugin}/wp-rest-sync-1.2.3.zip.sha256" "sync writes zip checksum"
assert_ok "copied plugin checksum verifies" release_sha256_check "${backup_plugin}/wp-rest-sync-1.2.3.zip.sha256"

assert_ok "sync copies bundle artifacts when present" \
  "$SYNC" --repo "$theme_dir" --version 1.10.0 --from-dir "$theme_out" --backup-dir "$backup_root"
backup_theme="${backup_root}/infinitum/backups/releases/1.10.0"
assert_file "${backup_theme}/infinitum-1.10.0.zip" "sync writes theme zip"
assert_file "${backup_theme}/infinitum-1.10.0.bundle" "sync writes theme bundle"
assert_file "${backup_theme}/infinitum-1.10.0.bundle.sha256" "sync writes theme bundle checksum"
assert_ok "copied theme bundle checksum verifies" release_sha256_check "${backup_theme}/infinitum-1.10.0.bundle.sha256"

# Tamper with a checksum and confirm sync refuses to copy.
tamper_dir="${WORKDIR}/tamper"
mkdir -p "$tamper_dir"
cp "${plugin_out}/wp-rest-sync-1.2.3.zip" "$tamper_dir/"
printf 'deadbeef  wp-rest-sync-1.2.3.zip\n' >"${tamper_dir}/wp-rest-sync-1.2.3.zip.sha256"
assert_fail "sync rejects a bad checksum before copy" \
  "$SYNC" --repo "$plugin_dir" --version 1.2.3 --from-dir "$tamper_dir" --backup-dir "$backup_root"

# ---------------------------------------------------------------------------
# Error paths
# ---------------------------------------------------------------------------

assert_fail "build rejects a missing version" "$BUILD" --repo "$plugin_dir"
assert_fail "build rejects an invalid version" "$BUILD" --repo "$plugin_dir" --version not-a-version
assert_fail "build rejects a missing repository" "$BUILD" --repo "${WORKDIR}/does-not-exist" --version 1.0.0

no_env="${WORKDIR}/no-env"
git_init_repo "$no_env"
printf '<?php\n' >"${no_env}/plugin.php"
git -C "$no_env" add -A
git -C "$no_env" commit -q -m "no env"
assert_fail "build rejects a repository without .release.env" \
  "$BUILD" --repo "$no_env" --version 1.0.0

no_placeholder="${WORKDIR}/no-placeholder"
write_plugin_fixture "$no_placeholder" "plain-plugin" "0.0.0-plain-plugin" "readme.txt"
# Remove the placeholder from packaged files after the fixture commit.
printf '<?php\nVersion: 9.9.9\n' >"${no_placeholder}/plain-plugin.php"
printf '<?php\n' >"${no_placeholder}/includes/class-main.php"
printf '=== plain ===\n' >"${no_placeholder}/readme.txt"
git -C "$no_placeholder" add -A
git -C "$no_placeholder" commit -q -m "drop placeholder"
assert_fail "build fails when the placeholder is absent" \
  "$BUILD" --repo "$no_placeholder" --version 1.0.0 --out-dir "${no_placeholder}/dist"

assert_fail "sync requires a backup directory" \
  env -u PRODUCT_BACKUP_DIR "$SYNC" --repo "$plugin_dir" --version 1.2.3 --from-dir "$plugin_out"
assert_fail "sync rejects a missing backup root" \
  "$SYNC" --repo "$plugin_dir" --version 1.2.3 --from-dir "$plugin_out" --backup-dir "${WORKDIR}/missing-drive"
assert_fail "sync rejects a missing artifact directory" \
  "$SYNC" --repo "$plugin_dir" --version 1.2.3 --from-dir "${WORKDIR}/no-artifacts" --backup-dir "$backup_root"

# ---------------------------------------------------------------------------
# Updater sync and build-time injection
# ---------------------------------------------------------------------------

updater_src="${WORKDIR}/wordpress-product-updater"
write_updater_fixture "$updater_src"

updater_plugin="${WORKDIR}/updater-plugin"
write_plugin_fixture "$updater_plugin" "updater-plugin" "0.0.0-updater-plugin" "readme.txt"
mkdir -p "${updater_plugin}/inc/updater"
cat >"${updater_plugin}/.release.env" <<EOF
SLUG=updater-plugin
DEV_VERSION_PLACEHOLDER=0.0.0-updater-plugin
PUBLISH_GITHUB_RELEASE=false
UPDATER_REPO=file://${updater_src}
UPDATER_VERSION=v1.2.3
UPDATER_DEST=inc/updater
EOF
cat >"${updater_plugin}/inc/updater-config.php" <<'EOF'
<?php
// product-owned updater config
define('UPDATER_PLUGIN_UPDATE_URI', 'https://example.test/updater-plugin');
EOF
printf 'stale updater file\n' >"${updater_plugin}/inc/updater/stale.php"
printf 'old bootstrap\n' >"${updater_plugin}/inc/updater/bootstrap.php"
git -C "$updater_plugin" add -A
git -C "$updater_plugin" commit -q -m "pin updater"

assert_ok "wp-sync-updater syncs the pinned updater into the working tree" \
  "$SYNC_UPDATER" --repo "$updater_plugin" --updater-source "$updater_src"
assert_file "${updater_plugin}/inc/updater/bootstrap.php" "sync writes bootstrap.php into inc/updater"
assert_file "${updater_plugin}/inc/updater/class-updater.php" "sync copies the updater payload"
assert_not_file "${updater_plugin}/inc/updater/stale.php" "sync removes stale files in inc/updater"
assert_not_file "${updater_plugin}/inc/updater/README.md" "sync copies only the updater/ payload"
assert_contains "$(cat "${updater_plugin}/inc/updater/bootstrap.php")" "1.2.3" "sync stamps normalized SemVer into bootstrap.php"
assert_not_contains "$(cat "${updater_plugin}/inc/updater/bootstrap.php")" "0.0.0-wordpress-product-updater" "sync leaves zero updater placeholders in bootstrap.php"
assert_contains "$(cat "${updater_plugin}/inc/updater-config.php")" "product-owned updater config" "sync leaves inc/updater-config.php untouched"
assert_contains "$(cat "${updater_plugin}/inc/updater-config.php")" "https://example.test/updater-plugin" "product updater config content is unchanged"

skip_plugin="${WORKDIR}/skip-updater-plugin"
write_plugin_fixture "$skip_plugin" "skip-updater" "0.0.0-skip-updater" "readme.txt"
skip_output="$("$SYNC_UPDATER" --repo "$skip_plugin")"
assert_contains "$skip_output" "UPDATER_VERSION is empty" "wp-sync-updater no-ops when UPDATER_VERSION is omitted"
assert_not_file "${skip_plugin}/inc/updater/bootstrap.php" "no-op sync does not create inc/updater"

target_root="${WORKDIR}/updater-stage"
mkdir -p "$target_root"
assert_ok "wp-sync-updater can write into a custom target root" \
  "$SYNC_UPDATER" --repo "$updater_plugin" --target-root "$target_root" --updater-source "$updater_src"
assert_file "${target_root}/inc/updater/bootstrap.php" "custom target root receives the stamped updater"
assert_not_file "${target_root}/inc/updater-config.php" "custom target root sync does not invent product config files"

# Build injection: dest is gitignored and absent from the working tree.
inject_plugin="${WORKDIR}/inject-plugin"
write_plugin_fixture "$inject_plugin" "inject-plugin" "0.0.0-inject-plugin" "readme.txt"
cat >"${inject_plugin}/.release.env" <<EOF
SLUG=inject-plugin
DEV_VERSION_PLACEHOLDER=0.0.0-inject-plugin
PUBLISH_GITHUB_RELEASE=false
UPDATER_VERSION=1.2.3
UPDATER_DEST=inc/updater
EOF
cat >>"${inject_plugin}/.distignore" <<'EOF'
/inc/updater/
EOF
mkdir -p "${inject_plugin}/inc"
cat >"${inject_plugin}/inc/updater-config.php" <<'EOF'
<?php
// product-owned updater config
EOF
printf '/inc/updater/\n' >"${inject_plugin}/.gitignore"
git -C "$inject_plugin" add -A
git -C "$inject_plugin" commit -q -m "pin updater without committing drop-in"
assert_not_file "${inject_plugin}/inc/updater/bootstrap.php" "inject fixture starts without a working-tree updater"

inject_out="${inject_plugin}/dist"
assert_ok "build injects the pinned updater even when inc/updater is gitignored" \
  "$BUILD" --repo "$inject_plugin" --version 2.0.0 --out-dir "$inject_out" --updater-source "$updater_src"
inject_list="$(unzip -Z1 "${inject_out}/inject-plugin-2.0.0.zip")"
assert_contains "$inject_list" "inject-plugin/inc/updater/bootstrap.php" "release zip contains injected updater bootstrap.php"
assert_contains "$inject_list" "inject-plugin/inc/updater/class-updater.php" "release zip contains the updater payload"
assert_contains "$inject_list" "inject-plugin/inc/updater-config.php" "release zip keeps product-owned updater config"
inject_extract="${WORKDIR}/inject-extract"
mkdir -p "$inject_extract"
unzip -q "${inject_out}/inject-plugin-2.0.0.zip" -d "$inject_extract"
assert_contains "$(cat "${inject_extract}/inject-plugin/inc/updater/bootstrap.php")" "1.2.3" "injected bootstrap.php is stamped with the updater version"
assert_not_contains "$(cat "${inject_extract}/inject-plugin/inc/updater/bootstrap.php")" "0.0.0-wordpress-product-updater" "injected bootstrap.php has no updater placeholder"
assert_contains "$(cat "${inject_extract}/inject-plugin/inject-plugin.php")" "Version: 2.0.0" "product version is still stamped when the updater is injected"
assert_not_file "${inject_plugin}/inc/updater/bootstrap.php" "build injection does not rewrite the product working tree"

env_inject_out="${WORKDIR}/inject-env-out"
assert_ok "build forwards WP_UPDATER_SOURCE for updater injection" \
  env WP_UPDATER_SOURCE="$updater_src" "$BUILD" --repo "$inject_plugin" --version 2.0.1 --out-dir "$env_inject_out"
env_inject_list="$(unzip -Z1 "${env_inject_out}/inject-plugin-2.0.1.zip")"
assert_contains "$env_inject_list" "inject-plugin/inc/updater/bootstrap.php" "WP_UPDATER_SOURCE injection writes bootstrap.php into the zip"

skip_out="${skip_plugin}/dist"
assert_ok "build skips updater injection when UPDATER_VERSION is omitted" \
  "$BUILD" --repo "$skip_plugin" --version 1.0.0 --out-dir "$skip_out"
skip_list="$(unzip -Z1 "${skip_out}/skip-updater-1.0.0.zip")"
assert_not_contains "$skip_list" "inc/updater/bootstrap.php" "zip has no updater drop-in when UPDATER_VERSION is omitted"

bad_dest_plugin="${WORKDIR}/bad-dest-plugin"
write_plugin_fixture "$bad_dest_plugin" "bad-dest" "0.0.0-bad-dest" "readme.txt"
cat >"${bad_dest_plugin}/.release.env" <<'EOF'
SLUG=bad-dest
DEV_VERSION_PLACEHOLDER=0.0.0-bad-dest
UPDATER_VERSION=1.2.3
UPDATER_DEST=../outside
EOF
assert_fail "build rejects UPDATER_DEST path traversal" \
  "$BUILD" --repo "$bad_dest_plugin" --version 1.0.0 --out-dir "${bad_dest_plugin}/dist" --updater-source "$updater_src"

# Help exits 0
assert_ok "build --help exits 0" "$BUILD" --help
assert_ok "sync --help exits 0" "$SYNC" --help
assert_ok "sync-updater --help exits 0" "$SYNC_UPDATER" --help

# ---------------------------------------------------------------------------
# Workflow contract: callers must be able to start the reusable workflow
# ---------------------------------------------------------------------------

release_workflow="${ROOT}/.github/workflows/release.yml"
action_yml="${ROOT}/.github/actions/build-release/action.yml"
release_workflow_text="$(cat "$release_workflow")"
action_yml_text="$(cat "$action_yml")"

assert_not_contains "$release_workflow_text" "job.workflow_repository" "release workflow does not use invalid job.workflow_repository"
assert_not_contains "$release_workflow_text" "job.workflow_sha" "release workflow does not use invalid job.workflow_sha"
assert_not_contains "$release_workflow_text" "contents: write" "release workflow does not request contents: write"
assert_contains "$release_workflow_text" "contents: read" "release workflow requests contents: read"
assert_contains "$release_workflow_text" "actions: write" "release workflow requests actions: write"
assert_contains "$release_workflow_text" "laubsterboy/wp-release-tools/.github/actions/build-release@v1" "release workflow calls the published composite action"
assert_contains "$action_yml_text" "required: false" "composite action version input is optional"
assert_contains "$action_yml_text" "bundle_sha256_path" "composite action exposes bundle_sha256_path"
assert_contains "$action_yml_text" "artifact" "composite action exposes artifact"
assert_contains "$action_yml_text" 'github.action_path }}/../../..' "composite action invokes scripts through github.action_path"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if [[ "$FAIL" -ne 0 ]]; then
  exit 1
fi
