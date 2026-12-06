# PROJECT MEMORY — living state

> Update this file at the end of every session that changes the project's state.
> Rules and constraints live in `AGENTS.md`; decisions live in `docs/DECISIONS.md`.
> Last updated: **2026-11-28** (session 7: development moved from DSH to **OpenChamber** — baseline
> re-verified on this machine, rules made harness-neutral (ADR 0034, `docs/OPENCHAMBER.md`). Previous,
> session 6: navigation redesign specified — `docs/NAVIGATION.md` and ADR 0028 — after live captures of the
> system TV app and a sidebar spike on the owner's Apple TV; session 5: first build, install and launch on
> a physical Apple TV, ADR 0027).

## Snapshot

| Item | Value |
| --- | --- |
| Stage | **Vertical slice 1 is end-to-end verified.** Feed, release detail and player driven by XCUITest on the tvOS simulator |
| Target platform | tvOS 27.0 (single target for now; raised on 2026-11-27, ADR 0029) |
| Distribution | **TestFlight** (ADR 0033). App Store listing out of scope. `scripts/release-testflight.sh` + `docs/RELEASE.md`; the first upload is blocked on the paid team and an App Store Connect account (see Environment facts) |
| Progress sync (app) | **Since 2026-12-02 (ADR 0077):** a **«Синхронизация прогресса»** switch in «Настройки», **on by default**, stored in `tv.anitv.progressSync.enabled`; off pauses the queue and skips the history read while local history keeps working. The player feeds the queue on every save and marks the episode watched at the end; history is read once per launch and on returning to the foreground, and `403` shows one line under the switch |
| Skip pills | **Reworked 2026-12-06 (ADR 0081, 0082, 0083):** one `prominentGlass` pill «Пропустить опенинг/эндинг» whose leading image is the countdown ring with the seconds inside, back in `contentOverlayView`; autoskip on = 5 s then skip, off = 10 s then the pill leaves without skipping, and it is a finished capsule from its first frame. There is no second control. The transport bar is closed at the start of an episode and after every switch and opens on the first press (Select or an arrow); play/pause with the bar closed still pauses the picture. The ring freezes while paused, leaving the segment takes the offer away, a handled segment is never offered again
| Episode marking | **Since 2026-12-06 (ADR 0080):** ▶❚❚ on the focused card in the episode panel marks the episode watched and a second press takes it off; the confirmation («Просмотрено» / «Не просмотрено») fades on the card itself, no long press anywhere. The switch `settings.episodeMarking` («Отметка серий кнопкой ▶❚❚», key `tv.anitv.episodeMarking.enabled`, on by default) disables it, and its caption is where the gesture is explained. Marks go to the store and to the queue (`is_watched` on, `DELETE` when taken off) |
| Watch history | **Fixed 2026-12-05/06 (ADR 0079):** the resume point is the newest **resumable** record of a release, not the newest record tested afterwards; the rail picks the best record per release; a history entry without `updated_at` is stored with `.distantPast` and never outranks a local pause; an episode finished after the pause moves «Смотреть» to the next one instead of resurrecting the pause |
| Progress sync (queue) | **Since 2026-12-02 (ADR 0076):** `ProgressSyncQueue` actor + `ProgressHistorySync` in the Kit — latest value per episode wins, a 10 s window per episode, batches of 50, 40 writes/min, one request in flight, unsent items survive a relaunch, `403` stops the queue, `422` drops the item, `429` honours `Retry-After`, 20 s timeout, and history is merged with a 30 s tolerance that never lowers a local resume point |
| Progress sync | **Spike passed 2026-12-02 (ADR 0075):** `views/timecodes` accepts our episode UUIDs with `200` and no body, the record lands in `views/history` in ~114 ms, and history carries the whole release and episode. The service **silently drops writes inside a 10-second window**, `/views/timecodes` lags ~5 s, unauthenticated calls answer `403`, and a well-formed but unknown UUID is accepted — the facts are in `docs/api-notes.md` |
| Media library | **Since 2026-12-02 (ADR 0071, 0072):** «Медиатека» is the sixth sidebar section — «Продолжить просмотр» from the local progress store (one card per release, a progress bar, «Серия 3 · 63 %» in the caption panel, works signed out), «Избранное» and five collection rails with paging; empty rails are not drawn, and every rail revalidates in place when the data behind it can change |
| Settings | **Rebuilt 2026-12-02 (ADR 0078):** two levels like the system's own settings — a root list of four sections («Воспроизведение», «Синхронизация», «Внешний вид», «Об этом приложении») with the tile and the explanation on the left and the rows on the right; the poster size is a `Menu` with a checkmark, not the six chips |
| Player crew rail | «Работа над релизом» — лента стеклянных карточек 240×222, скругление 31, круглый портрет 138, ник 22 / роль 16, свой эффект фокуса (ADR 0070); лента 222 pt не выше карточки «Сведения» (229), поэтому лист не тянется вверх — полоса вкладок на 670; картинку системная панель не рисует даже с правильно собранным `Artwork` — проверено |
| Player info panel | **Filled since 2026-12-01 (ADR 0065):** «Сведения» carry the release's synopsis, genre, year and rating, and a second tab «Работа над релизом» lists the credits (`customInfoViewControllers`). Which identifiers the sheet really paints is recorded in `docs/api-notes.md` — artwork and the episode count have no slot |
| Latest TestFlight build | **`202612061415`** (`406f46f`, `VALID`), uploaded on the owner's request: the skip pills moved above the player with explicit focus and the transport bar starts closed (ADR 0082), on top of the countdown ring (ADR 0081), the resume fix (ADR 0079), episode marking (ADR 0080), the settings redesign, the media library and progress sync |
| Apple Developer | **Paid membership since 2026-11-27** (ADR 0033): profiles last a year, 100 devices per type; App Groups/Push/CloudKit are *available* but not configured |
| License | **MIT** — confirmed 2026-11-10 (`LICENSE`) |
| Product name | Marketing name still provisional (`AniTV`); bundle ID **fixed at `tv.anitv.client`** by the owner on 2026-11-27, before the first App Store Connect record |
| Repository | public, <https://github.com/VetalPros/AniTV>, MIT (published 2026-11-17) |
| Working harness | **OpenChamber** since 2026-11-28 (ADR 0034, `docs/OPENCHAMBER.md`); the old DSH workspace id `c714b289-7397-4251-b27c-4ce3ce773cf6` is history |
| Simulator account | **signed in** since 2026-11-27 (owner paired on the tvOS 27.2 simulator), so the favourites rail and the profile screens can be exercised for real |
| Physical Apple TV | **paired and in use** since 2026-11-26: Apple TV 4K `AppleTV18,1` (devicectl's marketing name: *4th generation*; session-5 notes said 3rd), name «Гостиная», tvOS 27.2.1 (24K157), UDID `00008150-000C62CA0101401C` |
| Navigation | **System sidebar shipped** (2026-11-27, ADR 0028/0029/0030): `RootShellView` with `.sidebarAdaptable`, the account in the header (ADR 0032, opens the profile as a cover) and **four** rows (Поиск, Главная, Каталог, Настройки); «Поиск» and «Каталог» are two modes of `CatalogView`; paths live in `ShellNavigationState`; UI suite green. «Медиатека» (P5) and focus/scroll restoration still pending |

## Environment facts (verified on this machine)

- **OpenChamber is the working harness since 2026-11-28** (ADR 0034, `docs/OPENCHAMBER.md`). Baseline
  re-verified there on this machine: `xcodegen generate` ok; `swift test` **91 tests in 11 suites**
  (0.07 s); simulator build `BUILD SUCCEEDED` in 15.7 s — on **warm** `DerivedData`, a clean
  build is still unmeasured; `swiftformat --lint .` 0/111 files require formatting; `swiftlint --strict`
  0 violations in 111 files; one XCUITest (`NavigationShellUITests`) green — ~18.4 s of test, ~34 s wall,
  with a runner-connection flake recorded in `docs/HANDOFF.md` §5. `gh` 2.106.0 is installed and
  authenticated as `VetalPros` (scopes `repo`, `read:org`) since 2026-11-28.
- **Delivery material on this machine, 2026-11-30 (ADR 0049).** Signing no longer depends on an Apple ID in
  Xcode: a `DISTRIBUTION` certificate (`Apple Distribution: Vitalii Proskurnia`, expires **2027-11-30**) with its
  private key is in the login keychain, the profile `AniTV App Store` (`TVOS_APP_STORE` for `tv.anitv.client`) is
  installed in `~/Library/MobileDevice/Provisioning Profiles/`, the API key sits at
  `~/private_keys/AuthKey_<key id>.p8` and the identifiers in `~/.config/anitv/appstoreconnect.env` — all
  outside the repository and readable by the owner only. `scripts/release-testflight.sh` picks the accountless
  route when `APPLE_API_KEY_ID` is set; `python3 scripts/asc.py builds` answers whether Apple processed a build
  (`PROCESSING` → `VALID`) and `... certificates` prints what the team holds and when it expires.
- macOS **27.0.1** (26A434), arm64. Disk: ~104 GB free.
- Xcode **27.2** (27B52) at `/Applications/Xcode.app`; `xcode-select -p` →
  `/Applications/Xcode.app/Contents/Developer`. License accepted, first-launch components installed.
  **Verified working** (`xcodebuild -version`, `xcrun simctl`, `xcodebuild -showsdks`).
- SDKs: `appletvos27.2`, `appletvsimulator27.2`. Runtime: **tvOS 27.2 (24K150)**, id
  `com.apple.CoreSimulator.SimRuntime.tvOS-27-2`. SDKs are 27.x and, since 2026-11-27, so is the
  deployment target (**27.0**, ADR 0029 — raised from 26.0 for the sidebar header); a 26.0 runtime is
  not installed, so nothing below 27 can be exercised here.
- Simulators available (both `Apple TV 4K (4th generation)`):
  - `1CEE9693-F8EB-45A4-8223-1679EE0EFC5A` (4K)
  - `A51D0687-F8A5-494D-B199-3AAB94271BFB` (1080p)
- Tooling: Homebrew 7.0.11, git 2.54.0, Swift 6.4, Node v24.3.0, npm 11.4.2, python3 3.9.6
  (CommandLineTools one — not a project dependency).
  - Installed via Homebrew and verified: **xcodegen 2.46.0**, **xcbeautify 3.2.1**,
    **swiftlint 0.65.1**, **swiftformat 0.64.6**.
- No standalone "Apple TV emulator" exists: the tvOS **Simulator** ships inside Xcode and is driven
  by `xcrun simctl` / `xcodebuild`.
- **No `Simulator.app` in this Xcode**: `/Applications/Xcode.app/Contents/Developer/Applications` does
  not exist and `open -a Simulator` fails. The simulator is headless-only (`simctl`), so nothing can be
  clicked by hand and AppleScript/System Events cannot drive it — input has to come from XCUITest
  (`XCUIRemote`). Screenshots come from `xcrun simctl io booted screenshot` or `XCTAttachment`.
- The tvOS runtime is a **patchable cryptex disk image**. It can silently stop being reachable —
  `simctl list runtimes` prints nothing and devices show `unavailable, runtime profile not found
  using "System" match policy`, after which every `xcodebuild test` fails with "The tvOS 27.2 simulator
  runtime is not available. runtime path not found". Recovery, verified 2026-11-11:
  `xcrun simctl runtime scan-and-mount` (the `simctl runtime list` entry still says `Ready` with a
  `mountPath` under `/private/var/run/com.apple.security.cryptexd/mnt/`).
- **The physical Apple TV is reachable from this Mac** (2026-11-26): Apple TV 4K (devicectl reports
  `AppleTV18,1` and the marketing name *4th generation*), tvOS 27.2.1, Bonjour name `Gostinaa.local`.
  `xcrun devicectl list devices` shows it as `available (paired)` next to the two simulators;
  `devicectl device install/process launch/capture screenshot` all work over Wi-Fi.
  - Screen capture command, verified 2026-11-27: `xcrun devicectl device capture screenshot --device
    <udid|name> --destination <file.png>` — 1920×1080 for the TV app, and **one capture pixel is one
    tvOS point**, so captures can be measured directly. There is no `--output` flag.
  - `xcrun devicectl device process launch --device <udid> <bundle-id-or-path>`: user apps by bundle id
    (`tv.anitv.client`), but the **system TV app only by path** `/Applications/AppleTV.app` — its bundle
    id does not resolve (`com.apple.TV`, `com.apple.TVAppleTV`, `com.apple.tvapp`, `com.apple.TVShows`
    all fail with CoreDevice error 10002 / OSStatus -10814). `devicectl device info apps` lists only
    user-installed apps on tvOS.
  - **There is no input channel into either the TV or the simulator**: `devicectl` cannot press the
    remote or inject HID, and there is no `Simulator.app`, so any state that needs a key press must be
    produced by the owner on the remote or by an XCUITest. Screenshots are observation only.
- SwiftUI availability on tvOS, read from the AppleTVOS27.2 SDK's `SwiftUI.swiftinterface` (2026-11-27):
  `.tabViewStyle(.sidebarAdaptable)` **tvOS 18.0+**, `TabSection` tvOS 18.0+, `Tab(role: .search)`
  tvOS 18+ (renders as the pinned «Поиск» row); `tabViewSidebarHeader`/`tabViewSidebarFooter`
  **tvOS 27.0+**; `tabViewSidebarBottomBar` unavailable on tvOS.
- **TestFlight pipeline is complete locally as of 2026-11-28.** The enrollment activated the *existing*
  team — the paid Team ID is the same `9KLFP6C3LT` that was in `Config/Local.xcconfig` since 26 November,
  so nothing in the signing config changed. `UPLOAD=0 VALIDATE=0 ./scripts/release-testflight.sh` now runs
  archive → export → **`** EXPORT SUCCEEDED **`**, producing `.build/export/AniTV.ipa` (1.5 MB) signed with
  *Apple Distribution: Vitalii Proskurnia (9KLFP6C3LT)*, profile *tvOS Team Store Provisioning Profile:
  tv.anitv.client*, `beta-reports-active = true`, `get-task-allow = false`,
  `keychain-access-groups = 9KLFP6C3LT.tv.anitv.client`, **profile expires 2027-11-28** (a year, not seven
  days). What is still missing for the upload: the App Store Connect app record and altool credentials.
- **TestFlight pipeline, measured 2026-11-27 (Xcode 27.2)**: `xcodebuild archive -configuration Release
  -destination 'generic/platform=tvOS' -allowProvisioningUpdates` **succeeds** →
  `.build/AniTV.xcarchive`. `-exportArchive -exportOptionsPlist Config/ExportOptions.plist`
  (`method: app-store-connect`) **fails** for two Apple-side reasons: *"Team «Vitalii Proskurnia» does not
  have permission to create «Apple TV App Store» provisioning profiles"* (the team in
  `Config/Local.xcconfig` is still the personal one) and *"No provider associated with App Store Connect
  user"* (Xcode has no App Store Connect account signed in). `xcrun altool` exists and takes
  `--upload-app -f <ipa> -t appletvos` with either an API key or an app-specific password.
