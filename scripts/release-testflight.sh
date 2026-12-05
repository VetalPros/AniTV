#!/usr/bin/env bash
#
# Builds a signed tvOS archive, exports it for App Store Connect and uploads it to TestFlight.
#
#   1. put the team in Config/Local.xcconfig (gitignored):  DEVELOPMENT_TEAM = ABCDE12345
#   2. sign in with that team in Xcode → Settings → Accounts
#   3. export credentials in the shell (never in the repository):
#        APPLE_API_KEY_ID=XXXXXXXXXX
#        APPLE_API_ISSUER=00000000-0000-0000-0000-000000000000
#        APPLE_P8_PATH=~/private_keys/AuthKey_XXXXXXXXXX.p8     # optional, default location otherwise
#      or, for the personal route:
#        APPLE_ID=you@example.com  APPLE_APP_PASSWORD=abcd-efgh-ijkl-mnop
#   4. ./scripts/release-testflight.sh
#
# Useful knobs:
#   BUILD_NUMBER=202611271930   build number to use (default: UTC yyyymmddHHMM)
#   UPLOAD=0                    do everything except the upload
#   VALIDATE=0                  skip the pre-upload validation
#   UPLOAD_VIA=xcode            upload through the Apple ID signed into Xcode instead of altool; no
#                               credentials needed. This is the default when none are in the environment
#   UPLOAD_VIA=apikey           archive and export with Config/ExportOptions-apikey.plist and upload with the
#                               API key; the default when APPLE_API_KEY_ID is set. Needs no Xcode account at all
#   UPLOAD_VIA=altool           force the credential route even if the environment has no key (it will fail)
#
# See docs/RELEASE.md for what has to exist on the App Store Connect side first.

set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
ARCHIVE="$ROOT/.build/AniTV.xcarchive"
EXPORT_DIR="$ROOT/.build/export"

fail() {
	echo "error: $*" >&2
	exit 1
}

[[ -f Config/Local.xcconfig ]] ||
	fail "Config/Local.xcconfig is missing; it must set DEVELOPMENT_TEAM (see docs/RELEASE.md)"
command -v xcodegen >/dev/null || fail "xcodegen is not installed (brew install xcodegen)"

MARKETING_VERSION="$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)"
[[ -n "$MARKETING_VERSION" ]] || fail "could not read MARKETING_VERSION from project.yml"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"

echo "==> AniTV ${MARKETING_VERSION} (${BUILD_NUMBER})"

echo "==> generating the project"
xcodegen generate

# Which route carries the archive to App Store Connect — decided before the archive, because it also
# decides how the archive itself is signed:
#   apikey — sign the archive and export with the explicit signature of Config/ExportOptions-apikey.plist,
#            then validate and upload with an App Store Connect API key. Needs no account in Xcode at all:
#            the distribution certificate and the profile are issued through the API once (docs/RELEASE.md §2).
#   altool — archive and export with automatic signing (Xcode's account supplies the certificate), then
#            validate and upload with credentials from the environment: an API key, or an Apple ID plus an
#            app-specific password.
#   xcode  — hand the archive to the Apple ID signed into Xcode with `destination = upload`. No secret of
#            any kind, but it needs that account on this Mac.
# The default follows the environment: an API key means apikey, an Apple ID means altool, nothing means xcode.
UPLOAD_VIA="${UPLOAD_VIA:-}"
if [[ -z "$UPLOAD_VIA" ]]; then
	if [[ -n "${APPLE_API_KEY_ID:-}" ]]; then
		UPLOAD_VIA=apikey
	elif [[ -n "${APPLE_ID:-}" ]]; then
		UPLOAD_VIA=altool
	else
		UPLOAD_VIA=xcode
	fi
fi

# With no account in Xcode, `CODE_SIGN_STYLE: Automatic` cannot resolve anything — not even for the
# archive. The apikey route therefore signs the archive explicitly, with the names the export already
# uses: replace the profile or the certificate in Config/ExportOptions-apikey.plist and both steps follow.
if [[ "$UPLOAD_VIA" == "apikey" ]]; then
	PROFILE="$(/usr/libexec/PlistBuddy \
		-c "Print :provisioningProfiles:tv.anitv.client" Config/ExportOptions-apikey.plist)" ||
		fail "Config/ExportOptions-apikey.plist names no provisioning profile for tv.anitv.client"
	IDENTITY="$(/usr/libexec/PlistBuddy \
		-c "Print :signingCertificate" Config/ExportOptions-apikey.plist)" ||
		fail "Config/ExportOptions-apikey.plist names no signingCertificate"
	TEAM="$(sed -n 's/^ *DEVELOPMENT_TEAM *= *\(.*[^ ]\) *$/\1/p' Config/Local.xcconfig | head -1)"
	[[ -n "$TEAM" ]] || fail "Config/Local.xcconfig does not set DEVELOPMENT_TEAM"
	SIGNING=(
		CODE_SIGN_STYLE=Manual
		CODE_SIGN_IDENTITY="$IDENTITY"
		PROVISIONING_PROFILE_SPECIFIER="$PROFILE"
		DEVELOPMENT_TEAM="$TEAM"
	)
	echo "==> archiving with explicit signing (profile \"$PROFILE\", identity \"$IDENTITY\")"
