# shellcheck shell=bash
# Shared helpers for wp-build-release, wp-sync-updater, and
# wp-sync-release-to-backup.
# Source this file. Do not execute it.

# Guard against accidental execution.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "release-lib.sh is a library. Source it from another script." >&2
  exit 1
fi

release_log() {
  printf '%s\n' "$*"
}

release_warn() {
  printf 'warning: %s\n' "$*" >&2
}

release_error() {
  printf 'error: %s\n' "$*" >&2
}

release_die() {
  release_error "$*"
  exit 1
}

release_require_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    release_error "Required command not found: ${cmd}"
    return 1
  fi
}

release_normalize_version() {
  local raw="$1"
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"
  if [[ "$raw" == v* || "$raw" == V* ]]; then
    raw="${raw#v}"
    raw="${raw#V}"
  fi
  printf '%s\n' "$raw"
}

release_assert_semver() {
  local version="$1"
  # SemVer 2.0.0: MAJOR.MINOR.PATCH, optional pre-release and build metadata.
  local re='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'
  if [[ ! "$version" =~ $re ]]; then
    release_error "Not a valid SemVer version: ${version}"
    release_error "Use MAJOR.MINOR.PATCH, optional leading v, for example 1.10.0 or v1.10.0."
    return 1
  fi
}

release_assert_slug() {
  local slug="$1"
  local re='^[a-z0-9][a-z0-9_-]*$'
  if [[ ! "$slug" =~ $re ]]; then
    release_error "Invalid slug: ${slug}"
    release_error "Use a lowercase WordPress slug (letters, numbers, hyphens, underscores)."
    return 1
  fi
}

# GitHub owner/repo slug, or an explicit https:// or file:// URL.
release_assert_updater_repo() {
  local repo="$1"
  local slug_re='^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9._-]+$'
  local url_re='^(https://|file://)[^[:space:][:cntrl:]]+$'

  if [[ -z "$repo" ]]; then
    release_error "UPDATER_REPO is empty."
    return 1
  fi
  if [[ "$repo" =~ $slug_re ]]; then
    return 0
  fi
  if [[ "$repo" =~ $url_re ]]; then
    return 0
  fi
  release_error "Invalid UPDATER_REPO: ${repo}"
  release_error "Use owner/repo, an https:// URL, or a file:// URL."
  return 1
}