- **Building the app needs the session outside the default sandbox.** Under `workspace-write`,
  `xcodebuild` fails at package resolution: SwiftPM writes its manifest cache to
  `~/Library/Caches/org.swift.swiftpm/manifests/ManifestLoading` ("Operation not permitted") and the
  build then reports `Missing package product 'AniLibertyKit'`; `-packageCachePath` and
  `-clonedSourcePackagesDirPath` do not work around it, and a project that uses Swift macros
  (`@State`) also fails with "swift-plugin-server produced malformed response". With the session at
  **danger-full-access** the same command is green (2026-11-27: `BUILD SUCCEEDED`). Note also that
  `xcodebuild -resolvePackageDependencies` rejects `-derivedDataPath` unless `-scheme` is given.

- Pairing flow in **Xcode 27.2** is *Device Hub* (`/Applications/Xcode.app/Contents/Applications/
  DeviceHub.app`, `com.apple.dt.Devices`): `+` → *Pair Nearby Device…* → choose Apple TV → PIN from
  the TV. The old *Devices and Simulators* window with a "Discovered" list is gone, so waiting for
  the device to appear in a list finds nothing. Device Hub needs the macOS **Local Network**
  permission; `tvOS has no Developer Mode switch`, and Apple re-pairs after an OS upgrade.
- The LAN has **IPv6 link-local plus a ULA** (`fd1f:22dd:ac9f:4d65::/64`) but no global IPv6 and no
  IPv6 router (`networksetup -getinfo "Wi-Fi"` → `IPv6 Router: none`). That is enough: `ping6`
  answers on both addresses and tvOS pairing requires IPv6 to exist, not to be routed.
- Free Personal Team details measured: team is `isFreeProvisioningTeam = 1`; the first
  `-allowProvisioningUpdates` device build created the *Apple Development* certificate and the
  *tvOS Team Provisioning Profile: tv.anitv.client*; `App/AniTV.entitlements` keeps
  `keychain-access-groups = <TEAM>.tv.anitv.client` in the signed app, i.e. the free team **does**
  accept that entitlement (the earlier "Keychain Sharing is paid-only" assumption was wrong).

## Done

- [x] **Work moved to OpenChamber, 2026-11-28 (session 7).** The harness change cost one document, not a
      rewrite of the engineering rules: `AGENTS.md` §3 now describes the team model harness-neutrally
      (lead + child sessions with disjoint write scopes, shared board, dependencies, only the lead commits),
      `docs/OPENCHAMBER.md` maps it onto this harness, ADR 0034 records the decision, and `docs/HANDOFF.md`
      §7 no longer claims team work needs DSH. Stale vendor wording went with it: the `AGENTS.md` preamble,
      §2.6's justification (now `project.yml`/CI/scripts referencing the paths), `CONTRIBUTING.md`'s team
      section and its `tvOS 26.0` line (raised to 27.0, ADR 0029). Gates re-run by the lead on the changed
      tree: 91 Kit tests, simulator build, 0 lint violations, 0/111 formatting.
- [x] **Build `202611281137` uploaded to TestFlight, 2026-11-28 (session 7).** The local half of the
      pipeline ran without credentials (`UPLOAD=0 VALIDATE=0`, 44 s: archive → export → `AniTV.ipa`,
      2.4 MB, sha256 `4b95425a…09ec9`), then `altool --validate-app` reported *"No errors validating
      archive"* and `--upload-app` *"UPLOAD SUCCEEDED"*, delivery UUID `ecfa8aae-3a06-4472-b9fd-ab561016001b`,
      2 551 522 bytes in 6.8 s. Signed *Apple Distribution: Vitalii Proskurnia (9KLFP6C3LT)*, profile
      `2027-11-28`. Also verified on the tvOS 27.2 simulator in the same session: Debug build, `simctl
      install` + `launch` (pid 25795), sidebar shell and both rails rendered with live data
      (`.build/evidence/sim-launch-t9.png`). Checked through the App Store Connect API the same day:
      `202611281137` is **VALID** and not expired, the internal group **«Владелец»** exists with the owner
      (`vetalirusa@gmail.com`) **ACCEPTED**, and all three builds are assigned to it — nothing had to be
      created for TestFlight.
- [x] **Release screen rebuilt to the site's layout, 2026-11-28 (ADR 0038).** Poster 300 → 420, status chips
      above the title, an info line describing the release (available of the announced episodes plus the
      runtime of what is available), genres in one line, three rating columns (own, Shikimori, MAL), the
      viewer's score as ten focusable stars (preview fills up to the focused one, `Select` stores it, the
      same star again removes it) and a native `Menu` with the five collection statuses, the synopsis full
      width at three lines over a blurred poster wash. Shikimori and MAL are real payload fields, not
      imitations.
- [x] **Detail screen readable from the sofa, 2026-11-28 (ADR 0038 amendment).** The owner installed the
      build on a real Apple TV and reported the text block as too small, so the screen got its own scale:
      chips 22, original title 28, info line 26, genres 24, score caption 26, rating labels 22, synopsis
      30. `body`/`callout` were left alone — the profile, settings, player and filters share them. Chips wrap
      instead of truncating (`WrapLayout`), and `SynopsisFitting` measures at 30 pt with 7 pt leading, the
      size it actually draws, so «Читать полностью» appears only when the text is clipped. The collection
      entry now shows its state like the heart: filled accent bookmark plus the status name («Смотрю»), with
      the action kept in the accessibility label and the status in the value.
- [x] **The action row inverts on focus, 2026-11-29.** The owner saw the collection button keep its white text on
      the focused (light) platter while «Смотреть» inverted. Cause: an explicit `.foregroundStyle(.white)` on
      the label, which outranks the system style. The text now takes its colour from `.glass`, and glyphs get
      theirs from `GlassGlyph.tint(active:isFocused:)` — white or accent normally, black when focused, because
      the accent gives only 2.0–2.7:1 on the platter against 13.5–18:1 for black. State still reads through the
      fill (`bookmark.fill`, `heart.fill`). `DetailHeroFocusAppearanceUITests` captures the row focused on each
      control and measures the darkest pixel. Same pattern is still unfixed in `PosterScaleControl`.
- [x] **The favourite button carries its public count, 2026-11-29.** The release payload already ships
      `added_in_users_favorites` (a number, no token needed), so the heart now shows it at the same 22 pt as
      its neighbours, `.formatted()` and never coloured explicitly — `.glass` owns the colour, otherwise focus
      could not invert it. Kit gained `Release.favoritesCount` (optional, `decodeIfPresent`), pinned by the
      decoding test. A missing count leaves a plain icon. VoiceOver keeps the action in the label and gets
      «3 920 добавили в избранное» from the plural key `detail.favorite.count`. Note: the separator follows
      the device locale — a simulator set to `ru_UA` prints «2461», `ru_RU` prints «2 461».
- [x] **README and screenshots rewritten for this app, 2026-11-29.** The fourteen frames in
      `docs/screenshots/` were captured on build `202611282320` against the live API by
      `ReadmeShotsUITests` / `ReadmeShellShotsUITests` (PNG 3840×2160, committed as JPEG 1920×1080), and two
      of them are new: the collections menu with its tick and «Убрать из коллекций», and the star row with a
      preview fill. The tvOS home screen is taken with `simctl` outside a test, because a UI-test run puts
      its own runner icon there. The README now says paid team plus TestFlight (build `202611282320`), the
      sidebar shell, the ratings/collections/favourites block, 26 UI suites and the tvOS 27 SDK. The capture
      test skips on a runner without an account, like the other account suites.
- [x] **Build `202611282320` checked on the owner's Apple TV, 2026-11-29.** The focus inversion and the
      favourite counter behave as on the simulator. A TestFlight upload appeared late — the app kept
      offering the previous build until it updated itself, which briefly looked like an upload of `main`; the
      archive was verified to contain the current sources.
- [x] **`feat/sidebar-navigation` merged into `main`, 2026-11-29 (ADR 0040).** Pull request #1, 39 commits,
      a **rebase merge** (`main` has never held a merge commit). `main` is the working branch again;
      `docs/HANDOFF.md`, `AGENTS.md` §3 and `docs/OPENCHAMBER.md` were updated to say so, and the branch is
      kept only as a pointer at the pre-merge history — a rebase rewrote every SHA, so the two share no
      commits even though the content matched at merge time. README and the fourteen screenshots went in
      the same pull request.
- [x] **CI runs on the `xcode-27` image, 2026-11-29.** `macos-26` stops at the tvOS 26.5 SDK, so after the
      minimum target became tvOS 27 (ADR 0029) the required job could not compile the app at all: it failed on
      `'tabViewSidebarHeader(content:)' is unavailable in tvOS`, which is exactly the API that required 27.
      Both jobs now ask for `xcode-27` (GA since 2026-10-15, Xcode 27 by default, tvOS 27.0 runtime and
      simulators), and the simulator picker already chooses the newest runtime, so it lands on tvOS 27 without
      changes.
- [x] **Back in a rail returns to its first card, 2026-11-30 (ADR 0051).** The owner's request: one press of Back
      instead of one Left per card. Menu is handled per card — every poster except the first carries
      `.onExitCommand`, the first carries none, so at the start of a rail the platform's own Back path is
      untouched (the test shows focus leaving for the sidebar, app still in the foreground). The rail now owns one
      `@FocusState<Int?>` and hands each `PosterCard` a `FocusInput` (binding + index); the grid keeps its private
      state, so «Каталог» is unchanged. The jump is `scrollTo(0, anchor: .leading)` then `focusedCard = 0`, both
      instant and in that order — a lazy stack builds nothing it has not scrolled to, and a sixty-card animated
      flight is not what Menu means. The caption panel is set from the list's first release in the same call,
      because a card that appears already focused reports no change. The arrow tile of «Ожидается сегодня»
      behaves the same; both apply to «Расписание» too, since it draws the same rail. Proven by
      `HomeRailBackUITests` (3 tests): focus walks to `x ≈ 1504`, one Menu returns it to `x ≈ 130` on the same
      rail with the panel naming that release, and the same holds for «Обновления в избранном». Build
      `202611301345` (`ace2090`, `VALID`) carries this together with the frame-rate work, so both can be
      checked on the television in one sitting.
      **Corrected 2026-11-30 (ADR 0052):** on the owner's television it did not work — the panel moved to the
      first release and the focus and the strip stayed where they were. Cause: the first card is torn down by
      `LazyHStack` once the viewer walks far enough (six cards in the simulator), `scrollTo` cannot reach a view
      that does not exist and `@FocusState = 0` is dropped for the same reason. The rail now rebuilds its strip
      (`.id(stripGeneration)`) so it starts at the leading edge with poster 0 built, then focuses it one
      main-actor turn later; `ScrollViewReader` is gone. The UI test walks until the starting card leaves the
      accessibility tree instead of four cards, which is the distance that reproduced the owner's report.
      Build `202611301429` (`c4a77c1`, `VALID`) is the one to check on the television: the near Back, the far
      Back across the lazy window, and whether the rebuilt strip flashes.
      **Animated 2026-11-30 (ADR 0054):** the instant rebuild looked jerky on the simulator, so the identity
      change now carries an asymmetric 80 pt slide with a fade, **0.24 s, ease-out, the same from any card** — the
      strip is replaced rather than scrolled, so the duration cannot grow with the walk. Focus is assigned in the
      animation's completion so the incoming strip lands focused; `accessibilityReduceMotion` keeps the instant
      rebuild. `HomeRailBackUITests` 4/4, `HomeUITests` 9/9, `RailGeometryUITests` 3/3.
      **Scrolled instead, 2026-11-30 (ADR 0055):** the jerks survived the fade because the rebuild itself costs
      frames, so the rebuild is gone. The strip keeps its identity and `.scrollPosition(id:)` +
      `.scrollTargetLayout()` move it to the first card, which — unlike `ScrollViewReader.scrollTo` — reaches a
      card the lazy stack has torn down. Focus must be released first: a focused card vetoes the programmatic
      scroll (measured). The scroll is one 0.25 s ease-out whatever the distance; focus is written after it lands
      and repeated up to three short turns, because one run in eight otherwise settled on the second card. The
      probe read 17 ms frames through the return; the earlier "0.4 s rebuild" was an aggregate — the worst single
      gap was 0.085 s, so the gain is regular motion, not a smaller stall.
      **Landmark and parked focus, 2026-11-30 (ADR 0056):** on the owner's simulator 0055 returned to the leftmost
      *visible* card in «Самое актуальное» and did nothing in the two lower rails — reproduced at 20 presses and
      instrumented: `scrollPosition` reaches only cards the `LazyHStack` has laid out (from card 16 a write of 12
      was undone in 30 ms, 0 never moved), releasing focus is not enough (the engine takes it back in ~15 ms on
      the nearest visible card), and the animation's completion fires at 30 ms, not at the end of the travel. The
      rail now scrolls to a 1 pt landmark that lives in the strip's background, outside the lazy stack, while
      focus waits on a 2 pt hidden button beside the strip; the flight is one 0.25 s `easeOut` whatever the
      distance, the focus write waits for it plus a frame and repeats three times. `HomeRailBackUITests` is now 8
      tests — 20 cards, both lower rails and the schedule tile — all green. Build `202611301714` (`6a884e6`,
      `VALID`) is the one to check on the television, together with the frame-rate work.
      **The television agreed, with one artefact (ADR 0057, 2026-12-01):** the return works and the owner likes
      its animation, but a white oval showed for about a second — the platform's focus platter around the parked
      button, which `.focusEffectDisabled()` does not suppress for a control. The anchor is now `Color.clear` at
      1 pt with `.focusable()`: nothing to draw, still a focus target. `HomeRailBackUITests` is 9 tests — the new
      one photographs the flight (`-uiTestingRailReturnScale` stretches it, since a capture costs a second) and
      counts near-white pixels where the oval sat: 9708 before, 0 after.
