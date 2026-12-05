# Releasing to TestFlight

Everything that has to be true before a build can be installed by a tester through the TestFlight app.
Written after the project moved from a free Apple ID to a paid Developer Program membership (ADR 0033).

Two sides to it: **Apple's side** (only the account holder can do it) and **this repository's side**
(`scripts/release-testflight.sh` and the files it uses).

---

## 0. The loop, in order

Run all five steps; a build is not delivered until step 5.

1. **Gates on the merged tree** — `swift test --package-path AniLibertyKit`, the simulator build,
   `swiftformat --lint .`, `swiftlint --strict`. Red gates do not get a build.
2. **Commit and push.**
3. **Upload** — credentials from the environment, never from the repository:

   ```bash
   set -a && . ~/.config/anitv/appstoreconnect.env && set +a
   ./scripts/release-testflight.sh
   ```

4. **Wait for Apple**, and mean it: `PROCESSING` does not mean delivered. Re-run until the build reads `VALID`.

   ```bash
   python3 scripts/asc.py builds
   ```

5. **Record it** — the build number and the commit it was archived from go into `docs/PROJECT_MEMORY.md`,
   then the owner is told the number.

Step 3 happens only when the owner explicitly asks for a build (ADR 0053): a finished feature, a fix that
"needs checking on the television", or the end of a session are not permission by themselves. Steps 4 and 5 are
always allowed for a build that is already uploaded — asking Apple what it thinks costs nothing. The App Store
Connect record, the testers and the agreements are the owner's.

---

## 1. Apple's side, once

| # | Where | What | Notes |
| --- | --- | --- | --- |
| 1 | developer.apple.com → Membership | The paid team is active; note its **Team ID** | The free "Personal Team" is a *different* team. If the ID changed, update `Config/Local.xcconfig` |
| 2 | Xcode → Settings → Accounts | Sign in with the paid Apple ID | `-allowProvisioningUpdates` can then create certificates and profiles |
| 3 | Certificates, Identifiers & Profiles → Identifiers | App ID **`tv.anitv.client`** with the **Keychain Sharing** capability | The entitlement `keychain-access-groups` lives in `App/AniTV.entitlements`; without the capability the profile will not match |
| 4 | App Store Connect → Agreements | Accept the **Free Apps** agreement | A build is refused until the agreements are in place |
| 5 | App Store Connect → My Apps → **+** | New app: platform **tvOS**, name, primary language **Russian**, **SKU** (any unique string), bundle ID `tv.anitv.client` | The bundle ID cannot be changed later without a new app record |
| 6 | App Information | Category, **age rating** (the catalogue is 18+, so 17+), privacy policy URL, support URL | TestFlight shows the rating to testers |
| 7 | App Privacy | "Data Not Collected" plus the note that the app talks to a third-party API itself | Matches `App/Resources/PrivacyInfo.xcprivacy` |
| 8 | App Store Connect → Users and Access | Add internal testers (up to 100) | Internal builds need **no** beta review |

Before the first external build: fill "What to test" and a contact address, and be ready for the **beta
review** — external testing is reviewed by Apple, internal testing is not.

---

## 2. This repository's side

| File | Why it exists |
| --- | --- |
| `App/Resources/PrivacyInfo.xcprivacy` | Declares the only required-reason API the app uses (`UserDefaults`, reason `CA92.1`). Missing it is a delivery warning and a review question |
| `project.yml` → `ITSAppUsesNonExemptEncryption: false` | The app uses HTTPS only; this answers export compliance once instead of on every upload |
| `project.yml` → `CURRENT_PROJECT_VERSION: $(BUILD_NUMBER)` | TestFlight refuses a build number that was already used for the same marketing version |
| `Config/Base.xcconfig` → `BUILD_NUMBER = 1` | Fallback for plain local builds; the release script overrides it |
| `Config/ExportOptions.plist` | `method: app-store-connect`, automatic signing, symbols uploaded, build number left alone |
| `scripts/release-testflight.sh` | Generates, archives, exports, validates and uploads |

### Credentials

Nothing is stored in the repository. Either an **App Store Connect API key** (preferred):

```bash
export APPLE_API_KEY_ID=XXXXXXXXXX
export APPLE_API_ISSUER=00000000-0000-0000-0000-000000000000
export APPLE_P8_PATH=~/private_keys/AuthKey_XXXXXXXXXX.p8   # optional if it lives in the default place
```

or the Apple ID plus an **app-specific password**:

```bash
export APPLE_ID=you@example.com
export APPLE_APP_PASSWORD=abcd-efgh-ijkl-mnop
```

### The run

