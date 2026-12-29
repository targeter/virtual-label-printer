#!/usr/bin/env bash

set -euo pipefail

fail() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

if [[ "$#" -ne 1 || "${1:-}" == "--help" ]]; then
  printf 'Usage: CODESIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=profile %s v1.2.3\n' "$0"
  if [[ "${1:-}" == "--help" ]]; then
    exit 0
  fi
  exit 2
fi

tag="$1"
if [[ ! "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  fail "Use a release tag in vMAJOR.MINOR.PATCH format."
fi

root_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root_dir"
tag_ref="refs/tags/$tag"
tag_object="$(git rev-parse --verify --quiet "$tag_ref")" || fail "Local tag $tag does not exist."
commit="$(git rev-parse --verify --quiet "$tag_object^{commit}")" || fail "Tag $tag must point to a commit."
[[ "$(git rev-parse --is-shallow-repository)" == false ]] ||
  fail "Fetch the full Git history to calculate the build number."
build_number="$(git rev-list --first-parent --count "$commit")"

origin="$(git remote get-url origin)" || fail "Configure a GitHub origin remote."
if [[ ! "$origin" =~ ^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$ ]]; then
  fail "The origin remote must be a github.com repository."
fi
repo="${BASH_REMATCH[2]%.git}"

[[ "${CODESIGN_IDENTITY:-}" == "Developer ID Application: "* ]] ||
  fail "Set CODESIGN_IDENTITY to the full Developer ID Application identity name."
[[ -n "${NOTARY_PROFILE:-}" ]] || fail "Set NOTARY_PROFILE to your notarytool Keychain profile."
command -v gh >/dev/null || fail "Install GitHub CLI and sign in with gh auth login."
identities="$(security find-identity -v -p codesigning)"
if ! grep -Fq "\"$CODESIGN_IDENTITY\"" <<< "$identities"; then
  fail "The Developer ID Application identity and private key must be available in your Keychain."
fi
xcrun --find notarytool >/dev/null || fail "Select an Xcode installation with notarytool."

verify_remote_tag() {
  local remote_tag
  remote_tag="$(gh api --hostname github.com "repos/$repo/git/ref/tags/$tag" --jq .object.sha)" ||
    fail "Could not read $tag from $repo. Check gh authentication and push the local tag."
  [[ "$tag_object" == "$remote_tag" ]] || fail "Local and GitHub tags differ for $tag."
}

verify_remote_tag
if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  fail "A release for $tag already exists in $repo."
fi

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/virtual-label-printer-release.XXXXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
source_dir="$work_dir/source"
mkdir "$source_dir"
git archive "$commit" | tar -xf - -C "$source_dir"
[[ -x "$source_dir/scripts/package-macos.sh" ]] || fail "Tag $tag is missing scripts/package-macos.sh."
mkdir -p "$source_dir/dist"

printf 'Building %s from %s for %s\n' "$tag" "$commit" "$repo"
swift test --package-path "$source_dir"
RELEASE_VERSION="${tag#v}" RELEASE_BUILD_NUMBER="$build_number" CODESIGN_IDENTITY="$CODESIGN_IDENTITY" \
  "$source_dir/scripts/package-macos.sh"

app_name="Virtual Label Printer.app"
tag_dist="$source_dir/dist"
app_path="$tag_dist/$app_name"
plist="$app_path/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" == "${tag#v}" &&
   "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")" == "$build_number" ]] ||
  fail "The packaged app version does not match $tag and build $build_number. Use a tag with the updated packager."
codesign --verify --deep --strict "$app_path"

printf 'Submitting %s for Apple notarization.\n' "$tag"
notary_result="$work_dir/notary-result.plist"
if ! xcrun notarytool submit "$tag_dist/Virtual Label Printer.zip" \
  --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$notary_result"; then
  cat "$notary_result" >&2
  fail "Notarization submission or waiting failed."
fi
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :status' "$notary_result")" != "Accepted" ]]; then
  cat "$notary_result" >&2
  fail "Apple did not accept the app. Use the submission ID with notarytool log."
fi
xcrun stapler staple "$app_path"

archive_name="VirtualLabelPrinter-$tag.zip"
archive="$work_dir/$archive_name"
ditto -c -k --sequesterRsrc --keepParent "$app_path" "$archive"
ditto -x -k "$archive" "$work_dir/verify"
codesign --verify --deep --strict "$work_dir/verify/$app_name"
xcrun stapler validate "$work_dir/verify/$app_name"

mkdir -p "$root_dir/dist"
release_zip="$root_dir/dist/$archive_name"
mv -f "$archive" "$release_zip"
printf 'Verified release ZIP: %s\n' "$release_zip"

verify_remote_tag
gh release create "$tag" "$release_zip" --repo "$repo" --verify-tag --draft --generate-notes