- [x] **AFR works on the television, 2026-12-01 (ADR 0050 → ADR 0058).** The screen never switched because
      `AVURLAsset` has **no video tracks at all** for an AniLiberty HLS media playlist — the one read in
      `viewDidAppear` came back empty and the request was written as `nil`, never asked again. The item's own track
      reports `nominalFrameRate = 0`, so the rate is measured from the presentation timestamps of presented frames:
      **23.974427 fps**. Verified on the device, three runs, one switch per session (`enabled=true`,
      `Display mode switch started/ended`), and no second switch or black flash when the quality changes inside the
      session — the request is kept while a new item is measured. Withdraw paths (leaving the player, leaving the
      app) are unverified on hardware.
      **The Apple TV is now a direct target:** `devicectl` install + `--console` with `OS_ACTIVITY_DT_MODE=YES`
      gives the app's `Logger` on this machine, through a `TVOS_APP_DEVELOPMENT` profile (`AniTV Development`) issued
      by the App Store Connect API — no Xcode account. Device `00008150-000C62CA0101401C` («Гостиная», paired).
      Recipe in `docs/RELEASE.md` §2.
      **But the box restarted on every episode change (ADR 0059, 2026-12-01)** while the owner switched episodes —
      sometimes on a quality change too — a regression of the tap that landed next to a mode switch. The device was
      off the network before a panic report could be pulled (`CoreDeviceError 4016`), so the fix is reasoned from
      code: **one tap, reserved** (`FrameRateSession`, keyed by release + quality, so a typical episode change never
      taps), removed **synchronously before** `replaceCurrentItem` (`DisplaySafePlayer`), display writes deferred
      while an item is being replaced or a switch is in flight (`DisplayWriteBlock` → `DisplayModeDecision`), and
      **the switch off now touches nothing** — no read, no tap. `swift test` 163/163; `SettingsUITests`,
      `PlayerEpisodeNavigationUITests` (drives `replaceCurrentItem`) and `PlayerSkipUITests` green. No run on the
      television yet: the box is unavailable.

      **The restart was the frame tap, and the evidence is the panic log (ADR 0066, 2026-12-02).** Five
      `panic-full` on the box are identical: `panic: PMGR CLLT Escalated` from `AppleSoCErrorHandlerT8150.cpp:3059`,
      a kernel `thread call`, no userspace frame at all, AniTV alive 41–182 s each time. Three isolating builds
      settled it: no criteria write but the tap still there → restart (journal empty for 54 s before it); tap
      removed → clean. So the tap escalated a platform-class PMGR fault and the write was innocent. The rate now
      comes from the stream's own PES DTS (`PESFrameRate` in the Kit, `PESRateProbe` in the app — one ≤300 KB read
      per host + release + quality) and the request is written **once per playback session**. Verified on the
      television: `pes rate=23.976 steps=12 took=969 ms`, one `Asked for`, seven item replacements with no second
      switch and no black frame, withdrawn on leaving the player, no restarts. `swift test` 174.
- [x] **The television follows the film's frame rate, 2026-11-30 (ADR 0050).** The owner's Apple TV switches to
      24 Hz for other apps but never did for AniTV, and the reason was measurable: an AniLiberty 1080p stream is
      H.264, 1920×1080, **23.974 fps**, served as a media playlist with **no `FRAME-RATE`**, so AVKit's automatic
      criteria had nothing to read and never asked the display for anything. The app now derives the request
      itself: `DisplayMode` (`App/Sources/Features/Player/`) loads the video track, normalises the measured rate
      through `FrameRateMatching` (Kit: 23.974428 → 23.976, garbage or anything past 1 % left alone) and writes
      `window.avDisplayManager.preferredDisplayCriteria`; `appliesPreferredDisplayCriteriaAutomatically` is off so
      the criteria have one owner; the request is re-made when the item changes (episode or quality), taken back
      on leaving the player and when the switch is off, and the skip hint stays hidden while
      `AVDisplayManagerModeSwitchStart/EndNotification` say the picture is black. «Настройки» gained the fourth
      switch «Согласовывать частоту кадров» (`tv.anitv.playback.matchesDisplayFrameRate`, **on**, a missing key
      reads as on) and a status line read from `isDisplayCriteriaMatchingEnabled`, because tvOS cannot be asked
      to open its own settings. `QualityPlayerViewController` moved to its own file — the additions pushed
      `PlayerViewController.swift` past the `file_length` limit that `swiftlint --strict` turns into an error.
      Verified: 148 Kit tests, simulator build, `SettingsUITests` (new switch, persistence) and
      `PlayerSkipUITests` green, `swiftformat --lint .` and `swiftlint --strict` clean. **Not verified:** the
      switch itself — a simulator reports `isDisplayCriteriaMatchingEnabled == false` and never changes mode, so
      the television is the only judge. Build `202611301206` was archived from `8b8f084`, uploaded and read back
      as `VALID`; the owner's check on the Apple TV is the last step.
- [x] **Build `202611300239` uploaded to TestFlight, 2026-11-30 — the hard way.** The first two uploads of the day went
      through the `xcode` route; the third found Xcode **signed out** (`exportArchive No Accounts`) and the login
      keychain holding only a development identity, so there was no distribution certificate at all and every
      route that leaned on the account failed. Fixed without signing in: a distribution certificate was issued
      through the App Store Connect API (`POST /v1/certificates`, DISTRIBUTION, 1495 bytes DER, expires
      2027-11-30), imported with its private key into the login keychain, a profile `AniTV App Store`
      (`TVOS_APP_STORE`) was created for it (`POST /v1/profiles`) and installed under
      `~/Library/MobileDevice/Provisioning Profiles/`, and the archive was exported with **manual signing**
      (`Config/ExportOptions-apikey.plist`) and uploaded with `altool` and the API key. `docs/RELEASE.md` §2 now
      describes the third route and the failure that forced it. Upload: delivery UUID
      `c6d20ec6-9e09-4c3d-a565-5147814d5ced`, 2.97 MB, `UPLOAD SUCCEEDED`.
- [x] **`scripts/release-testflight.sh` grew an accountless route, 2026-11-30.** `UPLOAD_VIA=apikey` (the default when
      `APPLE_API_KEY_ID` is set) exports with `Config/ExportOptions-apikey.plist` — manual signing, no Xcode
      account — and then validates and uploads with the API key. The `altool` name now means "automatic signing
      plus altool", and `xcode` stays the no-secret route. Untested end to end after the manual upload: the
      branch's export was proven by hand with the same plist, the script itself was not re-run through it.
- [x] **The player moves between episodes, 2026-11-30 (ADR 0048).** `PlaybackRequest` now carries the release's
      playable episode list (it had a single `nextEpisode`, which stopped being the answer after one switch), and
      `EpisodeSequence` in the Kit answers previous/next. The transport bar carries two plain `UIAction`s with the
      system's skip glyphs, absent on the first and last episode; the payload signature includes their availability
      so they come and go with the episode. Switching replaces the item inside the player — no dismissal, no flash
      of the detail screen, the chosen quality kept when the new episode has it, and the old episode's position
      written before the request is replaced. Autoplay listens for `AVPlayerItemDidPlayToEndTime`, checks the item
      by identity, and is a setting (`tv.anitv.playback.autoplaysNextEpisode`, **on** by default, third switch in
      «Настройки»); the default is applied in `load()` because `bool(forKey:)` cannot tell "never written" from
      "written as false". The ending hint is suppressed while autoplay is on. `PlayerEpisodeNavigationUITests`
      proves both features; `PlayerSkipUITests` now turns autoplay off to test the hint.
- [x] **Build `202611300132` uploaded to TestFlight, 2026-11-30.** Archived from `9155638` by the same Xcode
      Apple ID route; `.build/release-upload.log` ends with «Upload succeeded». It carries the prefetched episode
      range and the fixed rail geometry of ADR 0047 — the two bugs the owner recorded on build `202611300015`.
- [x] **The panel's range is prefetched, and focus no longer moves the rail, 2026-11-30 (ADR 0047).** Two bugs the
      owner recorded on the television. «Серии: 1-9» arrived ~1 s after focus: measured 400–456 ms of dwell plus a
      177–365 ms detail request. The rail now prefetches the details of the cards in and around the visible window
      (8 ahead before focus, 6 ahead per focus change, 1 behind), at most 3 on the wire, deduplicated, cancelled
      when the window moves, cached for the session; the panel paints a cached range with the title and waits for
      an in-flight one instead of paying the dwell again. Cards 2–10 now show the range in the same read as the
      title. The jump on the arrow tile was not the tile: under the arrow the panel drew one line instead of two,
      so the content was 42 pt shorter and the scroll view moved the block. The metadata line is now always
      present and always one line (`minimumScaleFactor(0.8)`), the arrow's caption draws the same two-line block,
      and the tile takes the poster's box. Rail top edge 316.5 pt in both states.
- [x] **Build `202611300015` uploaded to TestFlight, 2026-11-30.** Version 0.1.0, archived from `79c213a` by
      `scripts/release-testflight.sh` through the Xcode Apple ID route (`destination = upload`, no credentials);
      `.build/release-upload.log` ends with «Upload succeeded», the archive is `.build/AniTV.xcarchive`. It
      carries the rail geometry of ADR 0045 and the single-genre panel of ADR 0046. Apple still has to finish
      processing before testers see it.
- [x] **The rail panel names one genre, 2026-11-30 (ADR 0046).** The owner compared the build with the official
      AndroidTV client: that one names a single genre, so `RailInfoPanel` now prints the first entry of the
      release's `genres` array instead of the comma-joined list. The full list stays on the detail screen and in
      the catalogue filters. Verified on the live feed that the first entry is the editorial main genre (Ужасы,
      Романтика, Экшен, …) and that no release shipped an empty array. **Caveat, recorded in the ADR:** the order
      belongs to the response, not to the release — `/anime/schedule/now` orders genres differently from the feed
      and the detail screen, so one title can name «Экшен» on «Главная» and «Сейнен» on «Расписание».
      `HomeUITests.testRailInfoPanelNamesOneGenreOnly` fails if a comma-joined list comes back.
- [x] **The UI suite is green, 2026-11-30.** Three tests failed for reasons of their own, not because of the
      app. `DetailFocusUITests` re-implemented the detail screen's typography (20 pt, six lines, `lineSpacing` 5)
      to decide whether a synopsis is clipped, while the screen draws 30 pt at three lines and measures with
      `SynopsisFitting` — the copy had drifted from the original in both directions. It now asks the app: the
      toggle is waited for with a 3 s timeout, a release that never publishes one is a release whose synopsis
      fits, and every published toggle is exercised (expanding must raise the drawn height and change the label,
      collapsing must restore the height exactly). The walk also learned that the ten rating stars are a focus
      section inside the hero: the measured chain is hero action → `detail.ratingStar.N` → `detail.synopsisToggle`
      → `detail.episodeCard`, and Up from the toggle returns to the hero in one press. `ReadmeShotsUITests` walked
      the collection popup blind (eight Up, then N Down, one `hasFocus` read at the end); the simulator's remote
      channel drops presses, so every press is now verified against the row that holds focus, a dropped one is
      retried three times, and a failure names the row and what is focused instead. It also checks the applied
      status in the button's value rather than treating the popup closing as proof. Its player wait read wall
      time (`sleep 20`) while the simulator advances the stream slower than real time (~7 s of position in 22 s),
      so the resume entry sometimes had nothing to resume: the position is read from the transport bar's
      `AXElapsedTime` now. Full suite: 58 tests, 1 skipped (the API offers no ending), 0 failures.
- [x] **Rail geometry from the television, 2026-11-29 (ADR 0045).** The owner read the shipped build on his Apple
      TV: rail titles 29 → 34 pt, the carousel's top padding 8 → 28 pt so the platform's lift (~20 pt up at
      150 %) no longer touches the title, and the rails got their own 48 pt gap while the catalogue grid keeps
      28 pt. `PosterScale.default` moved 150 % → 130 %: with the wider gap, 150 % leaves only three full posters
      on screen and 130 % keeps four. A stored scale is untouched. `SettingsUITests` follows the new numbers, and
      a new `RailGeometryUITests` proves on 100 / 130 / 150 % that the title is not covered and neighbours do not
      overlap — measured clearance ~24 pt and pitches 292 / 365 / 414 pt.