# Safe relative path: non-empty, no leading slash, no .. segments.
release_assert_safe_relative_path() {
  local path="$1"
  local remaining segment

  if [[ -z "$path" ]]; then
    release_error "Path is empty."
    return 1
  fi
  if [[ "$path" == /* ]]; then
    release_error "Path must be relative (no leading /): ${path}"
    return 1
  fi
  if [[ "$path" == *\\* ]]; then
    release_error "Path must not contain backslashes: ${path}"
    return 1
  fi

  remaining="$path"
  while [[ -n "$remaining" ]]; do
    segment="${remaining%%/*}"
    if [[ "$segment" == "$remaining" ]]; then
      remaining=""
    else
      remaining="${remaining#*/}"
    fi
    if [[ -z "$segment" || "$segment" == "." || "$segment" == ".." ]]; then
      release_error "Unsafe relative path: ${path}"
      release_error "Use a non-empty relative path without '.' or '..' segments."
      return 1
    fi
  done
}

release_assert_updater_dest() {
  local dest="$1"
  if ! release_assert_safe_relative_path "$dest"; then
    release_error "Invalid UPDATER_DEST: ${dest}"
    return 1
  fi
}

# Convert UPDATER_REPO to a git clone URL. Slugs become GitHub HTTPS URLs.
release_updater_clone_url() {
  local repo="$1"
  if [[ "$repo" == https://* || "$repo" == file://* ]]; then
    printf '%s\n' "$repo"
  else
    printf 'https://github.com/%s.git\n' "$repo"
  fi
}

release_is_valid_env_key() {
  local key="$1"
  local re='^[A-Za-z_][A-Za-z0-9_]*$'
  [[ "$key" =~ $re ]]
}

# Strip a single pair of matching surrounding quotes. Unmatched quotes fail.
release_strip_optional_quotes() {
  local value="$1"
  local first last
  if [[ -z "$value" ]]; then
    printf '%s' "$value"
    return 0
  fi
  first="${value:0:1}"
  last="${value: -1}"
  if [[ "$first" == '"' || "$first" == "'" ]]; then
    if [[ "$last" != "$first" || ${#value} -lt 2 ]]; then
      return 1
    fi
    value="${value:1:${#value}-2}"
    # Reject nested unmatched quote of the same type at the ends only;
    # interior quotes are kept as literal content.
  elif [[ "$last" == '"' || "$last" == "'" ]]; then
    return 1
  fi
  printf '%s' "$value"
}

# Parse KEY=VALUE lines from a .release.env file without source or eval.
# Sets RELEASE_CFG_* variables for known keys. Unknown valid keys are ignored.
# Invalid keys, unmatched quotes, and malformed lines fail the parse.
release_parse_env_file() {
  local file="$1"
  local line key value lineno=0
  local trimmed
  local updater_repo_set=0
  local updater_dest_set=0
  local updater_version_normalized

  RELEASE_CFG_SLUG=""
  RELEASE_CFG_DEV_VERSION_PLACEHOLDER=""
  RELEASE_CFG_PUBLISH_GITHUB_RELEASE="false"
  RELEASE_CFG_ALLOW_PRIVATE_GITHUB_RELEASE="false"
  RELEASE_CFG_UPDATER_REPO="laubsterboy/wordpress-product-updater"
  RELEASE_CFG_UPDATER_VERSION=""
  RELEASE_CFG_UPDATER_DEST="inc/updater"

  if [[ ! -f "$file" ]]; then
    release_error "Missing release config: ${file}"
    return 1
  fi

  while IFS= read -r line || [[ -n "$line" ]]; do
    lineno=$((lineno + 1))
    # Strip CR from CRLF files and surrounding whitespace.
    line="${line%$'\r'}"
    trimmed="${line#"${line%%[![:space:]]*}"}"
    trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"

    if [[ -z "$trimmed" ]]; then
      continue
    fi
    if [[ "$trimmed" == \#* ]]; then
      continue
    fi

    if [[ "$trimmed" != *=* ]]; then
      release_error "${file}:${lineno}: expected KEY=VALUE, got: ${trimmed}"
      return 1
    fi

    key="${trimmed%%=*}"
    value="${trimmed#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    key="${key#"${key%%[![:space:]]*}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"

    if ! release_is_valid_env_key "$key"; then
      release_error "${file}:${lineno}: invalid key: ${key}"
      return 1
    fi

    if ! value="$(release_strip_optional_quotes "$value")"; then
      release_error "${file}:${lineno}: unmatched quotes for ${key}"
      return 1
    fi

    case "$key" in
      SLUG)
        RELEASE_CFG_SLUG="$value"
        ;;
      DEV_VERSION_PLACEHOLDER)
        RELEASE_CFG_DEV_VERSION_PLACEHOLDER="$value"
        ;;
      PUBLISH_GITHUB_RELEASE)
        RELEASE_CFG_PUBLISH_GITHUB_RELEASE="$value"
        ;;
      ALLOW_PRIVATE_GITHUB_RELEASE)
        RELEASE_CFG_ALLOW_PRIVATE_GITHUB_RELEASE="$value"
        ;;
      UPDATER_REPO)
        RELEASE_CFG_UPDATER_REPO="$value"
        updater_repo_set=1
        ;;
      UPDATER_VERSION)
        RELEASE_CFG_UPDATER_VERSION="$value"
        ;;
      UPDATER_DEST)
        RELEASE_CFG_UPDATER_DEST="$value"
        updater_dest_set=1
        ;;
      *)
        release_warn "${file}:${lineno}: ignoring unknown key ${key}"
        ;;
    esac
  done <"$file"

  if [[ -z "$RELEASE_CFG_SLUG" ]]; then
    release_error "${file}: missing required key SLUG"
    return 1
  fi
  if [[ -z "$RELEASE_CFG_DEV_VERSION_PLACEHOLDER" ]]; then
    release_error "${file}: missing required key DEV_VERSION_PLACEHOLDER"
    return 1
  fi

  if ! release_assert_slug "$RELEASE_CFG_SLUG"; then
    return 1
  fi

  case "$RELEASE_CFG_PUBLISH_GITHUB_RELEASE" in
    true|TRUE|True|1|yes|YES)
      RELEASE_CFG_PUBLISH_GITHUB_RELEASE="true"
      ;;
    false|FALSE|False|0|no|NO|"")
      RELEASE_CFG_PUBLISH_GITHUB_RELEASE="false"
      ;;
    *)
      release_error "${file}: PUBLISH_GITHUB_RELEASE must be true or false"
      return 1
      ;;
  esac

  case "$RELEASE_CFG_ALLOW_PRIVATE_GITHUB_RELEASE" in
    true|TRUE|True|1|yes|YES)
      RELEASE_CFG_ALLOW_PRIVATE_GITHUB_RELEASE="true"
      ;;
    false|FALSE|False|0|no|NO|"")
      RELEASE_CFG_ALLOW_PRIVATE_GITHUB_RELEASE="false"
      ;;
    *)
      release_error "${file}: ALLOW_PRIVATE_GITHUB_RELEASE must be true or false"
      return 1
      ;;
  esac

  if [[ "$updater_repo_set" -eq 1 && -z "$RELEASE_CFG_UPDATER_REPO" ]]; then
    RELEASE_CFG_UPDATER_REPO="laubsterboy/wordpress-product-updater"
  fi
  if ! release_assert_updater_repo "$RELEASE_CFG_UPDATER_REPO"; then
    release_error "${file}: invalid UPDATER_REPO"
    return 1
  fi

  if [[ -n "$RELEASE_CFG_UPDATER_VERSION" ]]; then
    updater_version_normalized="$(release_normalize_version "$RELEASE_CFG_UPDATER_VERSION")"
    if ! release_assert_semver "$updater_version_normalized"; then
      release_error "${file}: UPDATER_VERSION must be SemVer (optional leading v)"
      return 1
    fi
  fi

  if [[ "$updater_dest_set" -eq 1 ]]; then
    RELEASE_CFG_UPDATER_DEST="${RELEASE_CFG_UPDATER_DEST%/}"
  fi
  if ! release_assert_updater_dest "$RELEASE_CFG_UPDATER_DEST"; then
    release_error "${file}: invalid UPDATER_DEST"
    return 1
  fi
}