else
	SIGNING=(-allowProvisioningUpdates)
fi

echo "==> archiving"
rm -rf "$ARCHIVE"
xcodebuild archive \
	-project AniTV.xcodeproj \
	-scheme AniTV \
	-configuration Release \
	-destination 'generic/platform=tvOS' \
	-archivePath "$ARCHIVE" \
	"${SIGNING[@]}" \
	BUILD_NUMBER="$BUILD_NUMBER" \
	| tail -5

if [[ "$UPLOAD_VIA" == "xcode" && "${UPLOAD:-1}" != "0" ]]; then
	echo "==> uploading through Xcode's Apple ID (destination = upload, no credentials)"
	UPLOAD_OPTIONS="$ROOT/.build/ExportOptions-upload.plist"
	sed 's|<string>export</string>|<string>upload</string>|' Config/ExportOptions.plist >"$UPLOAD_OPTIONS"
	rm -rf "$EXPORT_DIR"
	xcodebuild -exportArchive \
		-archivePath "$ARCHIVE" \
		-exportOptionsPlist "$UPLOAD_OPTIONS" \
		-exportPath "$EXPORT_DIR" \
		-allowProvisioningUpdates \
		| tail -5
	echo "==> uploaded build $BUILD_NUMBER"
	exit 0
fi

if [[ "$UPLOAD_VIA" == "apikey" ]]; then
	echo "==> exporting with the explicitly signed profile (no Xcode account involved)"
	rm -rf "$EXPORT_DIR"
	xcodebuild -exportArchive \
		-archivePath "$ARCHIVE" \
		-exportOptionsPlist Config/ExportOptions-apikey.plist \
		-exportPath "$EXPORT_DIR" \
		| tail -5
else
	echo "==> exporting for App Store Connect"
	rm -rf "$EXPORT_DIR"
	xcodebuild -exportArchive \
		-archivePath "$ARCHIVE" \
		-exportOptionsPlist Config/ExportOptions.plist \
		-exportPath "$EXPORT_DIR" \
		-allowProvisioningUpdates \
		| tail -5
fi

IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.ipa' | head -1)"
[[ -n "$IPA" ]] || fail "the export produced no .ipa in $EXPORT_DIR"
echo "==> exported $IPA"

# A dry run needs no credentials: archive + export are local operations (signing goes through Xcode's
# account, not altool). Only validation and the upload talk to App Store Connect.
if [[ "${UPLOAD:-1}" == "0" && "${VALIDATE:-1}" == "0" ]]; then
	echo "==> UPLOAD=0 VALIDATE=0: local pipeline only, leaving the package in $EXPORT_DIR"
	exit 0
fi

# Credentials come from the environment; nothing here is ever written to the repository.
if [[ -n "${APPLE_API_KEY_ID:-}" && -n "${APPLE_API_ISSUER:-}" ]]; then
	AUTH=(--apiKey "$APPLE_API_KEY_ID" --apiIssuer "$APPLE_API_ISSUER")
	[[ -n "${APPLE_P8_PATH:-}" ]] && AUTH+=(--p8-file-path "$APPLE_P8_PATH")
	echo "==> authenticating with an App Store Connect API key"
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_APP_PASSWORD:-}" ]]; then
	AUTH=(-u "$APPLE_ID" -p "$APPLE_APP_PASSWORD")
	echo "==> authenticating as $APPLE_ID with an app-specific password"
else
	fail "no credentials: set APPLE_API_KEY_ID + APPLE_API_ISSUER (preferred) or APPLE_ID + APPLE_APP_PASSWORD, or use UPLOAD_VIA=xcode to upload through Xcode's Apple ID"
fi

if [[ "${VALIDATE:-1}" != "0" ]]; then
	echo "==> validating the package"
	xcrun altool --validate-app -f "$IPA" -t appletvos "${AUTH[@]}"
fi

if [[ "${UPLOAD:-1}" == "0" ]]; then
	echo "==> UPLOAD=0: leaving the package in $EXPORT_DIR"
	exit 0
fi

echo "==> uploading to TestFlight"
xcrun altool --upload-app -f "$IPA" -t appletvos "${AUTH[@]}"

cat <<'DONE'

Uploaded. Next:
  1. wait for the build to finish processing in App Store Connect → TestFlight;
  2. answer export compliance only if the build says it is missing (ITSAppUsesNonExemptEncryption is set);
  3. add yourself under Internal Testing and install through the TestFlight app on the Apple TV.

Builds expire after 90 days — re-run this script when TestFlight says "build expired".
DONE