- [x] **«Расписание» is a section, 2026-11-29 (ADR 0044).** A week of rails, one per weekday, reachable from a new
      sidebar row and from the arrow tile at the end of «Ожидается сегодня» (which switches the section rather
      than pushing a screen). Each day reuses `HomeRail`, so the caption panel and the focus behaviour come for
      free; an empty day draws nothing; weekday names come from our catalogue rather than the service's Russian
      `publish_day.description`. Three UI tests cover the sidebar entry, a card opening a release and coming back,
      and the arrow. Not covered: the one-minute staleness reload (no UI test shortens it), and whether the
      arrow's caption reads well to VoiceOver.
- [x] **Rails get one caption panel, and the first one never ends, 2026-11-29 (ADR 0043).** Posters in the
      rails lost their captions; `RailInfoPanel` under each rail shows the focused card — title on one line, then
      «2026 · Осень · Экшен, Фэнтези · ★ 8,3 · Серии: 1-9 · Обновлено 2 часа назад, 19:59». The episode range
      costs one debounced detail request per focused card with a session cache, because the catalogue carries no
      episodes at all and `episodes_total` is the announced count (Bleach: 366 announced, 359 published).
      «Самое актуальное» now pages the catalogue sorted `FRESH_AT_DESC`, twenty at a time — 1945 releases over 98
      pages, verified non-overlapping — loading the next page five cards before the end and stopping when the
      service says so. A refresh replaces page 1 only and keeps the tail. Two UI tests cover the case that
      historically broke remote navigation (`LazyHStack` + `scrollClipDisabled` + appended pages, ADR 0015).
      The catalogue grid keeps its captions: there is no panel there.
- [x] **The package reads the weekly schedule, 2026-11-29.** `scheduleWeek()` on `AniLibertyClient`, behind five
      tests on a real fixture trimmed to one entry per weekday (the live answer is 39 entries, 325 KB, all seven
      days present, Thursday the thinnest with one). The embedded release carries year, season and genres — the
      rail caption's fields — but no `latest_episode`, so an episode range can only come from the release
      detail. The screen that consumes it is a separate change.
- [x] **Cards take the platform's focus effect, 2026-11-29 (ADR 0042).** `hoverEffect(.lift)` rides on the
      artwork with the caption as its sibling, so the system's plate and its ~1.077 scale stay on the poster
      and never wash the title; the hand-drawn ring, the ×1.04 scale and the focus shadow are gone. Nine
      variants were measured on tvOS 27.2 before choosing: `.automatic` and `.lift` are identical and draw a
      plate without scaling, `.highlight` avoids the plate but clips the card's edges, and neither reaches the
      caption when the effect sits on the artwork alone. Reduce Motion turns the effect off and draws a static
      ring — the first place in the app that honours the setting. `EpisodeCard` got the same treatment. The
      caption sits outside the button because the hovered container becomes the accessibility frame: inside,
      it collapsed to the poster (412.5 × 589 against 672.5). Unverified: how the lift looks on a real Apple
      TV, and the growth at the smallest poster scale — the frames come from the simulator at 150 %.
- [x] **«Главная» keeps its rails and gains a third, 2026-11-29 (ADR 0041).** The three rail models live in
      `HomeStore` above the tabs, so a section switch repaints what was loaded instead of showing «Загружаем
      новинки…» for one to two seconds; they start together rather than the favourites rail waiting for the
      117 KB feed. `RailContentMerge` updates a card in place while keeping the on-screen order, which finally
      fixes «Новинки» not changing until a relaunch — `refreshInPlace` used to discard an answer whose id set
      matched. «Новинки» is now «Самое актуальное», and «Ожидается сегодня» joins as the third rail from
      `scheduleNow()`'s `today` bucket. The 2026-11-27 stall is explained: a cancelled `.task` left the model
      on `.loading` forever, which no longer happens because each model owns its request. UI suites for both
      new behaviours are written; they run at the next pass with the simulator free.
- [x] **The package reads the airing schedule, 2026-11-29.** `scheduleNow()` on `AniLibertyClient` plus
      `ScheduleSnapshot` / `ScheduleEntry`, behind seven tests on a real captured fixture (the live answer is
      185 KB, trimmed to one complete entry per bucket). `Episode` now decodes `published_at`, which only the
      schedule carries. Verified while writing it: `next_release_episode_number` is **nullable** for a finished
      season, and the schedule is not "everything with `is_ongoing`" — see `docs/api-notes.md`. The home rail
      that consumes it is a separate change.
- [x] **A rating survives leaving the screen, 2026-11-29 (ADR 0039).** The owner reported that a score
      disappeared on reopening the release. The `POST` was fine — the service's `GET` lags its own write and
      still answered the previous score 4.9 s later (`cf-cache-status: DYNAMIC`, so the origin, not a cache),
      catching up within ~90 s. `ReleaseRatingWriter` now sends writes from a process-wide actor, so the
      request no longer dies with the screen; a reopened screen waits for a pending write (`settle`) and a
      confirmed score outranks a contradicting read for 180 s. The record is scoped by a SHA-256 fingerprint
      of the session token, so a second account on the same TV cannot inherit it. `DetailRatingPersistenceUITests`
      fails on the previous code and passes now; `api-notes.md`, `PRIVACY.md` and ADR 0039 record the lag.
- [x] **Detail screen data layer, 2026-11-28.** `Release` gained `shikimori`, `mal`, `publishDay`,
      `ratingBreakdown`, `isInProduction`, `averageDurationOfEpisode`, `commentsCount`, with new
      `ExternalRating`, `PublishDay`, `RatingBreakdown`, `ReleaseRating`, `CollectionType` and
      `CollectionMembership` types. The client gained `releaseRating` / `rateRelease` / `removeRating`,
      `addToCollection` / `removeFromCollections`, `collectionMemberships` / `collectionMembership(for:)`.
      Kit tests 99 → **124**. The authenticated answer shapes come from the OpenAPI document and synthetic
      fixtures — no live authenticated call yet, so the first real rating or collection change is the thing
      to watch (`unverified`). `docs/api-notes.md` records the payload fields and both contracts.
- [x] **Poster scale is a setting, 2026-11-28 (ADR 0037; the default later moved to 130 %, ADR 0045).** `PosterScale` (100…150 % in 10 % steps, default
      150) and `PosterMetrics` live in the Kit's `Persistence/`, with a `UserDefaults` store under
      `tv.anitv.home.posterScale`; the two edges are pinned to the pre-0036 and post-0036 rails and the steps
      between are linear. Six glass chips in «Настройки» replace a system `Picker`. Kit tests 91 → 99;
      `SettingsUITests` proves 130 % reaches «Главная» and survives a relaunch by asserting the rail step
      (345 pt at 130) because XCUITest inflates a card's frame by the focus chrome.
- [x] **Rail posters 1.5×, «Онгоинг» off the posters, 2026-11-28 (ADR 0036).** `railCardWidth` 244 → 366 pt
      (549 tall), caption 17/15 → 24/20 through a `PosterCardStyle` split (`.grid` stays the default, so
      «Каталог»/«Поиск» did not move), and the «Онгоинг» capsule left `PosterCard` while staying on the
      release hero. Measured: four posters plus 55 % of the fifth visible, first rail's caption ends at
      ≈866 pt, the second rail's title at 928 with 109.5 pt (20 %) of its artwork — one scroll to read it.
      `HomeUITests`, `LatestFeedUITests`, `CatalogUITests`, `NavigationSectionsUITests` green.
- [x] **Compact section headers, 2026-11-28 (ADR 0035).** The owner reported that the «Новинки» header ate
      a fifth of the canvas and that «Обновлено HH:mm» is debug information a viewer does not need. The rail
      title went 32 → 29 pt (an intermediate 22 pt was rejected the same day as too small) and onto one
      line (`HomeRail` spacing 18 → 12, carousel padding 12 → 8), `ScreenHeader` 46/21 → 38/18 with 4/20
      padding, `screenTopInset` 56 → 40. Measured on the tvOS 27.2 simulator: first poster row
      **259.5 → 197.5 pt** at 22 pt and ≈205 at 29 (≈−55), the second rail title 768.5 → 700.5, 51 pt of
      clearance under the collapsed pill (its body ends at 109). The caption left «Главная» **and** the
      profile,
      `common.updatedAt %@` left the string catalogue (92 → 91 keys), and auto-refresh stays observable
      through the `-uiTestingRefreshProbe` seam.
- [x] **First TestFlight upload, 2026-11-28.** App Store Connect app record exists: **AniTV**, App Store
      app id `6840296537`, version 1.0 in `PREPARE_FOR_SUBMISSION`, platform `TV_OS`. The API key
      `5QY2594WJR` (issuer `b8e1a4d6-…`) authenticated against App Store Connect; the paid enrolment turned
      out to upgrade the *existing* team `9KLFP6C3LT` in place, so no signing config changed. Build
      **`202611280945`** of `0.1.0` was archived, exported, validated (*"No errors validating archive"*) and
      uploaded (*"No errors uploading archive"*) with `scripts/release-testflight.sh`; the pipeline was run
      twice end to end by the Lead. Two real blockers surfaced and were fixed on the way: the bundle had no
      **App Store icon** (`App Icon - App Store.imagestack`, 1280×768, **two layers** — `actool` rejects a
      one-layer stack), and a hand-made `BUILD_NUMBER=probe` was rejected because the build number must be
      numeric. Both are now in `docs/RELEASE.md`. At the time of writing Apple was still ingesting the
      upload (`GET /v1/builds` returned nothing yet).
- [x] **TestFlight is live, 2026-11-28.** Build **`202611280945`** reached `VALID` and shows as «Готово к
      отправке» in App Store Connect (90-day clock running). Apple's first mail was informational:
      `ITMS-90471 — missing Top Shelf Image Wide 2x`; the top-shelf slots carried only `1x`, so
      `top_shelf@2x.png` (3840×1440) and `top_shelf_wide@2x.png` (4640×1440) were generated and a second
      build **`202611280951`** was uploaded (validation + upload clean, ingestion pending at the time of
      writing). Remaining for the owner: create the **Internal Testing** group, add themselves, and install
      through the TestFlight app on the Apple TV — no Apple review needed for internal testers.
- [x] **Upload with no Apple secret at all, 2026-11-28.** Build **`202611282049`** of `0.1.0` (HEAD
      `fd20c61`, the ten stars plus the collection menu) was archived and exported by a child session
      (`ARCHIVE SUCCEEDED`, `EXPORT SUCCEEDED`, 124 Kit tests, lint 0/134, format 0/134) and uploaded by the
      Lead with `xcodebuild -exportArchive` whose export options set **`destination = upload`**: that path
      authenticates through the Apple ID signed into Xcode and needs no `altool` arguments —
      *"Upload succeeded"*, `.build/release-upload.log`. This is now the route the script falls back to when
      no API key is in the environment. The key file still sits at `~/Downloads/AuthKey_5QY2594WJR.p8`, but
      the **issuer UUID is only known truncated** (`b8e1a4d6-…`), and `altool` refuses to authenticate
      without it even when the key is present.
- [x] **Third upload, first one on the no-secret route, 2026-11-29.** Build **`202611282243`** of `0.1.0`
      from HEAD `301d6a7` went to TestFlight with `./scripts/release-testflight.sh` alone: no credential
      variable was set, so the script picked `UPLOAD_VIA=xcode`. `ARCHIVE SUCCEEDED`, then
      *"Upload succeeded"* and `EXPORT SUCCEEDED`; `ContentDelivery.log` reports
      `UPLOAD SUCCEEDED with no errors`, delivery UUID `5e60048a-9344-402f-9e19-dbc208910aaa`, 2 734 232
      bytes, distribution method `IDEDistributionMethodTVOSAppStoreDistribution`. `CFBundleVersion` in the
      archive equals the build number and `CFBundleShortVersionString` is `0.1.0`. The build carries the
      detail-screen type scale, the collection state on the entry, and the rating that survives leaving the
      screen. Log: `.build/release-testflight-202611282243.log`. Bypassing `altool` also means the `xcode`
      route leaves no local `.ipa` behind: `.build/export` stays empty by design.
- [x] App Store Connect material prepared while the enrollment was pending (2026-11-27): `docs/PRIVACY.md`
      (bilingual policy, accurate to the code: only `aniliberty.top` is contacted, token in Keychain, device
      UUID and switches in `UserDefaults`, no analytics/ads/SDKs), `docs/APPSTORE.md` (name, subtitle,
      description, keywords, age rating and category answers, «What to test», App Review notes, publication
      of the policy through GitHub Pages), and the screenshot pipeline — `AppStoreShotsUITests` plus
      `scripts/capture-appstore-screenshots.sh` produce five 1920×1080 PNGs in `docs/appstore/screenshots/`.
      The capture test passes; the images were inspected (home shows both rails, detail shows the hero,
      genres and episodes).
- [x] TestFlight delivery pipeline (2026-11-27, ADR 0033): `App/Resources/PrivacyInfo.xcprivacy` (the only
      required-reason API is `UserDefaults`, reason `CA92.1`), `ITSAppUsesNonExemptEncryption: false`,
      `CURRENT_PROJECT_VERSION = $(BUILD_NUMBER)` with `BUILD_NUMBER = 1` as the fallback in
      `Config/Base.xcconfig`, `Config/ExportOptions.plist` (`app-store-connect`, automatic signing, symbols
      kept), `scripts/release-testflight.sh` (generate → archive → export → validate → upload, credentials
      from the environment only) and `docs/RELEASE.md` (checklist + troubleshooting). Measured: the archive
      succeeds, the export stops on the two Apple-side blockers in Environment facts. Bundle ID confirmed as
      `tv.anitv.client`.