release_load_config() {
  local repo="$1"
  release_parse_env_file "${repo}/.release.env"
}

# Print the SHA-256 hex digest of a file.
release_sha256_compute() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{ print $1 }'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{ print $1 }'
  else
    release_error "sha256sum or shasum is required to compute a checksum."
    return 1
  fi
}

# Write a GNU sha256sum checksum (two spaces, basename only) next to the file.
release_sha256_write() {
  local file="$1"
  local checksum="$2"
  local dir base
  dir="$(cd "$(dirname "$file")" && pwd)"
  base="$(basename "$file")"
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$dir" && sha256sum "$base") >"$checksum"
  elif command -v shasum >/dev/null 2>&1; then
    (cd "$dir" && shasum -a 256 "$base") >"$checksum"
  else
    release_error "sha256sum or shasum is required to write the checksum."
    return 1
  fi
}

release_sha256_check() {
  local checksum="$1"
  local dir base
  dir="$(cd "$(dirname "$checksum")" && pwd)"
  base="$(basename "$checksum")"
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$dir" && sha256sum -c "$base")
  elif command -v shasum >/dev/null 2>&1; then
    (cd "$dir" && shasum -a 256 -c "$base")
  else
    release_error "sha256sum or shasum is required to verify the checksum."
    return 1
  fi
}

release_require_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    return 0
  fi
  if command -v shasum >/dev/null 2>&1; then
    return 0
  fi
  release_error "sha256sum or shasum is required."
  return 1
}

# Return 0 when the file looks like text (no NUL bytes in the first 8KiB).
release_is_text_file() {
  local file="$1"
  if [[ ! -f "$file" || -L "$file" ]]; then
    return 1
  fi
  if LC_ALL=C grep -Iq . "$file" 2>/dev/null; then
    return 0
  fi
  # Empty files are treated as text so a placeholder-only empty file is still scanned.
  if [[ ! -s "$file" ]]; then
    return 0
  fi
  return 1
}

release_github_output() {
  local key="$1"
  local value="$2"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf '%s=%s\n' "$key" "$value" >>"$GITHUB_OUTPUT"
  fi
}