```bash
./scripts/release-testflight.sh                 # archive + export + validate + upload
UPLOAD=0 ./scripts/release-testflight.sh        # stop after the export, inspect the package
BUILD_NUMBER=202611271930 ./scripts/release-testflight.sh
```

### Three routes to Apple

| Route | What it needs | What it does |
| --- | --- | --- |
| `apikey` (default when `APPLE_API_KEY_ID` is set) | an API key **and** a distribution certificate with its private key in the login keychain, **and** the profile `AniTV App Store` installed (see below) | archives *and* exports with `Config/ExportOptions-apikey.plist` (manual signing, no account), then `altool --validate-app` and `--upload-app` |
| `altool` (default with an Apple ID) | an Apple ID plus an app-specific password in the environment; the certificate comes from Xcode's account | exports with automatic signing, then validates and uploads |
| `xcode` (default without credentials) | only the Apple ID that is signed into Xcode on this Mac | one `xcodebuild -exportArchive` with `destination = upload`; no secret is read at all |

```bash
./scripts/release-testflight.sh                     # picks the route from the environment
UPLOAD_VIA=xcode ./scripts/release-testflight.sh    # force the no-secret route
UPLOAD_VIA=apikey ./scripts/release-testflight.sh   # force the accountless route
```

The `xcode` route was verified on 2026-11-28 with build `202611282049` — *"Upload succeeded"* in
`.build/release-upload.log`. Use it when the key material is not at hand.

### When Xcode has no account

Measured on 2026-11-30, after two successful uploads through the `xcode` route the same day: Xcode lost its
Apple ID, and every route that leaned on it stopped with **`error: exportArchive No Accounts`** — and behind
it, **`No "iOS Distribution" signing certificate ... with a private key was found`**, because the keychain
held only a development identity.

Measured again on 2026-12-06: with no account in Xcode the archive does not get through either, because
`CODE_SIGN_STYLE: Automatic` comes from `project.yml` and there is nobody to resolve it —
`No Accounts` and `No profiles for 'tv.anitv.client' were found` at the archive step. So an accountless run
needs explicit signing from start to finish: the `apikey` route now passes `CODE_SIGN_STYLE=Manual` with the
certificate and profile named in `Config/ExportOptions-apikey.plist` (and the team from
`Config/Local.xcconfig`) to `xcodebuild archive` itself, and signs the export the same way.

The `apikey` route does not need the account, but it needs two things that Xcode would otherwise fetch
itself. Both were issued through the App Store Connect API with the same `.p8`:

```bash
# 1. a distribution certificate (POST /v1/certificates, certificateType = DISTRIBUTION) for a CSR
#    generated here, imported into the login keychain together with its private key;
# 2. a profile for tv.anitv.client (POST /v1/profiles, profileType = TVOS_APP_STORE) that lists that
#    certificate, written to ~/Library/MobileDevice/Provisioning Profiles/<UUID>.mobileprovision.
```

Both live on this Mac only and are not secrets to store: the certificate is public, its private key is in
the keychain, and the profile is a signed file Apple can re-issue at any time. The names the export refers
to — certificate `Apple Distribution`, profile `AniTV App Store` — are in `Config/ExportOptions-apikey.plist`;
if either is replaced, change that file rather than the script.

Rotate before they expire (`2027-11-30` for the certificate issued that day): the export fails with
`Provisioning profile ... doesn't include signing certificate` when the profile and the certificate drift
apart, which is a name mismatch to fix in Apple's portal or by re-running the two API calls above.

After the upload, the build appears in App Store Connect → TestFlight within minutes to an hour. Add
yourself to a group, install the TestFlight app on the Apple TV, sign in with the same Apple ID.

To see whether the upload was accepted without waiting for the UI:

```bash
python3 scripts/asc.py builds                # every recent build with its processing state
python3 scripts/asc.py certificates          # what the team holds, and when it expires
```

`scripts/asc.py` signs its own ES256 token with the `.p8`, so it needs `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`
and the key at `APPLE_P8_PATH` (default `~/private_keys/AuthKey_<key id>.p8`). It reads the same environment as
the release script, and it also issues the certificate and profile of the accountless route below
(`certificate`, `profile`).

`processingState` is what "has Apple finished with the package" means: `PROCESSING` turns into `VALID` within
minutes to an hour, and `INVALID` carries a message in App Store Connect. Do not reach for
`xcrun altool --build-status` — it wants a `--delivery-id` from the upload, which the Xcode route does not print.

### Installing on a device directly

The Apple TV is reachable without TestFlight, which is the fast loop for anything the simulator cannot show
(display modes, the focus engine, remote input). Verified 2026-12-01 (ADR 0058) against `Гостиная`,
`00008150-000C62CA0101401C`, `available (paired)`:

```bash
xcodebuild -project AniTV.xcodeproj -scheme AniTV -configuration Debug \
  -destination 'platform=tvOS,id=00008150-000C62CA0101401C' -derivedDataPath .build/DeviceDerivedData \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Development" \
  DEVELOPMENT_TEAM=9KLFP6C3LT PROVISIONING_PROFILE_SPECIFIER="AniTV Development" build
xcrun devicectl device install app --device 00008150-000C62CA0101401C <AniTV.app>
perl -e 'alarm 900; exec @ARGV' xcrun devicectl device process launch --console --terminate-existing \
  --device 00008150-000C62CA0101401C \
  --environment-variables '{"OS_ACTIVITY_DT_MODE":"YES","IDEPreferLogStreaming":"YES"}' tv.anitv.client
```

- The device is already registered in the portal, so a `TVOS_APP_DEVELOPMENT` profile (`AniTV Development`, uuid
  `dd79a8e1-ecc1-4f5d-af22-24bd768535f1`) was issued with the App Store Connect API — **no Xcode account is
  needed**, and nothing device-specific enters the repository.
- The development identity in the keychain is `Apple Development: vetalirusa@gmail.com (Q84D6V827C)`, the same
  certificate the portal holds.
- `log stream --device` does not exist on this macOS; `--console` plus `OS_ACTIVITY_DT_MODE=YES` is what puts the
  app's `Logger` output on stdout. Filter with `subsystem == "tv.anitv.client"`.
- `devicectl` drops the console with `connection was invalidated` after a while; the app keeps running, so relaunch
  the command to capture again.

---

## 3. Versioning

- `MARKETING_VERSION` (currently `0.1.0`) is what a tester sees. Bump it for a new testing round.
- `BUILD_NUMBER` must increase within one marketing version; the script defaults to UTC
  `yyyymmddHHMM`, which is monotonic in practice.
- **TestFlight builds expire after 90 days.** When testers report "build expired", re-run the script.

---

## 4. Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `No profiles for 'tv.anitv.client' were found` | The team in `Config/Local.xcconfig` is the old free one, or the App ID lacks a capability. Fix §1 rows 1–3, then re-run — `-allowProvisioningUpdates` creates the profile |
| `The provided entity includes an attribute with a value that has already been used` | Build number reused. Pass a new `BUILD_NUMBER` |
| `Invalid Bundle. The bundle at … does not support the minimum OS Version` | `deploymentTarget.tvOS` is higher than what the App Store Connect record expects — check that the record's platform is **tvOS** and not iOS |
| Upload succeeds but no build appears | Processing takes minutes; a rejected bundle sends a mail with the reason (often a missing privacy manifest or app icon) |
| `ITMS-90471: Missing Image Asset — Top Shelf Image Wide 2x` (a mail, not a rejection) | The Top Shelf slots ship only a `1x` image while Apple looks for a `2x` one. It is informational — the build still goes `VALID` — but the assets now carry `top_shelf@2x.png` (3840×1440) and `top_shelf_wide@2x.png` (4640×1440), upscaled from the originals |
| `Missing Image Asset. Your app is missing the App Store Icon asset` | tvOS wants **two** icons in the brand assets: the home-screen stack (400×240) and the App Store stack (1280×768). Both must be *image stacks with at least two layers* — `actool` rejects a single-layer stack with "must have at least 2 layers". Shipping state: `App Icon - App Store.imagestack` with `Back`/`Front` layers |
| `CFBundleVersion … must be composed of one to three period-separated integers` | The build number has to be numeric. The script's default (`yyyymmddHHMM`) is; a hand-made `BUILD_NUMBER=probe` is not |
| TestFlight asks about export compliance | `ITSAppUsesNonExemptEncryption` did not reach `Info.plist`; check the generated plist in the archive |
| External testers see nothing | External testing needs the beta review; internal testing does not |
| `Failed to create URL for 'CDUploaderStateInfoResumeFilePath'. The file doesn't exist` during upload | A benign altool line on a run that has no resume state yet; the same run ends `UPLOAD SUCCEEDED` with a `Delivery UUID` |
| `resource fork, Finder information, or similar detritus not allowed` when `codesign` runs on an unzipped `.ipa` | `unzip` attaches `com.apple.FinderInfo`/`com.apple.provenance` xattrs; the `.ipa` itself is clean. Run `xattr -cr Payload/AniTV.app` before inspecting |
| `altool` prints nothing for a minute or two | Normal: `--validate-app` uploads the bundle to Apple's validation service first. On 2026-11-28 a 2.4 MB ipa took ~75 s for validation and upload together |