Environment:
- [x] Xcode 27.2 installed; tvOS 27.2 simulator runtime downloaded and verified.
- [x] Verified the AniLiberty public API surface and HLS playback by hand (see `api-notes.md`).
- [x] `~/Documents/anitv` registered as a DSH workspace (`c714b289-7397-4251-b27c-4ce3ce773cf6`).
- [x] `xcodegen` 2.46.0, `xcbeautify` 3.2.1, `swiftlint` 0.65.1, `swiftformat` 0.64.6 installed.

Scaffold and tooling:
- [x] `project.yml` (XcodeGen) — tvOS app target `AniTV` + shared package dependency; the project is
      generated, `AniTV.xcodeproj` and `App/Info.plist` are generated and never committed.
- [x] `AniLibertyKit` package: `Models/` (Release, Media, Episode, Genre, NamedValue), `API/` (client,
      configuration, typed errors, transport, shared decoder), `Cache/` (image cache), `Player/`
      (stream and timecode resolution). No third-party dependencies.
- [x] Kit tests: 25 tests in 4 suites (`swift test --package-path AniLibertyKit` green), fixture-backed.
- [x] `.swiftlint.yml`, `.swiftformat`, `.github/workflows/ci.yml`, `.gitignore`.
- [x] `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`, MIT `LICENSE`.

First vertical slice (feed from the network):
- [x] App shell: `RootTabView` with three Liquid Glass tabs (Новинки / Каталог / Профиль), the last two
      being labelled placeholders.
- [x] "Новинки" screen: `LatestReleasesViewModel` (observed, `@MainActor`) → `GET /anime/releases/latest`,
      six-column poster grid, loading / empty / error states, focus-first button style.
- [x] Design system: background, tokens, glass badge, rating pill, remote image with the Kit cache,
      screen header, `WrapLayout`.
- [x] Detail screen (metadata + episode cards) and player screen (`AVPlayerViewController`,
      `externalMetadata`, resume/timecode plumbing) implemented and compiled.
- [x] Localisation: 44 keys in `Localizable.xcstrings` (en source + ru); assets catalog with
      AccentColor; no app icon yet.
- [x] Verified in the simulator on 2026-11-10: the app launches, the feed loads **real** data from the
      network (14 releases), `Logger` logs `[tv.anitv.client:Latest] Loaded 14 latest releases`;
      screenshot at `/tmp/anitv-latest.png`.
- [x] Gates green: `swiftformat --lint .` → 0/48 files; `swiftlint --strict` → 0 violations in 48 files;
      `xcodebuild … build` → `** BUILD SUCCEEDED **`, no Swift warnings; `swift test` → 25 tests pass.

UI verification (2026-11-11, XCUITest — the only way to deliver input here, ADR 0012):
- [x] `AniTVUITests` target in `project.yml` (`bundle.ui-testing`, `TEST_TARGET_NAME: AniTV`) wired into
      the `AniTV` scheme's test action; `App/UITests/LatestFeedUITests.swift` holds two scenarios.
- [x] Scenario 1 (feed → detail → back): Down presses move focus onto a poster, Select pushes the
      detail screen, the selected title is on it, Menu pops back to the feed.
      `Test Case … testSelectingPosterOpensDetailAndMenuReturnsToFeed passed`.
- [x] Scenario 2 (detail → player → back): Select on the focused play button presents `player.screen`
      (a real HLS stream starts — the first frame and the system transport bar are visible in the
      attachment), Menu dismisses it back to the detail screen.
      `Test Case … testPlayButtonOpensPlayerAndMenuReturnsToDetail passed`.
- [x] Whole suite: `** TEST SUCCEEDED **`, 2 tests, no failures — repeated on 2026-11-11 after a
      simulator reboot and again after the runtime was remounted with `simctl runtime scan-and-mount`.
- [x] Fixed by that work: Menu on the detail screen backgrounded the app instead of popping, because
      the pushed screen had nothing focused (ADR 0012).
- [x] Screenshots taken by the tests themselves (`XCTAttachment` → `xcresulttool export attachments`),
      committed as `docs/screenshots/{feed,detail,player}.jpg` and shown in `README.md`.
- [x] Gates re-run on 2026-11-11: `swiftformat --lint .` → 0/49 files require formatting;
      `swiftlint --strict` → 0 violations in 49 files; `swift test` → 25 tests in 4 suites pass.

Second pass (same day, after the user's own run on the simulator):
- [x] Fixed, with the user's three findings reproduced first: the detail screen never scrolled (so
      genres/synopsis/episodes were unreachable dead content), the hero poster was sliced by a
      width-only frame, and the player drew a permanent title badge that duplicated the system info
      panel (ADR 0015 for the scroll trap, ADR 0014 for the player).
- [x] Episode list is now reachable: Down walks from the hero into genres → synopsis → episodes, and
      choosing an episode starts that episode (`testDetailScrollsToEpisodeListAndPlaysAnEpisode`).
- [x] Quality switching, in the system transport bar: one `UIMenu` entry whose image is the running
      quality ("1080p") opens the native «Качество» popup with 1080p / 720p / 480p; item replaced and
      playhead kept (`testTransportBarQualityMenuSwitchesTheStream`). The entry is only on screen while
      the transport bar is — the floating pill and the modal chooser from ADR 0014 are gone (ADR 0016).
      Confirmed by the user on a manual run: switching works and the position is preserved.
- [x] Full UI suite green on the committed tree: 4 tests, `** TEST SUCCEEDED **`; `swiftformat --lint .`
      → 0/51 files; `swiftlint --strict` → 0 violations in 51 files; `swift test` → 25 tests pass.
- [x] Screenshots in `docs/screenshots/` re-taken from the test attachments (detail, episodes, player,
      quality chooser).
- [x] App icon and static Top Shelf image (ADR 0017): two-layer tvOS brand assets compiled by actool
      (`CFBundleIcons → CFBundlePrimaryIcon = App Icon` in the built `Info.plist`, flattened and
      radiosity renditions present in `Assets.car`), verified on the simulator home screen — the dock
      shows the red plate with the white mark and the Top Shelf area shows the static artwork.
      Provenance and the GPL-3.0/trademark caveat: `docs/THIRD_PARTY_ASSETS.md`.
- [x] Top Shelf artwork carries the wordmark "AniTV" + «неофициальный клиент» and sits inside a safe
      box: the home screen aspect-fills it and cuts the sides (the first version lost the mark's left
      edge). Verified on the simulator; the capture procedure is "leave the app with Menu, then take a
      screen-wide screenshot from a UI test".
- [x] «Профиль» tab works end to end against a real account (ADR 0021, ADR 0022): pairing code → confirmed
      on the site → token in the Keychain → profile loaded (display name, login, avatar) → favourites page
      loaded and rendered → «Выйти» deletes the token and the screen returns to pairing with a fresh code.
      Four separate defects were fixed on the way, all found from logs: the account calls needed a clean
      session, every refusal while polling means "keep waiting", re-issued codes had to be polled as a set,
      and the profile request had to leave the cancelled polling task. `ProfileUITests` covers the pairing
      screen; the signed-in path was verified by hand on the simulator and has no automated test yet.
- [x] Keychain persistence checked on the simulator: a `kSecClassGenericPassword` item written by
      `KeychainTokenStore()` is still there after terminating and relaunching the app and after
      `simctl shutdown` + `boot` (`KEYPROBE present=true`). `xcodebuild test` reinstalls the app and the
      fresh install starts without the item, so the UI-test runs are not evidence either way.
- [x] The app no longer deletes a rejected token on the spot: a 403 from `/profile` shows
      «Сессия истекла → Привязать заново» and keeps the item until the viewer asks for a new pairing.
      This is what made a restart look like "the account disappeared".
- [x] Avatars render: a user picture carries `preview`, not `src` (unlike a release poster), and the
      model read only `src`. Covered by a Kit test with a schema-shaped payload.

- [x] Per-episode playback progress: one record per episode in a per-release key, migrating the legacy
      single-object payload on read; the detail screen shows a bar on watched episodes and marks the one
      «Продолжить» would open.
- [x] Favourites from the release detail screen: heart in the hero block, favourite ids read once per
      release, optimistic toggle with rollback; without a paired TV it explains where to pair. Tested for
      the signed-out path only — the real add/remove on a live account was not exercised (it would mutate
      the owner's favourites).
- [x] Catalogue pages cached by request for five minutes (`CatalogCache`): paging back and forth no longer
      re-hits the service. The endpoint has no `ETag` (measured), so this is a client-side cache, not
      revalidation. The `refresh: true` path is wired to filters/search/retry but not asserted by a test.
- [x] «Настройки» tab (ADR 0027): «Автоматически пропускать опенинги» and «…эндинги», both off by default,
      persisted in `PlaybackSettingsStore`. The player reads them once per session. The skip hint is a single
      control now, expiring 30 s after it appears; auto-skip seeks silently and, for an ending, offers
      «Следующая серия» for the same 30 s. The «Смотреть» button and the focus crutches it needed are gone.
      `SettingsUITests` proves the switches flip and survive a relaunch; `PlayerSkipUITests` proves the hint
      takes focus, Select acts on it, it expires on its own, and auto-skip leaves no hint at all.
- [x] Player skip hint: custom control inside `AVPlayerViewController.contentOverlayView` (SwiftUI overlays
      above the player never receive focus), two buttons — «Пропустить опенинг»/«Пропустить эндинг» and
      «Смотреть», hint never hidden by focus (it sits 300 pt up, clear of the transport bar; hiding it on focus
      made the button vanish while the viewer reached for it), focus guides between the two buttons, and
      `EndingOfferResolver` in the kit
      decides between skipping an ending and offering the next episode (15 s tail threshold, five unit tests).
      `PlayerSkipUITests` covers focus, skipping, dismissing and hiding; the actual next-episode switch is a
      content-dependent `XCTSkip` (see ADR 0026).
- [x] Auto-refresh: `AutoRefreshPolicy` + `RefreshLoop` (one timer for both screens). «Новинки» every
      300 s and on returning to the tab after >60 s, favourites every 180 s plus an immediate re-read on
      entering the tab, and the detail screen re-reads the favourite state on every appear. Hidden screens
      and a backgrounded app run no timer at all. Proven by `AutoRefreshUITests`, which watches the
      freshness instant change on an untouched screen with the intervals shortened by
      `-uiTestingRefreshInterval`. The instant reaches the test through a probe element that exists only
      under `-uiTestingRefreshProbe` (ADR 0035), because the caption that used to carry it left the UI.
      The production numbers themselves are not measured by any test.

- [x] Test seam: `App/Sources/Support/AuthTokenStoreFactory.swift` — the launch argument
      `-uiTestingSignedOut` swaps in an `EmptyTokenStore` so the pairing and signed-out-heart tests are
      deterministic while the simulator's Keychain holds a real session. Production never passes the flag;
      the Keychain stays the only token store. A second seam, `-uiTestingRefreshProbe`
      (`App/Sources/Support/RefreshProbe.swift`, ADR 0035), puts the last-refresh instant into the
      accessibility tree as a 1×1 transparent element; without the argument nothing is built at all, which
      `HomeUITests` asserts.

**Confirmed by the account owner (2026-11-17)** on the simulator: the avatar set on the site is now shown
next to the display name, the favourites poster renders, and the profile is still there after restarting
the simulator — so both reported defects are closed against a real account, not only in tests.
- [x] «Каталог» tab with search and filters (ADR 0020): `CatalogView`/`CatalogViewModel` over the Kit's
      catalogue client, single-choice chips for genre/type/year/sorting behind modal pickers, a result
      counter, «Показать ещё» paging and reset. `CatalogUITests` proves the tab loads 1946 releases, a
      genre filter changes the count, typing «маска» through the tvOS keyboard narrows it to 6, reset
      restores it, and a poster opens the release screen.
- [x] Episode cards look like the official site (three columns, full-bleed previews, «N эпизод»,
      length pill) and «Смотреть» opens a modal episode picker with focus on the episode the player
      would have chosen (ADR 0019). Covered by `DetailEpisodePickerUITests` (picker opens with the same
      number of cards as the list, selection starts that episode, Menu closes it without playing).
- [x] Playback progress: the Kit stores one position per release (`PlaybackProgress`/`Store`, 17 tests),
      the player writes it every 5 s and on dismissal, and the detail screen shows «Продолжить» left of
      «Смотреть» with default focus when the position is resumable (ADR 0018). Verified end to end by
      `DetailResumeUITests`: watch ~20 s → exit → reopen → «Продолжить» → the system timeline starts at
      00:24 instead of 00:00, and the record is visible in the app container's `UserDefaults` plist.
- [x] The static Top Shelf artwork renders on the home screen **only while the app icon holds focus**
      (verified after `simctl erase` + install + launch + terminate: dark plate, red glow, red mark).
      With focus on another tile the system shows its own wallpaper, which is why the earlier screenshot
      looked as if the artwork had been dropped — it was never removed, just not focused.

- [x] Device signing is automatic, and the team is **not** in the repository (ADR 0027):
      `CODE_SIGN_STYLE: Automatic` in `project.yml`, the team ID in the gitignored
      `Config/Local.xcconfig`, which `Config/Base.xcconfig` pulls in with `#include?`. Verified both
      ways: with the file a device build signs with the Personal Team; without it `xcodegen generate`
      succeeds and the simulator build with `CODE_SIGNING_ALLOWED=NO` (the CI command) still passes.
- [x] First install on the physical Apple TV (2026-11-26): `xcodebuild -allowProvisioningUpdates`
      signed the app, `devicectl device install` installed it over Wi-Fi, `devicectl device process
      launch` started it, and the live feed loaded from the API on the TV itself. Screen captured with
      `devicectl device capture screenshot` → `docs/screenshots/device-feed.jpg`. The build installed
      came from the working tree that still holds the uncommitted «Настройки» work, so that screenshot
      shows a fourth tab that `main` does not have yet. Procedure, limits and troubleshooting:
      `docs/INSTALL_DEVICE.md`.
- [x] Navigation redesign specified, no app code touched (2026-11-27): live captures of the system TV
      app on the owner's TV in both the expanded and the collapsed state; a throwaway
      `.tabViewStyle(.sidebarAdaptable)` app built for the tvOS 27.2 simulator (`.build/navspike/`,
      gitignored, outside the project) that reproduced the reference look; `docs/NAVIGATION.md` with the
      spec and ADR 0028 with the decision. Outcome: the shell is the **system sidebar**, not a hand-built
      one, and the avatar/clock header is deferred because it needs tvOS 27.0. Phases P1–P5, write scopes
      and the focus requirements are in the spec; nothing is verified about the collapsed state yet,
      because this session had no input channel into the device.
- [x] Navigation shell, phase P1 (2026-11-27, ADR 0028 + ADR 0029): `RootShellView` replaces
      `RootTabView` — `TabView` with `.tabViewStyle(.sidebarAdaptable)`, a `tabViewSidebarHeader`
      (avatar placeholder, «AniTV», clock), «Поиск» as `Tab(role: .search)`, then «Главная», «Профиль»,
      «Настройки». Minimum target raised to **27.0** for the header. `tab.*` strings replaced by `nav.*`.
      Verified: simulator build green, Kit tests green (91), `NavigationShellUITests` passes on the tvOS
      27.2 simulator (focus leaves the panel into the posters and Left brings it back — attachments show
      the collapsed pill), device build signed and installed, and the shell captured on the owner's Apple
      TV. Not verified: Back semantics and per-section path preservation; the six older UI-test files
      still walk focus into the tab bar that no longer exists (P4).
- [x] Navigation shell, phase P2 (2026-11-27): `DesignTokens.screenTopInset` (56, raised to 40 on
      2026-11-28 by ADR 0035) became the single top
      inset, `ScreenHeader` uses it, and «Настройки» lost its private header plus the hardcoded 80/60
      paddings, so all four sections share one frame. Verified with `NavigationSectionsUITests` — it opens
      each section through the new test-only `-uiTestingSection` argument, captures it with the panel
      expanded and collapsed, and shows no title or control under the pill, backgrounds full-bleed.
- [x] Navigation shell, phase P4 (2026-11-27): the UI tests no longer walk a tab bar. `ShellNavigator`
      in `App/UITests/UITestSupport.swift` presses Left into the panel, clamps to the first row with Up,
      steps Down once per row and proves the section by its own marker; `ShellNavigator.focus(_:in:)`
      replaces the twelve `.down`-only walks to a poster card. Eleven test files were ported. Two
      behaviours had to be learned from the running app rather than guessed: the panel's rows focus as
      **anonymous containers** (their `Button`s keep the SF Symbol identifiers but are `Disabled` and are
      not what `hasFocus` reports), and Up stops at the first row instead of wrapping.
- [x] Navigation shell, phase P3 (2026-11-27, partly): `NavigationStateUITests` proves that Back pops a
      section's own stack without changing section, and that a pushed release survives a trip to
      «Настройки» — after the paths moved out of the section views into `ShellNavigationState`, because
      `TabView` unloads a section that is not selected and took the `@State` path with it. **Not** solved:
      focus and scroll restart at the top on return, and the section refetches (caption 13:38:35 →
      13:38:56 across one switch). Encoded as an expected failure, with the fix sketched in
      `docs/NAVIGATION.md` §7. Lifting the view models into the shell was tried and reverted — the feed
      never left its loading state.
- [x] Account moved into the panel header (2026-11-27, ADR 0032): `SidebarHeaderView` now reads
      `GET profile` through its own `SidebarProfileModel` and shows the avatar plus `nickname ?? login`
      («Войти» when unpaired); selecting it opens `ProfileView` as a **cover**, and the «Профиль» row is
      gone. The header is focusable and sits above the rows, so `ShellNavigator` clamps past it — a bug this
      caught: every section press-count was off by one until the header was skipped. The header also
      publishes `signedIn`/`signedOut` as an accessibility value so tests no longer need the cover to learn
      the account state. Both branches are now covered end to end: `SignedOutShellUITests` launches with
      `-uiTestingSignedOut`, reads `signedOut` from the header, opens the pairing screen through it, closes
      the cover with Back and checks the shell is usable afterwards with no favourites rail.
- [x] «Главная» rebuilt as two rails (2026-11-27, ADR 0031): `HomeView` with «Новинки» (same model, same
      auto-refresh) and «Обновления в избранном» (favourites sorted by `fresh_at`, the field `Release` now
      decodes along with `created_at`/`updated_at`). The favourites rail is absent for a signed-out viewer
      and the two rails fail independently. `LatestReleasesView` is deleted; `HomeUITests` covers both the
      rail (signed in **and** signed out branches), `HomeUITests` reads the account state from «Профиль»
      instead of guessing, and the rail was captured with a real account on 2026-11-27 (`home-signed-in`
      attachment). The favourites *order* is still not cross-checked against the service's own ordering —
      it is computed from `fresh_at`, and the same list is not exposed elsewhere to compare with. With the
      account signed in the full UI suite runs 29 tests, of which 28 pass and 1 skips (the ending-hint
      episode is not offered by the current feed) — verified 2026-11-27.
- [x] UI suite de-flaked where it kept failing (2026-11-27): `PlayerSkipUITests` no longer samples the
      transport bar once (the first reading after revealing it is often `0:00`, which used to be judged as a
      failed seek) and no longer gives the hint ~5 s to claim focus inside a 4-second lifetime; the
      catalogue tests wait for the result counter to change instead of sleeping, and a shared
      `UITestWait` helper (`until`, `forDisappearance`, `forLabelChange`) now holds those expectations.
      Three consecutive full runs: 24 passed / 0 failed, with the known ending-hint focus gap recorded as
      an expected failure rather than hidden. Also fixed for real: `leaveToFeed` used to press Menu while
      the feed was still loading, which at a section root sends the app to the Home screen.
- [x] Search and browse split, «Каталог» back in the panel (2026-11-27, ADR 0030): `CatalogView` gained a
      `Mode` (`.search` shows the field, `.browse` shows the chips), the shell gained a fifth row and
      `ShellNavigationState.catalog`, and the pill, screen title and row finally agree. `CatalogUITests`
      now drives the filter tests on «Каталог» and the typing test on «Поиск»; `NavigationSectionsUITests`
      captures five sections. Also fixed a latent test bug: `PlayerSkipUITests.setSwitch` tried to open
      «Настройки» from inside the full-screen player, where the sidebar is unreachable by design.

- [x] **Release page rebuilt, 2026-12-01 (ADR 0060).** Episodes moved from the page into a Liquid Glass panel on
      the right behind «Смотреть» — a transparent `fullScreenCover`, because focus cannot be fenced inside an
      overlay (Left walks into the sidebar past `onMoveCommand`), one column of the unchanged 580 pt cards, panel
      640 pt, focus on the episode «Продолжить» would play, Menu returns focus to «Смотреть». Below the synopsis
      now sit three blocks: «Работа над релизом» (staff from `members`, avatar or initial), «Связанные релизы»
      (two requests: franchises by release, then the franchise; hidden below two parts; «Вы здесь»), and
      «Коллекции» (the six `added_in_*` counters, grouped digits). `EpisodeSection` and `EpisodePickerScreen` are
      gone. 174 Kit tests, all detail UI suites green.
      **Two findings from the tests:** the player saves its position fire-and-forget while the detail screen reads
      it once, so leaving the player just after the 15 s threshold could show «Смотреть» instead of «Продолжить»
      until the screen reopened — **fixed (ADR 0061):** `PlayerModel.stop()` now awaits the final write and
      `PlayerScreen.leave()` dismisses only after it, so one Menu press both saves and leaves; `DetailResumeUITests`
      leaves at 16 s to sit exactly on that race. Also found and still open: on «Поиск» focus never leaves the text
      field, so results are unreachable from the remote (todo).
- [x] **Episode panel polished to the owner's notes, 2026-12-01 (ADR 0062).** «Серии / N серий» heading gone; the
      panel ignores the safe area and keeps **28 pt** to the frame (was 92/92/114 as safe area plus 32), 600 × 1024;
      cards **500** pt instead of 578.67, with **20 pt of side room in the list** — the lift grows a card ~7.7 % and
      was being clipped at the list's leading edge, which squared the left corners and cut the accent ring. Corners
      are back via `.contentShape(.hoverEffect, cardShape)`; the current-episode ring moved inside the lifted subtree;
      the watched bar no longer runs through «N эпизод» (text ends 26 pt from the bottom, bar occupies 10–16);
      episode title 23 pt, «N эпизод» 17, length pill 16.
      **Note for whoever touches this next:** the panel's numbers are asserted by `DetailEpisodePanelUITests`
      (600 / 500 / 1024) and the lift slack is exactly the measured growth — a bigger lift needs a bigger `listInset`.
- [x] **Panel and page blocks, second round, 2026-12-01 (ADR 0063).** The panel **clips its content** to its own
      rounded shape — a tvOS `ScrollView` does not clip what it scrolls, so scrolled episodes were painted over the
      page. Card **440 × 247.5**, panel **540 × 1024**, 3.5 rows visible; title/ordinal/pill **25 / 19 / 18**; text
      block 34 pt from the bottom and the length pill at 24 (it used to sit inside the watched bar's 10–16 band); the
      bottom hint is gone. Grid gaps now follow the lift: **36 pt** staff, **32 pt** collections, asserted by
      `DetailSectionSpacingUITests` (no intersection of the focused frame). «Связанные релизы»: **300 pt** posters,
      48 pt gap, no per-card captions — one inert 40/30 pt panel under the rail fed by the franchise payload,
      «Вы здесь» at the top-right, and the section moved **below «Коллекции»**. Measured: no shadow is drawn under a
      focused card (pixel-identical frames); what reads as one is the card's edge on the glass.
- [x] **Player «Сведения» and the crew tab, 2026-12-01 (ADR 0065).** The system sheet now shows the release's
      synopsis, genre, year and rating (the metadata line reads «Фантастика, Экшен · 2026 · 23 мин · 8,9 HD»), and a
      second tab «Работа над релизом» lists the credits with avatar-or-letter rows through
      `customInfoViewControllers`. `PlaybackInfo` (Kit) carries the facts; no extra request is spent. The sheet paints
      only four slots — artwork and episode count are ignored, and the release title stays in the transport strip;
      the verified table lives in `docs/api-notes.md`. `PlayerInfoUITests` opens the sheet with presses.
- [x] **A panel of our own was tried and dropped, 2026-12-02 (ADR 0068).** `playbackControlsIncludeInfoViews = false`
      plus `customOverlayViewController` do give a panel that looks like the TV app's — still, chips, resume, the
      crew rail inside, with the system transport and quality/audio menus intact (frames 02:25:24–02:25:46). The
      owner saw it and said no: the system sheet is back, the picture is dropped. The API facts stay in
      `docs/api-notes.md`; the code is reverted to `3d72170`.
- [x] **«Настройки» became two levels, 2026-12-02 (ADR 0078).** A root list of four sections with a tile and a
      short explanation on the left and capsule rows on the right, exactly how the system's settings read; the
      poster size moved into a `Menu` with a checkmark on the current value, so the six chips are gone. `Menu`
      rather than `.contextMenu`, because a long press cannot be produced on tvOS. The section path lives in the
      shell, so a switch of tabs returns to the open section.
- [x] **Progress sync is wired into the app, 2026-12-02 (ADR 0077).** The switch lives in «Настройки» and is on
      by default; the player enqueues every local save and marks the last seconds of an episode as watched, and the
      shell reads history once per launch and on becoming active. UI tests run against offline doubles behind an
      explicit launch argument — `TESTMANAGERD_*` is useless for that, it survives in the simulator's environment
      after a run and reaches an ordinary `simctl launch`.
- [x] **The sync queue and the history merge exist, 2026-12-02 (ADR 0076).** `ProgressSyncQueue` holds the latest
      value per episode, sends batches of 50 at 40 writes a minute with one request in flight, keeps unsent items
      across a relaunch and maps `403`/`422`/`429`/transport to stop/drop/back off/retry; `ProgressHistorySync`
      merges `views/history` with a 30 s tolerance and never lowers a local resume point. 218 Kit tests. The
      settings switch and the player hooks came next.
- [x] **The progress-sync spike passed, 2026-12-02 (ADR 0075).** Run from inside the app with the simulator's own
      session on an empty account, cleaned back to empty afterwards: writes are accepted, history reflects them in
      ~114 ms and carries the release, a 10-second window silently swallows later writes, `/views/timecodes` lags
      ~5 s, and a non-existent UUID is accepted with `200`. The client now has `AniLibertyClient+Progress` and the
      models, and `ProgressSyncSpike` stays behind its launch argument as the tool that re-runs the proof.
- [x] **UI-test fixtures no longer pass for history, 2026-12-02 (ADR 0074).** The seeded library wrote three
      fabricated records into the app's own defaults and never removed them, so «Герб демонов — Серия 7» of a
      five-episode release survived relaunches. Every launch now sweeps exactly those three episode identifiers,
      and the caption drops «Серия N» when the release does not publish that episode — the percentage stays.
- [x] **The history card names its episode, 2026-12-02 (ADR 0073).** The bar showed a share with no episode, so the
      caption panel now opens with «Серия 3 · 63 %», built from one integer the model computes and the bar and the
      accessibility value reuse; a record without an ordinal keeps only the percentage. Only the history rail is
      affected — the panel of every other rail is byte-for-byte what it was.
- [x] **The library refreshes itself, 2026-12-02 (ADR 0072).** The rails used to load once and never again:
      `activate()` only asked for a page from `.idle`. Now a changed collection, a favourite, the player's final
      write, a return to the tab or to the foreground revalidate in place — the old content stays until the new
      arrives — and a `RefreshLoop` with `AutoRefreshPolicy.Kind.library` covers time passing (180 s). Two
      appearances in a row cost no request at all (measured with the hidden `LibraryProbe`).
- [x] **One skip pill, and the player's own logic back, 2026-12-06 (ADR 0083).** Build `202612061415` — the one that moved the
      pills into `PlayerHostViewController` (ADR 0082) — broke two things the owner uses every time: **AFR stopped matching** and
      **play/pause did nothing until the interface had been summoned once**. Both came from the host wrapper taking the player's
      place as the presented controller and the press owner. The wrapper is gone: `QualityPlayerViewController` is presented
      directly again, the pills are back in `contentOverlayView`, and «Смотреть» is removed at the owner's word — the offer is one
      «Пропустить» pill, 5 s with autoskip and 10 s without it, after which it simply leaves. The closed bar stayed and is
      implemented inside the player subclass: `showsPlaybackControls = false` before the screen, Select or an arrow reveals it
      once per episode, play/pause toggles the picture without opening it (AVKit answers play/pause only from its bar — measured),
      and a new episode closes it again. The pill is the controller's preferred focus only until the bar has been opened in that
      episode; afterwards it would take the bar's focus back (`PlayerEpisodeNavigationUITests` was red on exactly that). Verified:
      237 Kit tests, build, `swiftformat` 0/267, `swiftlint` clean; `PlayerSkipUITests` 5 passed + 2 environmental skips,
      `PlayerTransportBarUITests` 2, `PlayerSkipPillAppearanceUITests` 1, `PlayerEpisodeNavigationUITests` 5 — all green in the
      lead's own run. Frames in `.build/skip-pills/pill-frame-{0,100,300}ms.png`. **AFR is proven by logs only:** in the simulator
      `DisplayMode` asked for 29.97 Hz both before and after the rollback, so the hardware difference is the topology, and whether
      the television matches again is the owner's to confirm. Also unverified: Reduce Motion, the English locale, and that a pill
      appearing after the bar was opened in the same episode does not take focus.
- [x] **The skip pills left the player's focus and the bar starts closed, 2026-12-06 (ADR 0082).** Build `202612060956` on the
      television showed the left pill taking focus and Select pressing it, while Right never reached the second pill — the press
      scrubbed instead. Measured in the simulator: the pill takes focus, 80 ms later AVKit's `_AVFocusContainerView` (1920×1080) takes
      it back, and the first focus arrives at the pill with its default 60×24 pt body — the «rectangle for a second» the owner saw.
      The pills moved out of `contentOverlayView` into `PlayerHostViewController`, a sibling of the whole player, which hands focus to
      the row explicitly. The owner's row: with autoskip on «Смотреть» leads and is focused, «Пропустить» with the ring is second;
      with it off «Пропустить» leads and is focused. Pills are configured and laid out before they are added, so the first frame is
      the capsule. The transport bar is closed at the start of an episode and after every episode switch and opens on the first press
      (`Up`/`Down` while the pills are up). Play/pause is handled by the host: the responder chain no longer passes through AVKit, and
      forwarding the press there recursed until it crashed. `PlayerSkipUITests` 9 passed + 1 known skip, `PlayerTransportBarUITests` 2,
      `PlayerSkipPillAppearanceUITests` 1, `PlayerEpisodeNavigationUITests` 5, 237 Kit tests, build, `swiftformat` 0/267, `swiftlint`
      clean. Frames in `.build/skip-pills/`. **Not verified:** the television (the owner must check that Right now moves between the
      pills), Reduce Motion, the English locale.
- [x] **The skip pills count down, 2026-12-06 (ADR 0081).** The owner asked for the classic Liquid Glass look and a
      timer on the pill itself: with autoskip on, one pill offers the skip with a 5 s ring and takes it at zero;
      with autoskip off, two pills («Пропустить» with 10 s and «Смотреть») appear, and at zero — or on «Смотреть» —
      both go and the picture stays. The ring freezes while paused, and leaving the segment takes the offer away
      without marking it handled, so a seek back offers it again. The second control could come back because the
      focus question was settled first: two `UIButton`s in `contentOverlayView` do take focus, Left/Right walk
      between them and Select presses the focused one (`PlayerSkipUITests.testBothPillsTakeFocusAndSelectActsOnWatch`).
      That was true in the simulator only — on the television the second pill could not be reached, see ADR 0082.
      The 30 s lifetime is gone; the countdowns are 5 and 10 s, shortened under test by one argument whose
      setting-off value is twice it.
      **Also fixed:** three `PlayerEpisodeNavigationUITests` cases depended on the day's feed (the first poster
      had to have an episode with neighbours) and were red on 2026-12-06; `openFeedAndPlay` now walks up to eight
      cards of «Самое актуальное», checks the episode panel, and fails with a readable message when none fits.
      Frames in `.build/skip-pills/`.
- [x] **Episodes can be marked by hand, and a finished release keeps its card, 2026-12-06 (ADR 0080).** The owner
      asked for two things after `202612052233`: a release whose last episode is watched must stay in «Продолжить
      просмотр», and he wants to mark an episode himself. ▶❚❚ on the focused card in the panel now marks it watched
      and a second press takes the mark off — an ordinary press, not a long one, so XCUITest drives it for real
      (`XCUIRemote.press(.playPause)`); «Просмотрено» / «Не просмотрено» fades on the card for 1.5 s and the panel
      stays open. The switch «Отметка серий кнопкой ▶❚❚» in «Воспроизведение» turns it off, and its caption is the
      only place the gesture is explained — the panel carries no hint line. The rail moved to
      `recentWatchingProgress`: one record per release (the pause, else the finished episode), ordered by the last
      touch of the release, a finished card drawing a full bar and «Серия N · просмотрено». The queue learned a
      second kind of entry, `delete` (`DELETE /views/timecodes`), so taking the mark off reaches the account, and
      old pending entries without a kind read as `post`. 237 Kit tests, 18 UI tests (marking, the switch, the rail,
      library, settings, panel) green; frames in `.build/episode-marking/`.
      **Also fixed on the way:** `DetailEpisodePanelUITests.testSelectingAnEpisodeInThePanelStartsIt` had been red on
      `main` since the info sheet started reading «2026 • 1 эпизод · <title>» — it looked for a label that *begins*
      with the title (ADR 0065). The predicate now looks inside the label.
- [x] **The watch history offered nothing to resume, 2026-12-05 (ADR 0079).** The owner reported that on the
      TestFlight build `202612021541` most releases had lost the position, «even the local one». The records were
      all there — 27 of them, 13 releases with a resumable record — but the screen took the newest record of the
      release and only then asked whether it was resumable, so a finished episode (skip-endings sets `isFinished`)
      or a 0.5 s record written by autoplay on the next episode hid a real pause, and `recentResumableProgress`
      filtered after picking the newest record, dropping the release from the rail entirely. Before the sync there
      were no such records, which is why it looked like a regression in «the local history».
      `resumableProgress(forReleaseAlias:)` is a protocol requirement now and the store filters *before* choosing;
      the rail filters inside its per-release choice; a history entry without `updated_at` is stored with
      `.distantPast` instead of the device clock; and the detail screen moves «Смотреть» to the episode after the
      furthest finished one, keeping «Продолжить» only for a pause that is newer than that episode.
      Verified on the owner's own container copied from the box: the rail went **9 → 13 cards**, the release
      screens **9 → 12 resume buttons** (the thirteenth is the release whose last episode is finished, where going
      back would be wrong), and `tate` now opens episode 9 from a single «Смотреть». 222 Kit tests, the new
      `DetailContinuationUITests` (4 cases, two of them red before the app-side fix) and five `LibraryUITests`
      green, build, `swiftformat` 0/248, `swiftlint --strict` clean.
- [x] **«Медиатека» exists, 2026-12-02 (ADR 0071).** The sixth section: «Продолжить просмотр» built from the
      local progress store (one card per release, a progress bar, no account needed), «Избранное» and the five
      collections from `favorites/releases` and `collections/releases?type_of_collection=`, all through the
      home's `HomeRail` with the same posters, captions and scale. `PlaybackProgress` now carries the release
      title, poster and the episode ordinal, so a history card needs no lookup per title. 187 Kit tests,
      `LibraryUITests` both states, navigation regressions green.
- [x] **The crew cards were scaled to the info card, 2026-12-02 (ADR 0070).** 240×222 with a 31 corner, a 138
      round portrait, and a focus effect of our own — the platform's platter drew a second contour inside the
      card. The rail pane equals the card (222), which is below the info card's 229, so the sheet no longer grows
      and the tab strip sits at 670.
- [x] **The crew cards match the TV app's «В кадре», 2026-12-02 (ADR 0069).** Numbers are taken from a photograph
      of the real panel: plaque 270×260 with a 36 corner, a round 150 portrait, the nickname at 24 and the role at
      18 centred under it, no glass strip under the rail. The rail is 308 pt tall, so the sheet sits at 594 pt on
      both tabs — the test asserts the two edges are equal, which is what the earlier 416 pt rail broke.
- [x] **The crew tab became a rail, 2026-12-02 (ADR 0067).** «Работа над релизом» now draws one horizontal rail of
      200 pt cards (face 168, nickname, role) with a working focus and the poster lift; the tab's compact height
      puts the info sheet at the bottom of the screen like the Apple TV app. The sheet still shows no picture: a
      correctly built `Artwork` metadata item (Data, JPEG data type, applied before playback) is accepted and not
      painted, so the code was removed again and the negative result is recorded in `docs/api-notes.md`.
      `PlayerInfoUITests` checks the cards, the focus and the scroll.
- [x] **Room for the lift, 2026-12-01 (ADR 0064).** The related rail keeps **22 pt** above and below its posters: the
      lift grows a 300 × 450 poster by 20 pt a side, and the old 8 pt below cut the focused card's bottom corners;
      the caption panel lost its own 10 pt so its title stayed put. The episode column steps by **273.5** (26 pt gap,
      was 20) and still shows 3.6 cards. `DetailSectionsUITests` now asserts the focused card's frame lies inside the
      rail's frame; clearance is 2 pt, so a bigger lift needs both rail paddings raised together.

## Next steps (ordered)

1. Ship the build to testers (ADR 0033, `docs/RELEASE.md`): the upload pipeline is done and build
   `202611280951` is in App Store Connect, so what is left is on the owner's side — create the **Internal
   Testing** group, add themselves to it, and install through the TestFlight app on the Apple TV (no Apple
   review for internal testers). Nothing here is code.
2. Finish converting fixed sleeps to expectations if they start flaking again: the player and catalogue
   suites are done (`UITestWait`, polled focus), the detail/profile/settings suites still use
   `Thread.sleep` but have not flaked. The player's ending-hint focus gap is a **product** question, not a
   test one — see the caveat list.
3. Restore focus and scroll when a section comes back (`docs/NAVIGATION.md` §7): `TabView` unloads an
   unselected section, so it returns to the top and refetches. Needs an external `FocusState` in
   `ReleasePosterGrid` (the pattern `EpisodeGrid` uses), a `ScrollViewReader` for the remembered card, and
   the view models lifted above the tabs — the last one was attempted on 2026-11-27 and reverted because
   the feed stopped loading, so start by understanding that failure. A browsable «Каталог» row returns
   once `CatalogView` splits into search and browse (the «Поиск»/«Каталог» wording mismatch goes with it).
4. Watch what happens when the yearly profile expires (it replaced the 7-day ritual; nothing observed yet)
   (in-app error? launch refused?). Re-installing on the TV now signs with the paid team — the procedure is
   still `docs/INSTALL_DEVICE.md`.
5. Exercise the favourite toggle against a live account: the add/remove calls and the rollback path have
   never run with a real token (doing it mutates the owner's favourites, so it needs their go-ahead). Same
   for the `views/history` "continue watching" row, which is not built yet — and «Медиатека» (P5 of the
   navigation spec) depends on both.
6. Replace the borrowed app icon with an original mark before publishing anywhere — see
   `docs/THIRD_PARTY_ASSETS.md`; the current one is AniLiberty's mark, used with their written permission
   (ADR 0025) — so this is no longer a blocker for publishing, only a provenance note.
7. Capture real profile / favourites fixtures: the Kit's are synthesised from the OpenAPI schema. The Kit's
   favourites ids/add/remove also assume the documented shapes (a `204` without a body would need the
   decode relaxed).
8. Watch the advisory `ui-tests` CI job on a real GitHub runner; only then consider making it required
   (ADR 0013). Also pin `xcode-select` if the `macos-26` image starts shipping a different default Xcode.
9. Decide the final product name. The repository is public and the App Store record plus
   `tv.anitv.client` already exist, so a rename now means a new store record — it is no longer a
   pre-publication gate.
10. Nice-to-haves nobody has asked for yet: a disk tier for the catalogue cache (it is memory-only now) and
   a "continue watching" row on «Новинки» from `views/history` — the latter becomes redundant if
   «Медиатека» lands.

## Deferred ideas (agreed, deliberately not scheduled)

### Dynamic Top Shelf — a carousel of fresh releases instead of the static artwork

**What.** Replace the static `Top Shelf Image` with a carousel: posters of the latest releases,
supplied by a **TV Services extension** (`TVTopShelfContentProvider` returning
`TVTopShelfCarouselContent` with `TVTopShelfCarouselItem`s).

**Why it is not done now.** The shipped Top Shelf is a PNG baked into the bundle: it changes only
with a new build. A live strip is a new target, a new bundle identifier, its own signing and its own
cache — a feature, not a tweak. Agreed with the owner on 2026-11-16 to keep the static artwork and
revisit this later.

**What to verify first (a spike, not a design task).**

1. Does a TV Services extension display at all on tvOS 27.2 in the **simulator**, and with a **free**
   Apple Developer account? Nothing about this has been tested in this project yet.
2. How often does the system actually ask the provider for content (on focus? on a schedule? never
   again after the first fetch)? This decides whether "fresh" is even true.
3. Can the extension fetch `GET /anime/releases/latest` on its own? It cannot read the app's cache or
   any app data (no App Groups on the free account), so it needs its own `AniLibertyClient` instance,
   its own `ImageCache`, its own error handling, and it must honour the politeness rule (one request
   per refresh, conditional requests).
4. What does the system do when the extension fails or the network is down — empty carousel, stale
   content, or nothing at all?

**Consequences to accept if it ships.** `AGENTS.md` §2 ("Top Shelf must be either static imagery or
omitted") must be rewritten: its premise is that an extension cannot read app data, which no longer
blocks a self-fetching extension. CI gains a target that cannot be exercised without a booted
simulator plus network. Budget: roughly half a day for the spike, then the carousel design.

**Fallback that needs no extension.** The "Новинки" tab already is the fresh-releases surface inside
the app; if the system turns out to refresh the Top Shelf too rarely to be worth it, keep the static
artwork and drop this idea.

## Installed on the owner's Apple TV (2026-11-27)

Release build signed with the personal team from `Config/Local.xcconfig`, installed and launched on
`Гостиная` (`00008150-000C62CA0101401C`, Apple TV 4K, tvOS 27.2.1) with the procedure in
`docs/INSTALL_DEVICE.md`:

```
xcodebuild ... -destination 'platform=tvOS,id=00008150-000C62CA0101401C' -configuration Release \
  -allowProvisioningUpdates -derivedDataPath .build/DeviceDerivedData build      → BUILD SUCCEEDED
xcrun devicectl device install app --device 00008150-… AniTV.app               → App installed
xcrun devicectl device process launch --device 00008150-… tv.anitv.client      → Launched
xcrun devicectl device capture screenshot … --destination /tmp/appletv-live.png → 1920×1080
```

**Updated 2026-11-27, evening:** the TV now runs the **`feat/sidebar-navigation` build** (`f09e71d`) —
Debug configuration, same personal team, installed with `devicectl device install` and captured again. It
shows the sidebar shell with the rails on «Главная» and a **populated «Обновления в избранном» rail**, so
this TV holds its own paired session in its Keychain (the simulator's session is separate). The profile is
still the free team's seven-day one: it expires around **2026-12-03** unless the paid team is active by
then, in which case re-signing moves to a yearly profile.

The earlier session's screenshot showed the four-tab bar of `main` (`c2973d8`). Signing is `Apple Development: vetalirusa@gmail.com`, team
`9KLFP6C3LT`; a free personal team means the profile lives **seven days**, after which the app stops
launching until it is installed again — that is a property of the account, not of the code.

## CI on the real runner (2026-11-17)

The first run on GitHub did two useful things at once. The **advisory UI suite passed on a GitHub-hosted
`macos-26` runner** — 17 XCUITest tests driving a tvOS simulator, which is the item that had been
"untested on a real runner" since the workflow was written. The required check never ran: the job was
still queued when GitHub dropped it with
*"The job was not acquired by Runner of type hosted even after multiple attempts"* plus a capacity notice,
so the run turned red without a single line of our build having executed.

Two changes followed: the UI job now `needs: build-test-lint` (one macOS job queued at a time was the
actual problem — parallel jobs competed for a single slot), and `workflow_dispatch` was added so a
capacity cancellation is re-run with one click instead of an empty commit. The advisory job keeps
`continue-on-error`, so an upstream API outage still cannot block a merge.

**The run after that fix is green end to end** (<https://github.com/VetalPros/AniTV/actions/runs/44110020328>):
`Build, test, format, lint` — XcodeGen generation, tvOS Simulator build, 82 Kit tests, `swiftformat --lint`
and `swiftlint --strict` all succeeded in ~2 minutes, and the advisory `UI tests` job ran the 17 XCUITest
tests on a booted tvOS simulator successfully in ~13 minutes. That closes the two "never seen on a real
runner" caveats the workflow had carried since it was written. The UI job stays advisory until it has a
track record (the comment in `ci.yml` asks for ten consecutive green runs).

## Publishing (2026-11-17)

The repository is published at <https://github.com/VetalPros/AniTV> (owner's account, public, MIT).
`docs/PROJECT_MEMORY.md` and `AGENTS.md` are committed on purpose: the project is open by design and
`AGENTS.md` §2.2 forbids secrets, so both stay readable. Before the first push the tree was scanned for
personal data (the account holder's nickname and address appear in no file and in no commit) and for
tokens (none). The Kit's `User-Agent` now carries the real repository URL, which is what the politeness
rule in `AGENTS.md` §2.5 asks for — it used to be a placeholder.

**Settled by the service team (ADR 0025):** the icon may stay (their «AL» monogram, permission given in
writing), and the name «AniTV» is allowed. The bundle id `tv.anitv.client` is still a development choice,
not a commitment.

## Open questions for the user

- **Product name** — still deliberately deferred; the working name is `anitv`. The **bundle identifier is
  settled**: `tv.anitv.client`, fixed by the owner on 2026-11-27 (ADR 0033) and carried by the App Store
  record, so renaming the product would need a new record. The directory name is free to change — nothing
  is registered by path any more.
- Whether to enable an Xcode MCP bridge now or after the first successful build.
- **Navigation (ADR 0028, spec `docs/NAVIGATION.md`), asked 2026-11-27:**
  - ~~**Minimum target 26.0 → 27.0?**~~ **Answered: yes, raised** (ADR 0029) — the sidebar header ships.
  - ~~**«Медиатека» now or later?**~~ **Answered: later**, together with its screens (P5); four rows today.
  - **«Поиск»** as a separate screen, or «Каталог» opened with the search field focused (what P1 ships).
  - **Hero carousel on «Главная»** — part of this redesign or its own ADR (the reference's most visible
    element).
  - **Collapsed pill wording** — the section name, which is what the system shows today.

## Known caveats

- Signing is on the **paid** team since 2026-11-27: profiles last a year (the store profile expires
  2027-11-28) and the 7-day ritual is history. **App Groups, Push, CloudKit and Sign in with Apple are
  available but not configured** (ADR 0033) — the deferred Top Shelf carousel is no longer blocked by the
  account, only by its own spike.
- Device Hub is useless without the macOS **Local Network** permission for the app (and for Xcode);
  that, not the network, is the usual reason the device list stays empty while `ping`/Bonjour work
  from the terminal.
- The old `api.anilibria.tv` host is gone (HTTP 410). Only `aniliberty.top` / `anilibria.top` work.
- The tvOS simulator runtime unmounts itself occasionally; `xcrun simctl runtime scan-and-mount` brings it
  back without re-downloading (see Environment facts). A `simctl bootstatus -b` can fail with "cannot
  determine the runtime bundle" on a device that `xcodebuild test` then boots by UDID without trouble.
- **The test account is disposable, but its votes are public.** The account was created for development and
  may be rated, collected and favourited freely (2026-11-28). A signed-in round trip must still read what it
  finds and restore exactly that; the current `DetailAccountUITests` leaves the public count unchanged
  (measured 31 → 31 → 31 on release 10272). Before that rule existed, a few runs moved the count 28 → 31.
- **The section content starts 120 pt below the top of the canvas before our inset is added** — 60 pt of
  window safe area (overscan) plus 60 pt `TabView` keeps clear for the pill, measured with GeometryReader
  probes and XCUITest frames on 2026-11-28; `NavigationStack` adds nothing. The pill's body occupies
  y ≈ 50.5…109, so `screenTopInset = 40` leaves 51 pt of clearance and 0 leaves 11 pt. Both layers are the
  system's: removing either puts content under the pill (measured — poster at 86, title at 100).
- **The sidebar collapses on its own ~6–10 s after launch, with no input** (observed 2026-11-28 on the
  tvOS 27.2 simulator, three launches: expanded at t=5 s and t=9 s, collapsed at t=11 s, 12 s and 30 s).
  `docs/NAVIGATION.md` ties collapsing to a Right press, so either `sidebarAdaptable` auto-collapses an
  idle panel or the focus engine moves focus into the content. Nothing tells the two apart yet — it needs
  an XCUITest. Reproducible as a symptom, `unverified` as a diagnosis.
- **CI now runs on every pull request, and the long-running branch is merged.** Pull request #1 (39
  commits) carried `feat/sidebar-navigation` into `main` on 2026-11-29; the required job went green on the
  `xcode-27` image first. Before that, the branch had never been verified by CI at all: the workflow only
  listens to `main` pushes and to pull requests targeting `main`.
- The device list, pairing and install procedure live in `docs/INSTALL_DEVICE.md`.
- **The App Store icon slot is filled with the service's mark** (borrowed per ADR 0025), flattened from the
  parallax layers into a 1280×768 two-layer stack. That is enough for TestFlight; a public listing should
  use the project's own artwork.
- **The home screenshot shows the signed-in account name** (`AppleTV-App_test`) in the panel header,
  because the capture ran on the signed-in simulator. Before publishing the listing, either rename the
  nickname in the service or re-shoot with the rail hidden — the account name is not something to ship by
  accident.
- **The archive itself needs a signature when Xcode has no account** (measured 2026-12-06): with
  `CODE_SIGN_STYLE: Automatic` from `project.yml`, `xcodebuild archive` fails with `No Accounts` and
  `No profiles for 'tv.anitv.client'`, so the `apikey` route of `scripts/release-testflight.sh` now signs
  the archive manually from `Config/ExportOptions-apikey.plist` (profile `AniTV App Store`, identity
  `Apple Distribution`) and the team from `Config/Local.xcconfig`. Both profiles and the distribution
  identity still live on this Mac and expire 2027-11-30.
- **TestFlight needs three things that live outside the repository**: a paid Team ID in
  `Config/Local.xcconfig`, that team signed into Xcode, and an App Store Connect app record. Without all
  three, `-exportArchive` fails before anything is uploaded (measured 2026-11-27). Builds also expire after
  90 days, so a long-lived testing group needs re-uploads.
- The app is an **unofficial** client of a third-party service: external TestFlight testing passes Apple's
  beta review, so the service's written permission (ADR 0025) is the document to have ready.
- The UI suite is **timing-fragile**: it drives the remote with fixed `Thread.sleep` choreography, so a full
  run can fail one or two tests that pass on their own — observed 2026-11-27 in different tests on
  different runs (2026-11-27: «The expiring hint never held focus», «The skip did not move the playhead (0s)»
  in `PlayerSkipUITests`; «the genre filter did not apply» in `CatalogUITests`). `CatalogUITests` was made
  deterministic that day; the player-hint assertions still flake, and they measure playback timing, not
  navigation. One *real* bug was hiding among those flakes: `PlayerSkipUITests.leaveToFeed` pressed Menu
  while the feed was still loading, which at a section root hands the screen to tvOS — fixed by pressing
  Menu only while the player or the detail cover is on screen.
- **Player hint focus (product issue, `unverified` as a diagnosis):** after auto-skipping the credits the
  «Следующая серия» chip is on screen but does not take focus within 8 s, while the opening hint does.
  `PlayerSkipUITests` records it as an expected failure; ADR 0027 promises the hint claims focus, so this
  is either a race in the focus grant or a difference between the opening and ending paths.
- `TabView` with `.sidebarAdaptable` **unloads the content of a section that is not selected**: the
  section's `@State` (view model, path, focus, scroll) is destroyed and rebuilt on return. Paths must live
  in `ShellNavigationState`; focus, scroll and loaded data do not survive (measured 2026-11-27).
- The sidebar's rows expose `Button`s with the SF Symbol identifiers (`house`, `gearshape`, …) but those
  buttons are `Disabled`; the focus engine reports an **unnamed container** per row instead. Tests must
  therefore walk the panel geometrically (`ShellNavigator`), not by identifier, and must not expect Up to
  wrap — it stops at the first row.
- `TabView` + `.sidebarAdaptable` on tvOS: **verified** 2026-11-27 in the simulator — the panel expands
  over the content, collapses to a section pill when focus enters the posters, and Left from the first
  poster column returns focus to the panel (`AniTVUITests/NavigationShellUITests`). Its panel is narrower
  than the TV app's and it draws no chevron in the collapsed pill on tvOS 27.2, which the owner may or may
  not want matched.

## Known tooling options (not installed)

- `dsh-xcode-mcp` (54 `mcp__xcode__*` tools, config-only, wraps Apple's `xcrun mcpbridge`).
- `dsh-xcode` (6 tools; requires Xcode 26.3+ and Xcode ▸ Settings ▸ Intelligence ▸ *Allow external
  agents to use Xcode tools*).
- `xcodebuildmcp@2.7.0` (third-party fallback).
- Decision deferred until the first real build is needed.
