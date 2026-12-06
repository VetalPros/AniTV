# DECISIONS — append-only log

Format: `## NNNN — Title (YYYY-MM-DD)`, then Context / Decision / Consequences.
Append only. To change a decision, add a new entry that supersedes the old one.

---

## 0001 — tvOS 26.0 as the single minimum target (2026-11-10)

**Context.** The client must look and feel like a first-party Apple TV app, including Liquid Glass.
`glassEffect(_:in:)` and `GlassEffectContainer` exist only on the 26.x SDKs; supporting older tvOS
would require availability branches and two visual languages.

**Decision.** Ship for tvOS 26.0+ only. No `#available` compatibility code, no fallback UI.
The shared Kit declares `platforms: [.macOS(.v14), .tvOS(.v26), .iOS(.v18)]` so that it can be
built and unit-tested with the host toolchain (`swift test`) without a simulator.

**Consequences.** Users on tvOS 18/25 cannot install the app. The codebase stays small and has one
visual language. The Kit's lower iOS/macOS floors keep the CLI test loop fast.

---

## 0002 — Monorepo with a shared `AniLibertyKit` package (2026-11-10)

**Context.** tvOS now, iOS/macOS later. Duplicating models, API client and caching across targets
is the classic way to fork a codebase by accident.

**Decision.** One repository: `AniLibertyKit` (SPM, `Models/`, `API/`, `Cache/`, `Player/`) plus thin
platform targets that only contain UI and platform glue. Business logic never lives in views.

**Consequences.** The Kit is testable without a running app; platform targets stay small; adding
iOS/macOS later means adding a target, not a rewrite. Discipline is required: no networking in
`App/Sources`.

---

## 0003 — TestFlight-only distribution on a free Apple Developer account (2026-11-10)

**Context.** The user owns a free Apple ID and does not intend to publish to the App Store.
Free accounts cannot use App Groups, CloudKit, Push, Sign in with Apple, or TestFlight itself.

**Decision.** Target TestFlight/ad-hoc for the long term, but design so the app works under
free-account limits today: no App Groups, no CloudKit-dependent features, no push. Favourites,
watch history and timecodes are stored **server-side** through the AniLiberty API
(`/accounts/users/me/...`), which is what a paid account would have used CloudKit for.
Top Shelf stays static or absent.

**Consequences.** 7-day provisioning expiry must be documented for testers (and re-signing is a
routine task). Any future "premium" feature must not rely on entitlements the project cannot ship.

---

## 0004 — XcodeGen instead of a committed `.xcodeproj` (2026-11-10)

**Context.** `project.pbxproj` is a merge-conflict generator, and this project expects parallel
work by multiple agents.

**Decision.** `project.yml` is the source of truth; `.xcodeproj` is generated (`xcodegen generate`)
and never committed. Schemes, targets and build settings are declared in YAML.

**Consequences.** Contributors must run `xcodegen generate` before building (documented in README and
`AGENTS.md`). CI generates the project too. Parallel agents never fight over a binary-ish plist.

---

## 0005 — No third-party dependencies (2026-11-10)

**Context.** Typical needs are networking, image loading and caching — all achievable with
Foundation/AVFoundation, and third-party packages are the main source of supply-chain risk in an
open-source project that people will build with a free Apple ID.

**Decision.** `Package.swift` keeps an empty `dependencies` array. API client, image cache
(actor + `URLCache` + in-memory LRU), HLS URL handling and OTP login are written in-house.
Any exception requires its own ADR entry here.

**Consequences.** More code to own, but no dependency churn, no abandoned packages, and a fully
auditable supply chain.

---

## 0006 — Native-only UI, Liquid Glass via system materials (2026-11-10)

**Context.** "Maximum natively, by all Apple canons" is an explicit user requirement.

**Decision.** SwiftUI + Observation (`@Observable`), system components (`TabView`, `NavigationStack`,
`AVPlayerViewController`), Liquid Glass through `glassEffect`/`.ultraThinMaterial`. No custom blur,
no imitations of system chrome, no web views for core UI. Focus handling is implemented with the
focus engine (`prefersDefaultFocus`, `FocusState`, `.onMoveCommand`), not with manual hit testing.

**Consequences.** Some bespoke visual ideas may be impossible or need to be reshaped to Apple's
patterns. In exchange the app feels native, gets system accessibility for free, and survives OS
redesigns.

---

## 0007 — Agent Teams as the default execution model (2026-11-10)

**Context.** The project is developed through DSH sessions; context does not persist between them,
and single-agent work serialises independent chunks.

**Decision.** Non-trivial work is split across DSH Agent Teams ("Команда Агентов"): a shared task
board with disjoint write scopes, teammates for independent chunks, the Lead for integration,
verification and commits. Rules are written down in `AGENTS.md` §3.

**Consequences.** Faster on parallelisable work, but requires discipline: a teammate's report is a
claim, not evidence, and the Lead must run the build and tests itself.

---

## 0008 — MIT license (2026-11-10)

**Context.** The project is fully open source and permissively licensed forks are welcome.

**Decision.** MIT (`LICENSE`, "Copyright (c) 2026 AniTV contributors"). Confirmed by the project
owner.

**Consequences.** Forks may ship closed derivatives — accepted. No patent grant (unlike
Apache-2.0); revisit only if patent concerns appear.

---

## 0009 — Build with Xcode 27.2 / tvOS SDK 27.2, deploy to 26.0 (2026-11-10)

**Context.** The only toolchain on the machine is Xcode 27.2 with the tvOS 27.2 SDK and simulator
runtime. Decision 0001 fixed the deployment target at 26.0.

**Decision.** Build and test with the installed 27.2 SDK; keep `IPHONEOS_DEPLOYMENT_TARGET`-style
tvOS deployment target at **26.0**. No second SDK is installed.

**Consequences.** Every API used must be available in tvOS 26.0, not 27.x — the compiler warns but
runtime failures are what matter, so anything newer must be guarded by `#available` or avoided.
The simulator runs 27.2, so 26.0-only behaviour is never exercised directly; that is accepted until
a real device or a 26.x runtime is available.

---

## 0010 — Modifier ordering belongs to SwiftFormat, not SwiftLint (2026-11-10)

**Context.** SwiftFormat 0.64.6 and SwiftLint 0.65.1 demand opposite modifier orders for
`nonisolated` members. The formatter writes `private nonisolated static func …`; the linter's
`modifier_order` rule wants `nonisolated private static func …`. SwiftLint 0.65.1 has no
`nonisolated` token in `preferred_modifier_order`, so any attempt to align the order is rejected
with "Invalid configuration" and the rule silently falls back to its default. Running both gates
therefore made the two tools fight over the same two files, with no convergent state.

**Decision.** `modifier_order` is listed in `disabled_rules` of `.swiftlint.yml` (with the reason
written next to it). Modifier ordering is owned by SwiftFormat and still enforced in CI through
`swiftformat --lint .`, which runs before `swiftlint --strict`. No other rule is relaxed.
Additional consequence recorded at the same time: `identifier_name` excludes the geometry
identifiers `x`, `y`, `i`, `j`, `dx`, `dy`, which are meaningful in layout code.

**Consequences.** One gate owns this concern instead of two contradictory ones; anything a
formatter normalises must not also be policed by the linter. Revisit when a SwiftLint release
accepts `nonisolated` in `preferred_modifier_order` — then the rule can be re-enabled in the
formatter's order.

---

## 0011 — Shared error mapping on the Kit type, not per view model (2026-11-10)

**Context.** Two view models (`ReleaseDetailViewModel`, `LatestReleasesViewModel`) each carried an
identical `mapError` helper, and both tripped the SwiftLint/SwiftFormat `nonisolated` modifier-order
conflict (ADR 0010) because the helper needed `nonisolated static func`.

**Decision.** The mapping lives once as an extension on the Kit type
(`AniLibertyError.mapped(_:)` in `App/Sources/Support/AniLibertyError+Mapping.swift`). A non-actor
type's extension is implicitly `nonisolated`, so no attribute — and therefore no ordering conflict —
is involved.

**Consequences.** Duplication removed, and the tool conflict can no longer recur through this path.
The mapping stays in the app (not the Kit) because it converts transport-level errors into the Kit's
error type and would otherwise pull Foundation networking semantics into the Kit's public surface.

---

## 0012 — UI verification goes through XCUITest, and the detail screen claims focus itself (2026-11-11)

**Context.** The first vertical slice was proven only as far as "the feed renders real data": the
installed Xcode ships **no `Simulator.app`** (`find /Applications/Xcode.app -name Simulator.app`
returns nothing, and `open -a Simulator` fails with "there is no such file"), so neither a human click
nor AppleScript/System Events can deliver input to the tvOS simulator. `simctl` has no remote-input
command at all. A `bundle.ui-testing` target (`AniTVUITests`, driven by `XCUIRemote`) is then the only
way to exercise the remote, and it is also the only repeatable one.

Writing that test surfaced a real defect rather than a test problem: after the detail screen was
pushed, nothing on it held focus, so a Menu press was handled by the system and backgrounded the app
instead of popping the navigation stack. A pushed screen that refetches its own data has no focusable
content at push time, and the focus engine does not pick one up when the content arrives.

**Decision.** Keep the end-to-end scenarios as XCUITests in `App/UITests/`, assert on
`accessibilityIdentifier`s rather than on coordinates or Russian strings, and take screenshots as
`XCTAttachment`s so the evidence survives the run (`docs/screenshots/` is exported from them). The
detail screen declares `defaultFocus(_:priority: .userInitiated)` on its primary action (the synopsis
toggle when the release is not playable) and re-requests focus once after the push transition, because
the engine drops requests made during the transition.

**Consequences.** "The screen compiles" and "the screen works" are now separable: `-only-testing:
AniTVUITests` answers the second question, and it is the only path to it in this environment. The test
depends on the live AniLiberty API and a booted simulator, so it is slow and it is advisory in CI
(ADR 0013). Each new interactive surface is expected to come with an identifier and a scenario.

---

## 0013 — The UI test job in CI is advisory, not required (2026-11-11)

**Context.** The `ui-tests` job runs the XCUITest suite on a GitHub-hosted macOS runner. It boots a
tvOS simulator (slow and, on a developer machine, occasionally wedged), waits for the live AniLiberty
API, and had never been executed on a hosted runner when it was written — the only evidence is green
local runs.

**Decision.** Add the job as an **advisory** check: `continue-on-error: true` on the test step, the
failing `.xcresult` uploaded as an artifact and a warning written to the job summary. `build-test-lint`
stays the required gate. The job is not listed in branch protection as required.

**Consequences.** A red UI run is visible but never blocks a pull request, and the failure mode of the
job itself (runner image without a tvOS runtime, tool download failing) cannot turn `main` red. Promote
it to required by deleting `continue-on-error: true` after a track record on that runner; if it turns
out to be flaky only because of simulator boot time, move it to a `schedule:` trigger instead.

---

## 0014 — Quality switching is a modal chooser, not a transport-bar item (2026-11-11)

**Superseded by ADR 0016 (2026-11-13):** a single `UIMenu` in the same API *is* reachable, so the
modal chooser described below no longer exists. The findings about flat `UIAction`s and about a
SwiftUI overlay drawn over the player still hold.

**Context.** The player had no way to change stream quality. The sanctioned hook,
`AVPlayerViewController.transportBarCustomMenuItems`, was implemented first: one `UIAction` per
quality, each carrying a rendered "1080p / 720p / 480p" image (tvOS renders these items from their
image only — the title never appears on screen, it stays the VoiceOver label). The items did appear
in the transport bar and were listed in the accessibility tree as `Cell`s with the right labels. They
were still unusable: with a tree dump taken between remote presses, focus sat on the pill only until
the first arrow press, after which the player view took focus (`Other` covering the whole screen) and
the items could never be reached again — no press sequence found a path back. The same happened to a
SwiftUI row drawn over the player: it received default focus, and the first arrow press handed focus
back to AVKit, whose transport bar owns every direction while the player is on screen.

**Decision.** The player shows one glass pill with the running quality (`player.qualityButton`,
top-trailing, holding default focus when the player opens). Choosing it presents
`QualityPickerScreen` through `fullScreenCover`: a modal that gets the focus engine to itself exactly
like the player does when the detail screen presents it, with one large button per available stream
and the current one checked. Selecting replaces the player item and seeks back to the playhead
(`PlayerModel.selectQuality`).

**Consequences.** Quality switching works with the remote and is covered by a UI test. It is not part
of the system transport bar, which is a departure from "no custom transport UI": the system genuinely
cannot express the choice here, and the alternative — items that render but cannot be focused — is
worse than an honest app-level control. The system timeline, info panel and scrubbing stay
first-party and untouched. Revisit if AVKit starts giving transport-bar items focus.

---

## 0015 — The detail screen must not disable scroll clipping (2026-11-11)

**Context.** The release detail screen pushed from the feed never scrolled: five Down presses left the
screen pixel-identical and `detail.episodeCard` never entered the accessibility tree, so genres, the
synopsis and the whole episode list were unreachable (found by the user on a manual run, reproduced by
an XCUITest probe). Two causes compounded: `.scrollClipDisabled()` on the `ScrollView` makes it report
its entire content as visible, so the focus engine believes everything is already on screen and never
scrolls; and `LazyVGrid` only instantiates cells that intersect the visible area, so the episode list —
whose first row is below the fold — had no cells at all, hence nothing focusable, hence no reason for
anyone to scroll.

**Decision.** Drop `.scrollClipDisabled()` (a comment in the view says why it must not come back), and
build the episode list with the eager `Grid` instead of `LazyVGrid`. A release has a handful of
episodes, so rendering them all costs nothing.

**Consequences.** Down/Up walk the whole screen with the focus engine scrolling it, which the new UI
test asserts by focusing an episode card and playing it. The same trap applies to any future
scrollable screen: `scrollClipDisabled` + lazy containers is a combination that silently disables
remote navigation.

---

## 0016 — Quality is a `UIMenu` in the system transport bar (2026-11-13)

Supersedes ADR 0014, which concluded that the transport bar cannot host a usable quality control.

**Context.** ADR 0014 was written after flat `UIAction`s passed to
`transportBarCustomMenuItems` rendered in the bar but never took focus: with a debug tree dump taken
between remote presses, every arrow press handed focus back to `AVPlayerViewController` and the items
were unreachable. Re-testing that conclusion with the *other* shape of the same API changed it: one
`UIMenu` (title, image, one action per stream) becomes a real transport-bar button that the focus
engine reaches and that opens the system popup menu. The remaining difficulty is only traversal —
the bar's focus order is not "two presses to the right" but a system collection order, so the UI test
walks it instead of assuming a path.

**Decision.** The quality control is one `UIMenu` entry in `transportBarCustomMenuItems` whose image is
the running quality drawn as text ("1080p"), because tvOS renders these entries from the image alone
and never shows the title. It therefore appears and disappears with the transport bar — no permanent
overlay over the video — and the popup is the system one («Качество», 1080p ✓ / 720p / 480p). The
modal `QualityPickerScreen` and the floating pill from ADR 0014 are deleted.

**Consequences.** The player has no custom chrome again: one system entry, the system menu, the
system timeline. The entry is re-applied only when the selected quality or the stream list changes, so
it does not close under the viewer's finger. Cost: the entry has no accessibility identifier (it is a
system element), so the UI test addresses it by its localized title and walks the bar to focus it.

---

## 0017 — The app icon is the upstream service's mark (2026-11-13)

> **Corrected 2026-11-17 by ADR 0025.** The mark is *AniLiberty's*; «AniLibria» is a different brand that
> belongs to unrelated people. The use is now permitted in writing, so the "risk we knowingly accept"
> framing below is history, kept as written at the time.

**Context.** The build had no icon at all: `Assets.xcassets` contained only `AccentColor`, so actool
warned that no `App Icon & Top Shelf Image` collection existed and the app appeared on the tvOS home
screen as a white placeholder. The user asked for the icon of the official Android TV app, pointing at
<https://github.com/anilibria/anilibria-app>.

Two facts about that source: the repository is **GPL-3.0** while this one is MIT, and the artwork is
the service's brand mark — the very thing `AGENTS.md` §1 forbids using as product identity.

**Decision.** Take it anyway, at the owner's explicit request, and record the trade-off instead of
hiding it: the monogram was extracted from `ic_launcher-playstore.png`, re-composed into tvOS layers
(`Back` plate + `Front` mark, 400×240 and @2x) plus a static Top Shelf image, and
`docs/THIRD_PARTY_ASSETS.md` states the provenance, the GPL-3.0 origin and the trademark caveat with
the instruction to replace the mark before publishing.

**What it cost to make it work** (all found by compiling, not by reading docs):
- A brandassets entry with `size: 1280x768` makes the whole image stack 1280×768, and then the last
  layer must fill it — which contradicts the 400×240/800×480 layer sizes tvOS actually renders. With
  `size: 400x240` every rendition (flattened + radiosity, 1x and 2x) is produced.
- Layers must be named `Back` and `Front` and live in `Content.imageset` folders with both scales.
- The **first** entry in `layers` is the visible one; with the plate listed first the icon rendered as
  a plain red rectangle with no mark (seen on the simulator home screen), so the mark layer comes first.
- A plain `AppIcon.appiconset` is not an option for this SDK: actool reports the image as an
  "unassigned child" and emits nothing.

**Consequences.** The app has a real icon and a static Top Shelf image.
One more property of the format, learned the same way: the system **aspect-fills** the Top Shelf
artwork and cuts the sides, so the first version — mark at 8.5 % of the width — came out clipped on
the home screen. The artwork is now composed inside a safe box (left margin 14.5 %) with the wordmark
and the "неофициальный клиент" note next to the mark.
 Note for future sessions: the
Top Shelf is only drawn while the app tile holds focus on the home screen; with focus elsewhere the
system shows its own wallpaper, so an unfocused screenshot proves nothing about the asset. The licensing and trademark questions are open by design and are tracked in
`docs/THIRD_PARTY_ASSETS.md` — resolving them means commissioning an original mark, which is a
product decision, not a coding one.

---

## 0018 — Playback progress lives in the Kit, one record per release (2026-11-16)

**Context.** The viewer had no way back into an episode: the player forgot the position the moment it
was dismissed. The data is small (a position, a duration, a timestamp), but it sits behind the same
rule as everything else here — logic in the Kit, thin views — and it needs to survive relaunches,
which rules out in-memory state.

**Decision.** `AniLibertyKit/Persistence/` owns it: a `PlaybackProgress` value with the resume rules as
pure logic (resumable only past 15 s and not inside the last 30 s; unknown duration means only the
lower bound applies), a `PlaybackProgressStoring` protocol for injection, and a `PlaybackProgressStore`
writing one JSON object per release alias into `UserDefaults`. The store is a `Sendable` class rather
than an actor: Swift 6 region isolation refuses to hand a non-`Sendable` `UserDefaults` to an actor's
initialiser, and thread safety is `UserDefaults`'s own documented guarantee.

**Consequences.**
- The app stores honestly — even a position the Kit considers unresumable is written — and the UI asks
  `resumableProgress(forReleaseAlias:)`. One place decides what "resumable" means.
- One position per release, not per episode: watching another episode moves the single record, so
  «Продолжить» always returns to the most recently watched episode of that release.
- The detail screen waits for the release before taking focus, so the button it focuses is the one that
  matches the stored progress. Tests that assert "the screen took focus" accept either hero action.

---

## 0019 — Episode cards follow the site, and «Смотреть» asks which episode (2026-11-16)

**Context.** The user compared the release screen with the official site and asked for the site's
episode grid: full-bleed previews in three columns with the title, «N эпизод» and a length pill over
the still. They also asked for «Смотреть» to stop guessing which episode to start and offer a choice.

**Decision.** The card is rebuilt as an overlay (`EpisodeCard`): the preview fills it, a bottom scrim
carries the text, the length sits in a pill, and focus scales and outlines it like every other card.
The eager three-column `Grid` moved into `EpisodeGrid`, the section into `EpisodeSection`. «Смотреть»
presents `EpisodePickerScreen` — a `fullScreenCover` with its own focus engine, default focus on the
episode the player would have chosen (the resumable one first), Menu closing it without playing.
«Продолжить» deliberately does not open the picker: it means "go on with exactly that episode".

**Two parts of the site's UI are consciously not reproduced**, and the report says so rather than
faking them:
- the «⋮» button in the card's corner — on tvOS it needs its own focusable control inside a focusable
  card and a behaviour nobody has defined;
- the «Просмотрено N из M» counter — the progress store keeps one record per release, so the app
  cannot honestly count how many episodes were watched. That becomes possible with the per-episode
  progress listed in the roadmap.

**Consequences.** Episodes are now three per row, so a release with many episodes makes the detail
screen taller; the picker is the quick path. The UI tests that used to assume Select on «Смотреть»
starts playback now assert the picker leg first — the behaviour change is covered, not worked around.

---

## 0020 — The catalogue is a search field over chips, and the grid must not steal focus (2026-11-16)

**Context.** The «Каталог» tab was a placeholder. The API offers one paged endpoint with everything
under an `f` object (`POST /anime/catalog/releases`), plus five reference endpoints for the filter
values; the useful numbers are recorded in `docs/api-notes.md`.

**Decision.**
- **One filter chip per dimension**, single choice each: genre, type, year, sorting. Genres are not
  multi-select because the API *intersects* them — `[25]` returns 147 releases, `[25,24]` returns 10 —
  so a multi-select would quietly produce empty screens.
- **Year is sent as a one-year range** (`from_year = to_year`), because the reference years are not
  contiguous (1997 is missing) and a continuous range would invent values.
- **Search is a real `TextField`** with the system keyboard, debounced 400 ms, and the empty string is
  sent as "no search" rather than as an empty query.
- **Paging appends; filtering replaces.** A filter change resets to page 1, «Показать ещё» appends and
  de-duplicates by release id.
- **The results grid gives up its default focus** (`ReleasePosterGrid(takesDefaultFocus: false)`): with
  it, entering the tab jumped straight into the posters and the search field never got focus. The tab
  now opens on the search field.

**Focus layout, learned the hard way.** With the chips *inside* the grid's scroll view, the focus
engine never reached them: entering the screen landed on the first poster row and Up from the grid
went straight to the tab bar. Moving the controls back out, above the scroll view, produced a working
chain (tab bar → search field → chip row → grid and back). The chips row is one focus section, and
Down from the search field lands on the chip under the field's centre — usually «Год», not «Жанр» — so
the UI test walks that row leftwards instead of pretending the first chip is one press away.

**Verified end to end** by `CatalogUITests`: the tab loads 1946 releases, a genre filter changes the
count and shows on the chip, typing «маска» into the system keyboard narrows the catalogue to 6
results (the same number the API returns when asked directly), reset restores the full count, and a
poster still opens the release screen.

---

## 0021 — Signing in on a TV is a pairing code, not a password form (2026-11-16)

**Context.** The «Профиль» tab needs an account: the service's favourites and history endpoints are
bearer-authenticated. On a ten-foot UI with a directional remote, a login/password form is hostile —
and it would have put a password through our own code path for no reason.

**Decision.** The tab signs in by device pairing: `POST /accounts/otp/get` with a per-install device id
returns a six-digit code that lives five minutes; the viewer enters it on the site or in the mobile
app; the TV polls `POST /accounts/otp/login` every three seconds and trades the accepted code for a
token. The token goes straight into the Keychain (`AuthTokenStoring`/`KeychainTokenStore`), never into
`UserDefaults`, a log line or a view. A rejected token (403 on `profile`) is deleted silently and the
screen returns to pairing instead of showing an error. The password flow exists in the Kit for other
clients but the TV screen does not use it.

**Two behaviours of the live service shaped this.**
- `otp/login` answers **500 `{"message":"Server Error"}`** while the code is not yet accepted. That is
  now a dedicated, documented `otpNotAccepted` case — treating it as a failure would have made the
  polling loop give up immediately.
- Repeating `otp/get` with the **same** device id returns the **same** code and expiry (verified with
  curl). A «Обновить код» button would therefore have done nothing visible, so refreshing rotates the
  stored device id first; the id stays stable across launches and only changes on an explicit refresh.

**Consequences.** Pairing works without ever handling a password, and the app has no login form to
secure. What the tab cannot prove by itself is everything behind the token: the profile view, the
favourites grid, «Выйти» and the dead-token branch have never run against the live service, because
this project has no account to accept a code with. They stay marked 🚧 in the README until someone
with an account completes the pairing once.

---

## 0022 — Pairing works, and the fixes were outside the API (2026-11-17)

ADR 0021 described the pairing design; making it actually work took four separate defects, each one found
from a log rather than a guess. They are recorded because the same shapes will bite again.

1. **The handshake needs a clean session.** `otp/login` answered 403 "This action is unauthorized."
   from the app's shared `URLSession`, while curl — and a macOS test process — got the documented answer
   (500 while pending, 200 with a token once accepted). The pairing and account calls now use
   `URLSessionTransport.ephemeral()`, and the initializer that installs `URLCache.shared` was taught not
   to reinstate it for that session.
2. **Any refusal while polling means "keep waiting".** The endpoint documents 401 for "OTP not bound to a
   user" but answers 403; a 500 is what curl gets. Both map to `otpNotAccepted`, and only 422 (the code
   itself is rejected) stays a real error.
3. **Codes can be re-issued under a new device id.** «Обновить код» rotates the device id because the
   service returns the same code for the same id; rotating orphans whatever was already being typed. The
   screen now remembers every code it asked for, drops expired ones and polls the whole set.
4. **The profile request hung because it ran in a cancelled task.** After the token arrived, the polling
   task cancelled itself and then awaited the profile call from inside; the `URLSession` child it needs
   never started, so the call never returned — no timeout, no error, and the screen kept the pairing
   panel. Loading the profile from a fresh task fixed it, and the call is now also wrapped in a
   watchdog with a shared-session fallback.

**Verified end to end with a real account** on the simulator: pairing → token in the Keychain → profile
200 (472 bytes) → favourites page 1 → the UI shows the display name, the login and the favourites grid →
«Выйти» deletes the token and returns to a fresh pairing code. No screenshot of that state is committed:
it carries the account holder's name and address.

---

## 0023 — Per-episode progress, favourites from the detail screen, and a catalogue cache (2026-11-17)

Three features asked for together; the decisions that are not obvious:

**Progress is stored per episode, in one key per release.** `PlaybackProgress` always carried
`episodeID`, but the store kept a single record per release, so watching episode 5 overwrote episode 3 and
«Продолжить» could only ever offer one position for the whole title. The key
`tv.anitv.playbackProgress.<alias>` now holds a JSON array of records. `progress(forReleaseAlias:)` returns
the most recent one by `updatedAt` (ties go to the further position, the more informative point), and
`progress(forReleaseAlias:episodeID:)` returns one episode. The first `save` after the update rewrites a
legacy single-object payload into the array shape; nothing is lost, and a test writes the old payload by
hand to keep that promise honest. Downgrading is not supported: an older build reads the array as "no
data", which is recorded on the store's documentation.

**Favourites use the documented mutation endpoints.** `GET /accounts/users/me/favorites/ids` answers a
plain array of integers; `POST` and `DELETE /accounts/users/me/favorites` take `[{"release_id": 9023}]`
and answer with the resulting list of identifiers, so the UI can settle the heart without a second request.
The `DELETE` carries a body, which `URLSession` supports but which has to be set on the request explicitly.
These go through the same clean account session as the profile: the shared session is answered with 403 by
this service (ADR 0022). The shape comes from the OpenAPI document — no authenticated call has been
captured yet, and the tests say so.

**The catalogue is cached by query, not by HTTP validator.** Measured on 2026-11-17:
`POST /anime/catalog/releases` replies `cache-control: no-cache, private` and carries **no** `etag`, and a
request that sends `If-None-Match` still gets `200` with the whole body. A conditional request therefore
saves nothing, so the kit keeps its own actor, `CatalogCache`, keyed by page + limit + a fingerprint of the
filter (value order does not matter). Entries live five minutes and the cache holds a bounded number of
pages, dropping the oldest insertion; `catalog(page:limit:filter:refresh:)` bypasses and rewrites the entry
when the viewer asks for a refresh or changes the filter. The cache is in memory only: a relaunch pays for
the first page again, which is acceptable at this size and avoids inventing an eviction policy for a disk
tier nobody asked for.

---

## 0024 — Screens keep themselves fresh, on a policy rather than on guesses (2026-11-17)

The complaint was concrete: a release added to favourites on the website shows up there immediately, but
the app kept the list it had loaded when the tab was first opened, and «Новинки» only ever reloaded on
launch. Both screens now refresh themselves.

**One policy, one timer.** `AutoRefreshPolicy` owns the numbers and the launch-argument overrides;
`RefreshLoop` is the only implementation of "when do we reload". Screens call `setVisible` from
`onAppear`/`onDisappear`/`scenePhase` and nothing else — there is no second timer to drift.

**The numbers.** «Новинки» reloads every 300 s: a feed of fresh episodes does not change faster, and one
request per five minutes per TV is invisible for the service while the grid still feels live. Favourites
reload every 180 s, but the interval is the *secondary* trigger there — coming back to the tab after more
than 60 s away reloads immediately, which is exactly the "added it on the site, went back to the TV" case.
A shorter staleness window would refetch on every quick look at «Каталог».

**Polite by construction.** Nothing runs while a screen is hidden or the app is in the background: the loop
is *cancelled*, not paused, so a TV left on a shelf makes no requests. A background reload never enters the
loading state, and when the payload is unchanged the model keeps the same array, so focus and scroll are not
disturbed (a tvOS grid that rebuilds under the remote is worse than stale data).

**Testability.** A five-minute interval cannot be observed in a UI test, so the two intervals are injectable
with `-uiTestingRefreshInterval` and the staleness window with `-uiTestingStaleAfter`, read through the same
factory pattern as `-uiTestingSignedOut`. Production never passes them. `AutoRefreshUITests` then proves a
real self-refresh in about ten seconds by watching the «Обновлено HH:mm» caption change with the screen
untouched — a caption that exists because the viewer also deserves to see the list is live.

**Not asserted:** the production intervals themselves (only their values in `AutoRefreshPolicy`), the
absence of requests on a hidden tab (there is no request counter in the app), and the "content really
changed → show it" branch, because the live feed does not change within a test run.

### Follow-up (same day) — why the first attempt did not show it

The first version refreshed favourites on a timer and when a tab came back after more than a minute. The
owner still saw a stale list after favouriting a title **from the app itself**, because the profile is
usually reached seconds later, well inside that window, and the initial load cancelled the timer at the
same moment it started it (`refresh()` called `stopAutoRefresh()`).

Three changes, each with its own reason:

- The favourites screen now re-reads on **every** entry, with a three-second floor only to stop a tab
  bounce from firing twice. It is one cheap authenticated request, and the viewer's mental model is
  "I come back, I see it".
- A confirmed toggle in the release screen posts `.anitvFavoritesChanged`; a visible profile re-reads
  immediately instead of waiting for the next tick. The two screens are separate view models in separate
  tabs, so there is no shared state to mutate — a notification is the smallest honest link.
- A screen that reloads itself re-arms the loop (`restartIfVisible()`); cancelling it is reserved for
  teardown. The earlier build left the timer dead after the first load.

Still unverified: whether the service's list endpoint reflects a `POST /favorites` immediately. The POST
itself answers with the resulting identifiers, so the app knows the truth, but the list is read back with
a separate call; if that call lags, the screen will keep showing the old order until the next refresh. The
log now records both numbers (the count the toggle reports and the count the list returns) so one
reproduction answers it.

---

## 0025 — The service team answered, and the answer settles the branding questions (2026-11-17)

We wrote to the AniLiberty team before publishing and they replied in detail. Recorded here because each
point removes a constraint this project had been designing around.

**The icon is allowed.** «Иконка нас устраивает, если это иконка именно AniLiberty (буквы AL в кольце)…
Мы не против, если вы её будете использовать». Ours is exactly that monogram, so the borrowed-mark risk
that ADR 0017 flagged is closed by permission rather than by replacement. The two conditions attached are
already satisfied: the icon must be their mark, and the project must not monetise access to their
releases — AniTV is free, without subscriptions or ads. The GPL-3.0 provenance of the source artwork stays
noted in `docs/THIRD_PARTY_ASSETS.md`: we ship a trademark used with permission, not a GPL derivative.

**The name is ours to choose.** «Можете использовать любое своё название, если оно не пересекается с
официальными названиями и не пытается под них маскироваться». «AniTV» and `tv.anitv.client` stay.

**The `User-Agent` policy was the right call.** «По User-Agent требования уже выполнены, мы действительно
обращаем внимание на этот идентификатор», and there are no strict request limits — they prefer to talk to
a source that loads them before blocking it. Caching and the refresh intervals of ADR 0024 are therefore
politeness, not compliance.

**Streaming restrictions, and the exemption we rely on.** They have banned using their CDN to play their
content on other resources, and an unapproved use of their HLS streams leads to a CDN ban and then an API
block — but: «т.к. приложения на AppleTV — дефицитный товар, то в Вашем случае мы не будем ничего
ограничивать». This is a permission for *this* client, not a general licence, and it depends on the app
staying what it is: a player of the streams the API hands it, nothing re-published, nothing monetised.

**One request we owe them.** «AniLibria больше не наш бренд и принадлежит другим людям, никак с нами не
связанными» — every mention of AniLibria that refers to *this service* has to say AniLiberty. The rename
was applied to `AGENTS.md`, `README.md`, this log and `docs/THIRD_PARTY_ASSETS.md`; web addresses and the
`anilibria/anilibria-app` repository keep their names, because a URL is not a brand statement.

---

## 0026 — The skip hint lives inside the player, and the ending rule lives in the kit (2026-11-17)

The owner could not press the skip control at all, saw it overlap the transport bar, and wanted a way to wave
the hint away. Four things were wrong, and each fix is a general lesson rather than a patch.

**A SwiftUI overlay above `AVPlayerViewController` is not focusable.** The button sat in a `ZStack` over the
player representable and never joined the focus engine, so the remote could not reach it — the worst kind of
bug, because it looks like a rendering issue and is actually a dead control. Custom controls over video on
tvOS belong in `AVPlayerViewController.contentOverlayView`; the hint is now a plain `UIView` with a
`UIStackView` of two `UIButton`s rather than a `UIHostingController`, because a hosted SwiftUI view inside the
overlay gave focus to the first button only.

**`preferredFocusEnvironments` on the overlay pinned focus to the first button.** Returning `[skipButton]`
from the container was consulted on every focus update, so Left/Right moved to «Смотреть» and were pulled
straight back. Removing the override — and granting initial focus once from the controller — made the second
control reachable. The general rule: `preferredFocusEnvironments` is an *initial* target, not a leash.

**"The transport bar is open" has no public signal.** The overlay's view tree exposes only private
`AVNowPlaying*` views whose alpha and bounds do not distinguish the open state, and AVKit has no delegate
callback for it. The honest substitute is focus: the hint asks for focus once when it appears, the transport
bar can then open, focus leaves the overlay and `didUpdateFocus` hides the hint; it comes back when focus
returns and the playhead is still inside the segment. Measured and asserted in
`testHintHidesWhileTheViewerIsInThePlayerControls`. The z-order fix (the hint sits below the system UI inside
the content overlay) means it can no longer overlap the bar even in the moment before focus moves.

**The ending offer depends on what follows the credits, and that rule belongs in the kit.** Some episodes
carry 26, 43 or 120 seconds of content after the `ending` range — an insert or the next-episode preview —
and skipping straight to the next episode would throw it away. `EndingOfferResolver` (five unit tests) decides:
a tail of 15 seconds or less means «Следующая серия», anything longer means «Пропустить эндинг» and a seek to
the end of the range. The threshold sits between the two clusters measured across six releases (0–12 s and
25 s+). The player only *asks* for the next episode; switching stays in the detail screen, which owns the
picker.

**Still not proven by a test:** that «Следующая серия» actually starts the next episode — the UI test needs a
release whose current episode has a short ending, and the feed's first release does not always have one
(`XCTSkip` with that reason). The label and the decision are covered by the unit tests.

### Follow-up to 0026 (same day) — the hint is never hidden, it is moved instead

Hiding the hint while the viewer was in the player controls was the one part of 0026 that did not survive
contact with a real remote. Focus is the only signal available, and focus is exactly what moves when the
viewer presses Right to reach «Смотреть»: the hint disappeared for a frame and the button they were aiming at
went with it. A control that vanishes as you reach for it is worse than one that overlaps something.

So the rule is reversed deliberately: **the hint stays for as long as the playhead is inside the segment**,
whatever focus does, and the layout keeps it clear of the transport bar — it sits 300 pt above the bottom
edge, above the scrubber, the elapsed time and the quality chips. `PlayerSkipUITests` now asserts the
opposite of what it asserted yesterday: with the bar open the hint is still there, and its frame does not
intersect the bar's own time label.

The other lesson from the same round: **Left/Right between the two buttons was not reliable** from layout
alone — a Right press sometimes left the hint for the player's controls. Two one-point-wide `UIFocusGuide`s,
one on each side of the gap between the buttons, pin the direction; two consecutive full-suite runs passed
after that, where before it failed roughly one run in three.

---

## 0027 — Device builds sign automatically, and the team lives in a gitignored xcconfig (2026-11-26)

**Context.** Everything so far was built for the simulator, where ad-hoc signing was enough
(`CODE_SIGN_IDENTITY: "-"`, `CODE_SIGN_STYLE: Manual`). A physical Apple TV appeared (Apple TV 4K,
tvOS 27.2.1) and the only Apple ID available is a **free Personal Team**. A device build cannot proceed
without a development team, and the team ID identifies a personal developer account, so it must not enter
a public repository (AGENTS.md §2.2, §4).

**Decision.** The target signs automatically. `project.yml` pins `CODE_SIGN_STYLE: Automatic` and nothing
else: no team, no identity, no provisioning profile specifier. The team arrives from
`Config/Base.xcconfig` (committed, referenced as the target's configuration file for both build
configurations), which contains a single optional include:

```
#include? "Local.xcconfig"
```

The included file is gitignored and holds one line, `DEVELOPMENT_TEAM = <team>`. `.gitignore` covers it
next to the already-ignored `Config/Secrets.xcconfig`.

**Alternatives rejected.** XcodeGen's environment substitution
(`DEVELOPMENT_TEAM: ${DEVELOPMENT_TEAM}`) writes the literal `${DEVELOPMENT_TEAM}` into the generated
project when the variable is unset, and that string then surfaces in the Xcode UI; a committed team ID
publishes the account identifier; pointing `configFiles` straight at the gitignored file fails spec
validation in CI — verified: *"Target has invalid config file path … for config Debug"*.

**Consequences.** `xcodegen generate` without the local file still succeeds, and the simulator/CI build
with `CODE_SIGNING_ALLOWED=NO` still passes (checked both ways on 2026-11-26). Installing on hardware is a
one-line local setup plus `-allowProvisioningUpdates` in the build. Measured on the first device build: the
free team issued an *Apple Development* certificate and a *tvOS Team Provisioning Profile*, and the
`keychain-access-groups` entitlement from `App/AniTV.entitlements` survived signing as
`<TEAM>.tv.anitv.client` — the earlier assumption that Keychain Sharing requires a paid account was wrong
for this entitlement. The 7-day expiry from ADR 0003 now applies to real hardware; the repeatable
procedure, the free-account limits and the troubleshooting table live in `docs/INSTALL_DEVICE.md`.

---

## 0027 — Skip behaviour becomes a setting, and the hint becomes a single control that expires (2026-11-18)

The two-button hint of ADR 0026 did not survive the owner's remote: «Кнопка "Смотреть" всё также недоступна,
при нажатии вправо просто идёт перемотка». Focus inside `AVPlayerViewController.contentOverlayView` kept
landing on the player's own scrubber, so Right seeked instead of moving to the second control, and every fix
aimed at the second button (focus guides, focus granting, hiding rules) was a crutch around a design that had
one button too many.

His redesign replaces it, and it is better than what we had:

- **«Настройки» is a tab of its own** (fourth, after «Профиль»). Two switches — «Автоматически пропускать
  опенинги» and «Автоматически пропускать эндинги» — both **off** by default, so nothing is ever skipped for a
  viewer who did not ask. Values live in `PlaybackSettingsStore` (`UserDefaults`; these are preferences, not
  secrets) and are saved on every change.
- **One hint, no «Смотреть».** The control appears when the playhead enters a segment and disappears **30
  seconds later if nobody presses it**, and does not come back for that segment. No countdown on the button —
  the owner preferred a quiet disappearance to a ticking number.
- **Auto-skip means silent**: openings seek to `opening.end` with no hint at all; endings seek to `ending.end`
  and *then* offer «Следующая серия» for 30 seconds, because the tail may hold an insert (the reason for the
  15-second rule of ADR 0026, which still decides whether the button says «Пропустить эндинг» or «Следующая
  серия» when auto-skip is off).
- **The crutches are gone**: the second button, the dismiss/`dismissedSkipKey` machinery, the focus guides and
  the mutable appearance. One `UIButton`, the player's own chip look, and it takes focus when it appears — the
  UI test now asserts `hasFocus` and that Select acts on it, which is the check that was failing before.

The settings are read once when a playback session starts. Changing a switch in «Настройки» while the player
is open does not affect the session already running — documented as a known limitation rather than pretended
away.

The 30-second lifetime is injectable through `-uiTestingHintLifetime`, so a test can watch a hint expire in
four seconds instead of thirty; production never passes it.

---

## 0028 — Navigation becomes the system sidebar, not a hand-built shell (2026-11-27)

*The log already carries two `0027` entries (a merge artefact of 2026-11-26). This entry takes the next
free number rather than renumbering history.*

**Context.** The owner asked for a cardinal change of the top-level navigation and pointed at the system
Apple TV app as the reference. The shipped shell is one floating top bar of four `TabView` tabs.

The reference was measured on the owner's own hardware rather than on a mockup: Apple TV 4K
(AppleTV18,1), tvOS 27.2.1 (24K157), `xcrun devicectl device capture screenshot`, 1920×1080 captures in
both the expanded and the collapsed state. It is a floating glass panel — avatar, name, clock, a search
row, icon rows with a white pill on the focused one — that **overlays** a full-bleed hero, and collapses
to a single pill carrying the current section. Width ≈ 340 pt, leading and top insets ≈ 40, radius ≈ 36.
The captures stay out of the repository: they are Apple's UI and this repository is public. The numbers
and the described behaviour are what the redesign is held to. `docs/NAVIGATION.md` holds the full spec.

**Decision.** Build the shell on the system style, not by hand:

- `TabView` + `.tabViewStyle(.sidebarAdaptable)`; sections are `Tab`s, search is
  `Tab(role: .search)` and the system pins it above the rest, exactly as the reference does.
- One `NavigationStack(path:)` per section, as today. The shell owns the selection and the section list
  and nothing else — no networking, no view models.
- No hand-written width animation, no custom collapse logic: the system's state machine, and therefore
  Reduce Motion, come for free.
- Section order: search, «Главная», «Каталог», «Профиль», «Настройки». «Медиатека» joins when the
  favourites / continue-watching screens exist; the row is not shipped dead.

**Evidence, gathered before the decision.** `TabViewStyle.sidebarAdaptable` is `@available(… tvOS 18.0)`
in the AppleTVOS27.2 SDK's `SwiftUI.swiftinterface`; `TabSection` and `Tab(role: .search)` likewise. A
throwaway app (`.build/navspike/`, gitignored, never part of the project) with six tabs was built for the
tvOS 27.2 simulator, installed and captured: the style renders the reference for free — floating rounded
panel, white pill, «Поиск» as its own magnifier row, content dimmed and full-bleed behind it. Its panel
is narrower than the TV app's (≈ 235 vs ≈ 340) and it has no header block, which is the one visible gap.

**The header is deferred, and that is deliberate.** `tabViewSidebarHeader`/`Footer` are
`@available(… tvOS 27.0)`, while the project's baseline is 26.0 (ADR 0009) and AGENTS.md forbids
`#available` fallbacks. So the first shell ships **without** the avatar/clock block: a working sidebar
now, and one decision (`bump the minimum to 27.0?`) instead of one guarded branch. The owner's own box
already runs 27.2.1.

**Consequences.**

- `RootTabView` is deleted; the shell is a new view under `App/Sources/App/`.
- Six UI-test files walk focus into the old tab bar by accessibility identifier (`sparkles.tv`,
  `square.grid.2x2`, `person.crop.circle`, `gearshape`, in `LatestFeedUITests`, `CatalogUITests`,
  `AutoRefreshUITests`, `PlayerSkipUITests`, `DetailResumeUITests`, `DetailEpisodePickerUITests`) — all
  of them are rewritten against the new shell, with the helpers centralised in `UITestSupport.swift`.
- `ScreenHeader`'s `.top` padding of 56 assumed a top bar above it; under a sidebar the title sits in the
  content's own top-left corner, as in the reference.
- New localisation keys `nav.*`; existing `tab.*` wording is reused for row titles.

**Fallback clause.** "The panel collapses when focus leaves it, and Left from content returns to it" is
**unverified**: this session had no input channel into the simulator. The first navigation UI test must
prove it. If it does not hold, this ADR is superseded by a hand-built shell — not patched around it.

**Alternatives rejected.**

- *Hand-built sidebar* (`HStack` + `@FocusState` + `GlassEffectContainer`): we would reimplement the
  panel, its collapse state machine, its scroll behaviour and its accessibility, in the exact area where
  this project has already lost days (ADR 0020's focus chain, the ADR 0026→0027 retreat from a second
  player button). The system style is maintained by Apple and costs a `tabViewStyle` modifier.
- *Keeping the current top bar and only retheming it*: the owner rejected that look; it is a retheme, not
  the asked-for change.
- *Adopting the header now by bumping to tvOS 27*: an irreversible narrowing of the supported audience on
  the strength of one cosmetic row. Left as an open question for the owner.

---

## 0029 — The minimum target is raised to tvOS 27.0 (2026-11-27)

**Context.** ADR 0028 chose the system sidebar, whose header block — avatar, name, clock — is
`@available(… tvOS 27.0)` (`tabViewSidebarHeader`/`Footer` in the AppleTVOS27.2 SDK). The project's
baseline was 26.0 (ADR 0001, ADR 0009), and AGENTS.md §7 forbids `#available` fallbacks, so the header
was deferred to the owner's decision. On 2026-11-27 the owner answered: raise the minimum rather than
ship a sidebar without the header.

**Decision.** `project.yml` declares `deploymentTarget.tvOS: "27.0"`. The 26.0 rule in AGENTS.md §1 and
§7 is edited to 27.0. No compatibility shims, no `#available` branches — the whole point of the move is
that the API is simply available.

**Why it is cheap here.** The only hardware in use already runs 27.2.1 (the owner's Apple TV) and the
only runtime on this machine is the tvOS 27.2 simulator (the 26.0 runtime is not installed at all), so
nothing we can actually execute changes. Distribution is TestFlight/ad-hoc to a handful of devices; there
is no App Store audience to strand. The cost is hypothetical (a viewer on tvOS 26) and the benefit is the
navigation the owner asked for.

**Consequences.**

- The shell ships with the header of the reference: avatar placeholder, «AniTV», current time.
- The account display name is still unavailable (signing in is an OTP pairing, ADR 0021 — the Kit
  exposes no name), so the header shows the app instead. Recorded as a follow-up, not a defect.
- CI on `macos-26` runners builds against the tvOS 27.2 SDK, so nothing changes there; a runner with an
  older SDK would now fail to build, which is the intended signal.
- Supersedes the "26.0" lines of ADR 0001 and ADR 0009; every other decision that leans on 26.0
  (Liquid Glass, no availability branches) still holds.

**Alternatives rejected.** *Shipping the sidebar without its header* — the owner judged the header part
of the look he asked for. *One guarded branch* — explicit violation of AGENTS.md §7 and a permanent
divergence between 26-and-27 code paths that nothing on this machine could exercise.

---

## 0030 — Search and browse are two screens, and «Каталог» returns to the panel (2026-11-27)

**Context.** When the sidebar replaced the tab bar (ADR 0028), the panel shipped with four rows:
«Поиск», «Главная», «Профиль», «Настройки». The catalogue had no row of its own because search and
browse were **one** screen: `CatalogView` showed a search field *and* filter chips over one grid
(ADR 0020). Two rows pointing at the same screen would have duplicated its state — every `Tab` gets its
own content instance — and the result was the cosmetic contradiction the owner noticed: the collapsed
pill said «Поиск» while the screen's own title said «Каталог».

**Decision.** One screen, two shapes, two rows.

- `CatalogView` gains a `Mode`: `.search` and `.browse`. Search shows the text field and hides the chips;
  browse shows the chips and hides the field. Everything else — view model, 400 ms debounce, paging,
  detail push, `NavigationStack` path — is shared code, not a copy.
- The panel gets «Каталог» (`square.grid.2x2`) back, between «Главная» and «Профиль»: search first, then
  content, then account — the reference's order. Five rows, and the sections' vertical order in
  `ShellSection` (tests) still matches what the viewer sees.
- Each section keeps its own path (`ShellNavigationState.search` / `.catalog`), because they are separate
  destinations that can hold separate releases.
- Wording is now consistent: the row, the pill and the screen title agree for both sections.

**Consequences.**

- Two `CatalogViewModel` instances exist while both sections have been visited, so the app can hold two
  catalogue result sets with different filters. That is the point — a filter set in «Каталог» must not
  narrow «Поиск» — and the Kit's response cache keeps the cost to a second request per fresh session, not
  per keystroke.
- «Поиск» still opens on its field and «Каталог» on the chips row, because the grid keeps
  `takesDefaultFocus: false` (ADR 0020's lesson: the grid must not steal focus from the control above it).
- Tests: `ShellSection` gained `.catalog`, `CatalogUITests` points the filter tests at «Каталог» and the
  typing test at «Поиск», and `NavigationSectionsUITests` captures five sections instead of four.

**Alternatives rejected.** *Renaming the only row to «Каталог» and dropping the search role* — the
reference pins a search row above the sections, and the owner asked for that look. *One screen showing
field and chips together* — the half that does not apply to the task in hand is the half that steals
focus, which is how ADR 0020's focus chain got broken in the first place.

---

## 0031 — «Главная» is two rails, and favourites get a recency field to sort by (2026-11-27)

**Context.** The owner asked to rebuild the home screen with two carousels — «Новинки» and «Обновления в
избранном» — instead of the six-column grid that the tab bar era left there. Two things had to be settled
first: where the "updates" order comes from, and how the second rail behaves for a viewer with no account.

**Decision.**

- **Rail one: fresh releases**, from the same `latestReleases()` endpoint the grid used, through the same
  `LatestReleasesViewModel` — its auto-refresh policy (ADR 0024) and freshness caption are kept, so nothing
  that already worked is rebuilt.
- **Rail two: the favourites, newest first**, sorted by a timestamp the model did not have. The release
  payload has carried `fresh_at`, `created_at` and `updated_at` all along (recorded in `docs/api-notes.md`)
  and `Release` simply ignored them, so the model now decodes all three as optional dates and the rail
  orders by `freshAt ?? updatedAt ?? createdAt`, descending. A release the service never dated sorts last
  rather than disappearing.
- **No account, no rail.** `FavoritesUpdatesViewModel` reports `.signedOut` when the token store has no
  token and the rail is not drawn at all. An empty strip under «Новинки» reads as a bug, and a "sign in"
  nag on the home screen is not what the owner asked for.
- **The rails fail independently**: a dead favourites request leaves the fresh rail intact and shows a
  compact "Избранное не загрузилось" line with the mapped error; the reverse is equally true.
- **One rail is a `HomeRail`**, not a grid: a horizontal `ScrollView` of the existing `PosterCard`s at
  244 pt, title 32 pt, the freshness line under it. Cards carry the rail's own accessibility identifier
  (`latest.posterCard` for the first rail, `home.favoriteCard` for the second) so tests can tell the rails
  apart without guessing by label.

**Consequences.**

- The home screen is `HomeView`; `LatestReleasesView` is deleted. The section keeps its `NavigationStack`
  and its path still lives in `ShellNavigationState` (ADR 0028 §7), so an open release survives a trip to
  another section.
- The grid is no longer the home layout. `LatestFeedUITests` and `AutoRefreshUITests` were re-run against
  the rails and pass unchanged — they address cards by identifier and the freshness line by its
  `accessibilityValue`, both of which the rail preserves.
- Two requests now happen when «Главная» appears for a signed-in viewer (latest + favourites) instead of
  one. That is one request per rail per activation, still inside the politeness rule: no paging, no
  polling of the favourites endpoint beyond the existing policy.
- The favourites *order* is `unverified` against the live service: nobody has signed in on this project
  yet (memory Next steps), so `fresh_at` semantics are taken from the schema and the fixtures, and the
  sorting is covered only by the model test that asserts the field decodes.

**Alternatives rejected.** *Sorting favourites by the order the endpoint returns* — the API documents no
order for that list, so the rail could look random. *Fetching the detail of each favourite to find the
newest episode* — N requests for a carousel. *A "continue watching" rail* — that needs `views/history`,
which is a different feature and still unbuilt.

---

## 0032 — The account lives in the panel header, and «Профиль» stops being a section (2026-11-27)

**Context.** The sidebar shipped with a placeholder header — a generic person glyph and the app's own name
— plus a «Профиль» row further down. The owner asked for the account to sit at the top of the panel, the way
the system TV app does it: the profile *is* the header, and there is no row for it.

**Decision.**

- **The header is the account entry point.** `SidebarHeaderView` reads `GET profile` through its own small
  model (`SidebarProfileModel`), shows the avatar thumbnail and `nickname ?? login`, and falls back to
  «Войти» when the TV is not paired. Selecting it opens the profile.
- **The profile is a cover, not a section.** It cannot stay a `Tab`: the sidebar draws one row per tab and
  there is no API to hide a row, so a header entry plus a tab row would have been two doors to one screen.
  `ProfileView` now opens in a `fullScreenCover`, dismissed with Back, and the header re-reads the account
  when the cover closes — that is the only way the identity can change.
- **No display name existed before, and now it does.** ADR 0021's pairing flow never asked the Kit for the
  profile, so the old header had nothing to show. The new model makes one authenticated request at launch
  and keeps its own state; the profile screen's own view model stays untouched.
- **The header is part of the panel's focus chain**, above the rows. That is a real behavioural change for
  anything that walks the panel by counting presses: `ShellNavigator` now clamps *past* the header and
  skips it when stepping down, and treats the header as "the panel is focused".
- **The header publishes `signedIn`/`signedOut` as an accessibility value**, so a test can ask whether the
  TV is paired without travelling through the profile cover (and without depending on the language).

**Consequences.**

- Localisation: `nav.header.title` and `nav.profile` are deleted; `shell.account.signIn` and
  `shell.account.profile` replace them.
- `ShellSection` lost `.profile`; `ShellNavigator.openProfile(in:)` opens the cover from the header and
  `closeProfile(in:)` waits for it to go away. `ProfileUITests`, `AutoRefreshUITests` and `HomeUITests` use
  them; `NavigationSectionsUITests` captures the cover in its own test because it is no longer a section.
- The `-uiTestingSection profile` launch argument now opens the cover instead of selecting a tab.
- One authenticated request more at launch (the profile), cached by the Kit's response cache like the rest.

**Alternatives rejected.** *Keeping «Профиль» as a tab and adding the header as a shortcut* — two entries to
one screen, and the row would still be the odd one out next to a header that already shows the account.
*Reading the name from the profile screen's view model* — that screen may never have been opened, so the
header would sit empty until the viewer visited it.

---

## 0033 — The account is a paid Developer Program membership, and TestFlight becomes the delivery path (2026-11-27)

**Context.** Everything about distribution so far assumed a **free** Apple ID: 7-day provisioning profiles,
three devices, no App Groups, and no App Store Connect at all (ADR 0003, ADR 0027, `docs/INSTALL_DEVICE.md`).
On 2026-11-27 the owner bought a Developer Program membership and asked what a TestFlight release needs.

**Decision.** Treat TestFlight as the shipping path and make the repository produce a releasable package:

- `App/Resources/PrivacyInfo.xcprivacy` declares the only required-reason API in use (`UserDefaults`,
  reason `CA92.1` — the playback switches and the device identifier). Nothing is collected, so the data
  arrays stay empty.
- `ITSAppUsesNonExemptEncryption: false` in `project.yml`: HTTPS only, so export compliance is answered
  once in the bundle instead of at every upload.
- `CURRENT_PROJECT_VERSION` is now `$(BUILD_NUMBER)`; `Config/Base.xcconfig` defaults it to `1` and the
  release script passes a fresh UTC `yyyymmddHHMM`, because TestFlight refuses a reused build number.
- `Config/ExportOptions.plist` exports with `method: app-store-connect`, automatic signing, symbols kept,
  and `manageAppVersionAndBuildNumber: false` — the build number is chosen by us, not rewritten by Xcode.
- `scripts/release-testflight.sh` does generate → archive → export → validate → upload, taking credentials
  from the environment only (App Store Connect API key preferred, app-specific password as the fallback).
  Nothing secret enters the repository, which is still a public one.
- `docs/RELEASE.md` is the checklist: what has to exist on Apple's side, what this repository provides,
  versioning, and the failures that actually bite.

**What the first real run proved** (2026-11-27, Xcode 27.2): `xcodebuild archive -destination
'generic/platform=tvOS'` **succeeds** and produces `.build/AniTV.xcarchive`. `-exportArchive` **fails**, and
for reasons that are on Apple's side, not in the code:

1. the team in `Config/Local.xcconfig` is still the *personal* team — *"Team «Vitalii Proskurnia» does not
   have permission to create «Apple TV App Store» provisioning profiles"*;
2. Xcode has no App Store Connect account signed in — *"No provider associated with App Store Connect
   user"*.

So the pipeline is complete and blocked exactly where a human has to log in: a paid Team ID in
`Config/Local.xcconfig`, that team signed in under Xcode → Settings → Accounts, and the app record created
in App Store Connect.

**Consequences.**

- The 7-day expiry procedure in `docs/INSTALL_DEVICE.md` stays as history, but profiles on the paid team
  live a year, and the device limit is no longer the reason to avoid hardware.
- **App Groups, Push, CloudKit and Sign in with Apple are technically available now.** None of them is
  used yet; the Top Shelf carousel (deferred in memory) stops being blocked by the account. Nothing here
  reintroduces a dependency on an entitlement without its own decision.
- The free-account constraint in AGENTS.md §2 is rewritten; the rule that actually protected us — *never
  depend on a paid entitlement you have not configured* — stays.
- Bundle ID stays **`tv.anitv.client`** (owner's decision, 2026-11-27): changing it after the first upload
  would mean a new App Store Connect record.
- External TestFlight testing needs Apple's beta review; internal testing does not. The app is an
  unofficial client of a third-party service, so the written permission from the service (ADR 0025) is
  the document to keep at hand if review asks.

**Alternatives rejected.** *Staying on ad-hoc installs* — the owner asked for TestFlight explicitly.
*Uploading by hand from Xcode Organizer only* — a documented script is repeatable and reviewable, and CI
can run the same commands later.

---

## 0034 — OpenChamber is the working harness, and the team rules stop naming DSH tools (2026-11-28)

**Context.** Development moved from DeepSeek Harness to OpenChamber. The decision to work as a team
(ADR 0007) still holds, but `AGENTS.md` §3 and `docs/HANDOFF.md` §7 named DSH-only tools
(`team_task_create`, `spawn_teammate`, `wait_agent`, `team_task_list`), so read from any other harness the
rules said the project's default mode was unavailable. `feat/sidebar-navigation` is still the branch with
the real state; `main` still carries the old tab-bar UI.

**Decision.**

- **The rules stay harness-neutral.** `AGENTS.md` §3 describes the model — lead session, child sessions
  with disjoint write scopes, a shared board, dependencies, verification by the lead, no commits from
  children — and names no product. §1, §2 and §5–§9 are unchanged, as are the engineering constants
  (tvOS 27.0, no third-party dependencies, no secrets in the repository).
- **OpenChamber supplies the pieces DSH had:** child sessions replace teammates, **Project knowledge**
  (todos with dependencies, notes) replaces the external task board, and git worktrees replace DSH's
  per-teammate checkouts. The mapping, the gate commands and the environment's limits live in the new
  `docs/OPENCHAMBER.md`; `AGENTS.md` only points at it.
- **Worktrees branch from `feat/sidebar-navigation`** (`startRef = feat/sidebar-navigation`), never from
  `main`. `main` is 20 commits behind at the time of writing (19 when `docs/HANDOFF.md` was written on the
  same day) and stays non-working until the owner decides to merge. Agents do not merge it.
- **Only the lead commits**, after running the gates itself. A child's "done" remains a claim, not
  evidence, and a harness without child sessions or a shared board still falls back to sequential work
  with the same verification rules.
- **`docs/HANDOFF.md` stays the state map.** Only its §7 changed: it now points at
  `docs/OPENCHAMBER.md` and no longer claims that team work is impossible outside DSH.

**Consequences.**

- ADR 0007's team model stands; its DSH tool names are superseded by this entry.
- Project knowledge is harness state, not repository state: todos and plans do not travel through git.
  `docs/PROJECT_MEMORY.md` and the ADR log remain the durable record that survives a harness change.
- `CONTRIBUTING.md` and `AGENTS.md`'s preamble carried the same vendor wording; both were edited in this
  commit, and §2.6 now justifies the "no restructuring" rule by what actually references the paths
  (`project.yml`, CI, the release scripts). `docs/NAVIGATION.md` R6 and ADR 0007 keep their DSH wording as
  history.
- A future harness change costs one new document like `docs/OPENCHAMBER.md`, not another rewrite of the
  engineering rules.

**Alternatives rejected.** *Keeping the DSH tool names and telling other harnesses to work sequentially* —
that would make the default mode unreachable in the harness actually in use, and push correctness-critical
rules (verification, commit ownership) into a product that is not installed. *Moving the board into the
repository as a task file* — the repository is public, the board is churn, and it would compete with the
memory protocol. *Switching the working branch to `main` now* — merging the sidebar work is the owner's
decision and would invalidate the handoff map.

---

## 0035 — Section headers are compact, the freshness caption was debug-only and leaves the UI (2026-11-28)

**Context.** The owner reported that the header of «Главная» — the «Новинки» title plus a grey
«Обновлено 14:02» line — ate a fifth of the canvas, and that the same was true of the other sections.
Measured on the tvOS 27.2 simulator: the first poster row started at **259.5 pt** of a 1080-point canvas,
and `ScreenHeader` (46/21 pt with a 30 pt bottom pad) pushed everything below 172 pt on «Поиск», «Каталог»,
«Настройки» and the profile. In the same message the owner said the «Обновлено HH:mm» caption exists for
debugging and means nothing to a viewer — and that caption was the only observable `AutoRefreshUITests`
had.

**Decision.**

- **One line per rail, at body size.** `railTitle` 32 → 29 pt (an intermediate 22 pt was rejected by the
  owner the same day as too small from the sofa); `HomeRail` spacing 18 → 12 and the carousel's vertical
  padding 12 → 8. `ScreenHeader` moves to a new compact pair, 38/18 pt, with 4 pt between the
  title and the subtitle and a 20 pt bottom pad. The 46/21 pair stays for `EpisodePickerScreen` and the
  catalogue result count, which are not section headers.
- **`screenTopInset` 56 → 40.** The inset sits on top of the 120 pt the system reserves at the top of every
  section (60 pt of window safe area plus 60 pt `TabView` keeps clear for the pill), so forty is not the
  whole gap to the pill — it is our last lever. Measured the same evening: the pill's body occupies
  y ≈ 50.5…109, a rail title starts at 160 (glyph 167), the first poster at 206, leaving **51 pt** of
  clearance rather than the 72 pt this entry first claimed.
- **The caption is gone from the UI**, on «Главная» and in the profile, and `common.updatedAt %@` left the
  string catalogue with it (92 → 91 keys).
- **Auto-refresh stays observable through a test-only seam.** `-uiTestingRefreshProbe`
  (`App/Sources/Support/RefreshProbe.swift`) builds a 1×1 transparent element carrying the last-refresh
  instant in `accessibilityValue` (`latest.updatedAt`, `profile.updatedAt`); without the argument nothing
  is built, so it cannot reach a television. Same pattern as `-uiTestingSignedOut`.
- **The rails keep their names.** The sidebar pill names the section («Главная»), not the rail, and the
  favourites rail is named nowhere else — removing the titles would leave two poster rows
  indistinguishable and one of them nameless for VoiceOver.

**Consequences.**

- Measured after the change: first poster row **197.5 pt** at 22 pt and ≈205 pt at the final 29 pt (−55),
  second rail title 700.5, and **51 pt** of clearance under the pill (its body ends at 109) with nothing
  under it.
- `AutoRefreshUITests` and `HomeUITests` were updated; `HomeUITests` gained a test that the probe is absent
  without the argument. `NavigationStateUITests` keeps its expected failure and now reads `nil` instead of
  a stale caption.
- The rail title is now the tvOS body size (29 pt), so the header is legible from three metres; that is the
  trade the owner chose over the last ~8 pt of height.
- Store screenshots in `docs/appstore/screenshots/` and the committed `docs/screenshots/` set are now
  stale. The owner decided on 2026-11-28 **not** to re-shoot them for this change; do not raise it again
  without a new reason (a store submission would be one).
- **The remaining 120 pt are the system's; taking them was measured and rejected.** Probes placed in the
  running app show 60 pt of window safe area (overscan) plus 60 pt `TabView` reserves for the pill;
  `NavigationStack` adds nothing. `.ignoresSafeArea(.container, edges: .top)` on the section scroll puts the
  first poster at 86 — under the pill; the same on the `TabView` leaves the title at 100 — also under it;
  `.safeAreaPadding(.top, 40)` only adds. Our own inset at 0 gives a title at 120 and 11 pt of clearance,
  which reads as cramped. An inset of 16 was prototyped (−24 pt, 27 pt of clearance) and **not adopted**:
  the token stays at 40 until the owner asks for density over air.
- **`NavigationSectionsUITests` does not assert geometry** — an earlier entry in this log implied it did.
  It proves each section renders and keeps the screenshots of both panel states; nothing in the suite fails
  today if a title slides under the pill. A `frame.minY >= 110` assertion on the section's first element is
  the obvious guard and is not written yet.

**Alternatives rejected.** *Removing the rail titles entirely (the option the owner first picked)* — its
premise was that the pill names the rail, but the pill names the section, so the favourites row would lose
its only label. *Keeping the caption behind `#if DEBUG`* — it would still render in UI-test screenshots and
in any debug build on a tester's television, which is the same visual debt with an extra branch.
*Overlaying the title on the artwork* — it collides with the default-focus halo and the «Онгоинг» badge of
the first card, and the expanded panel covers that corner anyway.

---

## 0036 — Rail posters are 1.5× and drop the «Онгоинг» flag (2026-11-28)

**Context.** After the headers were compacted (ADR 0035) the «Главная» rails still drew 244 × 366 pt posters,
so the artwork the viewer actually watches covered about a third of the canvas height. The owner asked for
roughly 1.5× and for the «Онгоинг» capsule to leave the posters.

**Decision.**

- **`DesignTokens.railCardWidth` 244 → 366 pt** (2:3, so 549 pt tall). The six-column grid of «Каталог» and
  «Поиск» keeps its own width: the card gains `PosterCardStyle` (`.grid` is the default, `.rail` is what the
  two home rails pass), and the style steps the caption 17/15 → 24/20, the rating star 11 → 17, the flag
  scale 0.85 → 1.275 and the flag inset 10 → 15. Corner radius, focus chrome and shadow stay shared, so a
  rail poster is still the same card.
- **The «Онгоинг» capsule leaves `PosterCard`.** It stays on the release hero (`ReleaseHeroView`), where the
  status sits next to the metadata, and `badge.ongoing` stays in the string catalogue for it.
- **Geo- and copyright-lock flags stay on posters** — those are access information, not editorial status.

**Consequences.**

- Measured on the tvOS 27.2 simulator: four posters fully visible plus 55 % of the fifth (six and a half
  before), the first rail's caption block ends at ≈866 pt, the second rail's title lands at 928 and its
  artwork shows 109.5 pt (20 %) — the favourites row needs one scroll to be read, and its captions are
  below the fold.
- The focus halo (×1.04 = 380.6 pt) leaves 13.4 pt between neighbouring cards, and the left edge of the
  focused card is not clipped; `scrollClipDisabled` is unchanged.
- `HomeUITests`, `LatestFeedUITests`, `CatalogUITests` and `NavigationSectionsUITests` stay green; the
  catalogue grid's own screenshots are unchanged, which is the proof that the style split worked.
- 1.5× costs the second rail its visibility. 1.4 (342 × 512) would show 29 % and 1.3 (317 × 476) 41 %; the
  owner asked for 1.5 and this is one token to revisit.

**Alternatives rejected.** *Scaling the shared `cardTitle`/`cardMeta` tokens* — the catalogue's captions
would have grown into the rail's scale and broken the six-column density. *A separate poster view for the
rails* — a second implementation of focus, flags and image loading for a purely numeric difference.

---

## 0037 — Poster scale on «Главная» becomes a setting, 100–150 % in 10 % steps (2026-11-28)

**Context.** ADR 0036 hard-coded the rail tile at 1.5× (366 pt). The owner asked for it to be adjustable in
«Настройки»: 100 % (the rail as it was before ADR 0036), 110 … 150 %.

**Decision.**

- **`PosterScale` lives in the Kit, next to the setting it describes** (`AniLibertyKit/…/Persistence/`), with
  `PosterMetrics` computing the geometry. The two edges are **pinned**: 100 % is exactly the pre-0036 rail
  (244 pt, caption 17/15, star 11, flags ×0.85, gaps 12/4) and 150 % exactly the 0036 one (366, 24/20, 17,
  ×1.275, 16/6); everything between is linear, rounded to whole points. Keeping the numbers in the Kit means
  the contract is unit-tested without a simulator and the app only turns them into `Font`s and spacing.
- **Default is 150 %**, so an existing install does not shrink on upgrade.
- **Storage follows `PlaybackSettings`**: `PosterScaleStoring` + a `UserDefaults`-backed store under
  `tv.anitv.home.posterScale`. A stored value that is not one of the six steps reads as the default, so a
  broken domain can never leave the viewer at a size nobody picked. The shared `DefaultsBox` moved to its own
  file while three stores needed it.
- **The control is a row of six glass chips, not a system `Picker`** — on tvOS a picker opens a menu over the
  screen, and the chips switch with one press like the rest of the settings screen.
- **Only the two «Главная» rails follow the scale.** The six-column grid of «Каталог»/«Поиск» resolves to the
  compact metrics on purpose: it is a different reading task.

**Consequences.**

- Kit tests go 91 → **99** (8 new: the steps and the default, a fresh install, a round trip over all six,
  invalid values falling back, domain isolation, both pinned edges, the whole interpolation table).
- `SettingsUITests.testPosterScaleAppliesToHomeAndSurvivesRelaunch` picks 130 %, checks the rail on
  «Главная» and relaunches. **The width assertion is on the rail step, not the tile**: XCUITest inflates a
  card's accessibility frame by the focus chrome (×1.05, plus ×1.04 on the focused card), measured
  244 → 256 and 366 → 384.5. The step between two cards is exact — 272 / 345 / 394 pt for 100 / 130 / 150 —
  and is asserted as 345 ± 1 at 130 %.
- `HomeUITests` and `CatalogUITests` stay green, which is the proof that the grid did not move.

**Alternatives rejected.** *A free 10–200 % slider* — a range nobody asked for, and every stop is a layout to
verify. *Storing the scale as an app design token* — untestable without a simulator and it would have put the
contract in the view layer. *Scaling the whole app UI* — the request is about the home posters, and scaling
`ScreenHeader` or the player controls is a different product decision.

---

## 0038 — The release screen follows the new site, on native tvOS pieces (2026-11-28)

**Context.** The service redesigned its release page: a large cover on the left, and on the right a row of
status chips above the title, a line describing the release, inline genres, the actions, three rating
columns (its own, Shikimori, MAL) and the viewer's own score. The owner asked for the same screen in the
client with the poster enlarged, "adjusted for native Swift elements".

**Decision.**

- **Poster 300 → 420 pt** (2:3, so 630 tall) and the hero block rebuilt as one column: chips (ongoing, age,
  type, year, season, airing day — `publishDay`), title, original title, the info line, genres as one
  ` · `-joined line, the action row, three rating columns and the viewer's score.
- **The info line describes the release, not the viewer**: available episodes of the announced total, the
  runtime of what is available (summed `Episode.duration`, falling back to `count ×
  averageDurationOfEpisode`) and the average episode length. The first implementation counted the viewer's
  progress, which read as «Серии: 0 из 24» for anyone who had watched nothing.
- **Genres leave their own full-width block** and become one line inside the column.
- **The synopsis moves to full width below the hero**, collapsed to three lines instead of six with the
  existing «Читать полностью» control.
- **The score is ten focusable stars**, one `Select` each: focus walks them, the stars up to the focused one
  fill as a preview (the site's hover), and `Select` stores that score optimistically, rolling back on
  failure. Selecting the star that already carries the score removes the rating. An earlier pass used a
  custom 0…10 bar with a 700 ms debounce — a misreading of the site and, worse, a control that could lose
  focus after one Left step, because a custom focusable cannot consume the move command.
- **Collections open the system menu**, not a screen: SwiftUI `Menu` on «В коллекцию» shows the five
  statuses with the current one ticked, plus «Убрать из коллекций». `.contextMenu` was rejected because it
  needs a long press and `press(forDuration:)` is unavailable on tvOS, so that popup could be neither
  opened by a test nor captured. The current status is read with `collectionMembership(for:)` on open.
- **Both write paths degrade like favourites**: no token → an invitation to sign in and no request;
  401/403 → «Сессия истекла».
- **Rating counts are numbers only** under each value (`votes.formatted()`), with a pluralised
  `accessibilityLabel` («266 голосов») because a bare number tells VoiceOver nothing.
- The background gains a blurred poster wash with a gradient scrim on top of `AniTVBackground`.

**Consequences.**

- `DetailAccountUITests` covers both paths: signed out (invitation, no request) and a signed-in round trip
  that reads the current score and collection, changes them, verifies and restores exactly what it found.
  A repeated run leaves the public vote count untouched (measured 31 → 31 → 31 on release 10272).
- The star row draws its own focus indicator — `focusEffectDisabled` plus a ringed circle the size of the
  star — because the system effect was wider than a star and covered its neighbours, which also made the
  accessibility frames overlap (100 pt frames on a 46 pt step).
- The episode grid, the player, resume and the picker are untouched; their suites stayed green.

**Alternatives rejected.** *Imitating the site's three ratings from our own average* — Shikimori and MAL
are in the payload, so faking them would have been a lie. *Showing the viewer's progress in the info line* —
the site's line describes the release, and progress is already visible in «Продолжить» and the episode grid.
*Keeping the synopsis in the right column* — it would have fought the 420 pt poster for width and left the
column ragged.

**Amendment, same day: size and state after the first real television.** The owner installed the build on
an Apple TV and reported the text block as unreadable at ten-foot distance, and the collection button as
showing nothing when the release is already in a collection.

- The detail screen gets **its own type scale** — chips 22, original title 28, info line 26, genres 24,
  score caption 26, rating labels and vote counters 22, synopsis 30 in three lines. `body` and `callout`
  stay at 20/17 because the profile, settings, player and filters share them; raising those would reflow
  screens nobody complained about. `badge` did move globally, because `GlassBadge` is its only user.
- Chips wrap (`WrapLayout`) instead of truncating: six labels fit the column at 22 pt, a seventh or a long
  localisation must not be clipped.
- `SynopsisFitting` now measures at the size it draws (30 pt, 7 pt line spacing). It mirrors the font by
  hand, so a size change is a two-file change — the «Читать полностью» toggle depends on it.
- The collection entry mirrors the heart: `bookmark.fill` in the accent and the status as its title
  («Смотрю») when the release is in a collection, outline and «В коллекцию» otherwise. The visible title is
  the status but the `accessibilityLabel` stays the action, with the status as the value, so a menu row and
  the button are never confused by VoiceOver or by a test.

---

## 0039 — A score is written outside the screen, and the service's read is trusted last (2026-11-29)

**Context.** The owner rated a release on the Apple TV, left the screen and reopened it: the stars were
empty again and the caption said «Оцените релиз». The screen's log showed the `POST` reaching the service
and answering with the new score, so the write was not being lost — the read was.

**Finding (measured).** `POST …/rating` answers `{"score": 5}` while a `GET` five seconds later still
answers `6`. Both carry `Cache-Control: no-cache, private` and `cf-cache-status: DYNAMIC`, so the lag is the
origin's, not a CDN cache; a new app process ~90 s later saw `5`. The reopened screen therefore read the
*previous* score and, with a perfectly reasonable "the service is the truth" rule, overwrote the score the
viewer had just set.

**Decision.**

- **Writes outlive the screen.** `ReleaseRatingWriter` is a process-wide actor: the model hands it
  `(releaseID, score)` and it loads the token and sends the request itself, so leaving the release — which
  cancels every task the model started — cannot drop a press made on the way out. Writes for one release
  are queued, and the last press wins.
- **A reopened screen reads after the write settles** (`settle(releaseID:)`), so it never reads the state
  from before its own write.
- **The confirmed write outranks a contradicting read for a grace period** (180 s against a measured
  ~90 s lag). The record is a `UserDefaults` entry per release carrying the score and a SHA-256 fingerprint
  of the session token, so another account on the same television cannot inherit it; it is dropped as soon
  as the service agrees, and on 401/403.

**Consequences.**

- `DetailRatingPersistenceUITests` is the regression: rate → leave the screen → reopen → the stars and the
  caption still carry the score. It failed on the previous code twice (`0` instead of `6`, then `6` instead
  of `5`).
- `docs/api-notes.md` records the read-after-write lag with the raw exchange; `docs/PRIVACY.md` lists the
  local record.
- Not covered: a write that fails while the screen is already gone can only be logged — there is no surface
  left to say it on; the next open shows the service's value. Whether the lag can exceed 180 s is unknown;
  the service documents none of it.
- A new pairing issues a new token, so after signing out and in again the record no longer matches and the
  protection is lost for that session until the next write. That is the accepted price of never showing one
  viewer's score to another on the same television.

**Alternatives rejected.** *Polling the read until it matches the write* — a request storm against a
service we are guests of, for a defect that is the service's own. *Trusting the optimistic value forever* —
it would hide every genuine change made elsewhere. *Blocking the back action until the write returns* — a
remote that will not go back is worse than a stale caption.

---

## 0040 — The long-running branch is merged, and `main` is the working branch again (2026-11-29)

**Context.** Since the sidebar shell (ADR 0028) all work lived on `feat/sidebar-navigation`, and `main`
kept the old top-bar UI, 39 commits behind. `docs/HANDOFF.md` told every new agent to start there, which
made the branch a permanent fork in practice.

**Decision.**

- Pull request **#1** carried the branch into `main` with a **rebase merge**: `main` has never held a merge
  commit, and keeping the history linear was worth the rewritten SHAs. The branch stays as a pointer at the
  pre-merge history and is not to be continued — `main` is the working branch, and `docs/HANDOFF.md`,
  `AGENTS.md` §3 and `docs/OPENCHAMBER.md` now say so.
- Before merging, CI was repaired: the required job had been red since the minimum target became tvOS 27
  (ADR 0029), because the `macos-26` runner stops at the tvOS 26.5 SDK and cannot compile
  `tabViewSidebarHeader`. Both jobs now run on **`xcode-27`** (Xcode 27 by default, tvOS 27.0 SDK and
  simulators, GA since 2026-10-15), and the pull request went green on it.

**Consequences.**

- A rebase merge rewrote every commit SHA: `main` and `feat/sidebar-navigation` share no commits even though
  their content was identical at merge time. Anything pinned to an old SHA (a TestFlight build, a note in
  memory) refers to the pre-merge history.
- `main` is now verified by CI on every pull request, which the branch never was.
- The UI job remains advisory: on the hosted runner it skips every account-dependent suite, so a green run
  there means "compiles and builds", not "the screens work".

**Alternatives rejected.** *Squashing the 39 commits into one* — the history is the only record of why each
change exists, and the memory protocol expects it. *Merging against the red required check* — the failure
was environmental, but merging a red branch teaches everyone to ignore it.

---

## 0041 — The «Главная» rails live above the tabs (2026-11-29)

**Context.** Switching to another section and back showed an empty screen with «Загружаем новинки…» for one
to two seconds: `TabView` destroys an unselected section, and the rails' `@State` models died with it, so
both were fetched again — the favourites rail only after the 117 KB feed request finished. «Новинки» had a
second, unrelated defect: `refreshInPlace` threw the answer away when the id set had not changed, so a new
episode, rating or `fresh_at` never reached the cards until the app restarted.

Lifting the models into the shell had already been tried on 2026-11-27 and reverted: the feed never left its
loading state. The mechanism, found now: the section's `.task` is cancelled when the section is unloaded,
`load()` had already set `.loading`, and the cancellation guard returned without touching the state. A model
owned by the view was recreated `.idle` on the next visit, which hid the bug; a model owned by the shell
stayed on the spinner forever, and `loadIfNeeded()` only ever started from `.idle`.

**Decision.**

- The three rail models are created in `HomeStore`, owned by `RootShellView` and passed into the section, so
  they outlive it. A return to «Главная» paints the loaded rails and refreshes them in the background.
- Each model runs its request in a `Task` it owns, never in the section's `.task`, and a cancelled load
  returns to `.idle` so the next visit can try again.
- The rails start together, not one after another.
- `RailContentMerge` keeps the ids already on screen in their order and replaces only the elements, so a
  refreshed card updates without moving focus. A genuinely different id set is taken as the service ordered
  it.
- «Ожидается сегодня» reads `scheduleNow()`'s `today` bucket and keeps entries with no published episode and
  an unfinished season. `release.isOngoing` is not consulted — the bucket is the service's calendar, and two
  of seven live entries were not ongoing. The rail hides itself when nothing is left, and the answer (185 KB,
  `no-cache`, no validator) is fetched once per activation plus a fifteen-minute timer.

**Consequences.**

- «Главная» is the first section whose data survives a tab switch; the grids still lose focus, scroll and
  data, and that half of `docs/NAVIGATION.md` §7 remains open.
- The models now outlive sign-in and sign-out, which happens in the profile cover: signing in or out
  explicitly re-reads the favourites, or the previous account's rail would stay on screen.
- Renaming «Новинки» → «Самое актуальное» is part of the same change; `screen.latest.*` were orphaned and
  are gone.

**Alternatives rejected.** *A snapshot cache under each section instead of moving the models* — it keeps two
sources of truth for the same rail and pays a copy per visit; it stays the fallback if a model ever needs to
be owned by a section again. *Polling the schedule like the feed* — the answer is 185 KB without a validator,
so a short cadence would be a request storm for data that changes once per release.

---

## 0042 — Cards take the platform's focus effect, on the artwork only (2026-11-29)

**Context.** Every poster drew its own focus: `scaleEffect(1.04)`, a hand-drawn white ring and a heavier
shadow. The owner compared it with the Apple TV home screen, where a tile lifts and a highlight travels over
it with the touch surface, and asked for the same. Nothing in the app used `hoverEffect`, and the reason is
that a hand-built scale cannot follow a finger — the movement is the platform's, not ours.

The system's options were measured on tvOS 27.2 rather than guessed, by shooting the same focused card nine
ways and comparing pixels:

- `.automatic` and `.lift` are the **same** effect on this card (identical bytes) and they do **not** scale
  the tile: they draw a glass plate behind it. On the whole card the plate washes the caption — the text goes
  pale and the rating row pokes out of the plate's edge.
- `.highlight` does not lay material on the caption, but clips the card's own edges: the ring, the first glyph
  of the title and the rating's descenders disappear, and the visible size falls back to unscaled.
- The effect applied to the **artwork alone**, with the caption as the artwork's sibling, keeps the plate and
  its ~1.077 scale on the poster: the caption stays readable, and the plate is drawn behind the enlarged art,
  so what the viewer sees is the poster growing rather than a plate.

**Decision.**

- `.hoverEffect(.lift)` sits on the artwork; the title and rating line are its sibling.
- The card no longer scales, rings or throws a focus-sized shadow itself. The resting shadow stays, because
  it separates a poster from the backdrop; the platform draws the elevation's own.
- `Reduce Motion` turns the effect off and draws a static ring instead. The lift is a scale animation and the
  setting must not make focus invisible; this is the first place in the app that honours the setting.
- `EpisodeCard` takes the same treatment on its preview, with the watched bar, the length pill, the
  «Продолжить» ring and the grey-out of an unplayable episode drawn outside the hovered subtree.

**Consequences.**

- The hover effect's container becomes the button's accessibility frame. With the caption inside the button the
  element collapsed to the poster — measured `412.51 × 589.0` focused against `672.5` once the caption moved
  outside, so VoiceOver would have highlighted the art while reading the title. The caption sits outside the
  button for that reason, and the frame is asserted by `CardFocusEffectUITests`.
- The button is now the poster: the caption is not part of the press or focus area. It never was focusable, so
  nothing lost a way to be reached, but the press feedback is smaller than the card.
- The growth is ~7.7 % (the platform's), not the 4 % the card drew before; at the smallest poster scale the
  difference is the one thing left unverified on a real Apple TV, together with how the highlight looks in
  motion — a still frame cannot show it.

**Alternatives rejected.** *The effect on the whole card* — washes the caption. *`.highlight`* — clips the card.
*A hand-built tilt and sheen* — tvOS has no phase or geometry-driven hover in SwiftUI (that API is visionOS
only), and `AGENTS.md` §7 asks for the system's own effect rather than an imitation. *Leaving the ring as
well* — next to the platform's plate it read as two effects fighting.

---

## 0043 — Rails get one caption panel, and «Самое актуальное» pages the catalogue (2026-11-29)

**Context.** The owner compared the home screen with the official AndroidTV client. There a rail is bare
posters with a single caption block underneath that follows the focus —
«2026 осень · Фэнтези · Серии: 1-9 · Обновлен 2 минуты назад, 19:59» — and walking right keeps producing
older releases until the viewer gives up. Our rails repeated a title and a rating under every poster and
ended after fourteen releases.

**Decision.**

- The per-card caption leaves the rails; the grid keeps it. `RailInfoPanel` shows the focused card's title on
  one line and one metadata line: year and season, genres, the rating star, the episode range, the update
  time. Pieces are optional and take their separator with them, so a release without genres has no empty dot.
  The panel is not focusable, lets presses through and is hidden from VoiceOver, because every card already
  carries the same title in its own label.
- The episode range comes from the release detail, once the card has held focus for 400 ms, cached for the
  run and shared by all rails. `episodes_total` is never used: it is the announced count, not the published
  one — Bleach announces 366 and holds 359.
- «Самое актуальное» reads `POST /anime/catalog/releases` sorted `FRESH_AT_DESC`, twenty per page, instead of
  the fixed latest feed. Verified live: 1945 releases over 98 pages, pages do not overlap, page 1 begins with
  the same ids the feed returns. The next page is requested when focus is within five cards of the end, never
  two at once, and paging stops when the service reports no next page.
- A background refresh replaces page 1 only, keeps the pages already appended behind it, and keeps the
  on-screen order of the ids it already has, so a tick neither shortens the rail nor moves focus.

**Consequences.**

- A focused card now costs one detail request. That is the price of the «Серии» piece; it is debounced, cached
  per release and never spent on cards the viewer merely passes over. If the budget ever matters, the piece
  can be dropped without touching the rest.
- «Самое актуальное» is unbounded rather than fourteen items. The catalogue's ordering is the feed's ordering
  at the head, so the rail means the same thing; it is simply longer.
- VoiceOver loses the per-card visible caption but keeps the label, and the panel is deliberately silent.
- The AndroidTV rail also mixes YouTube trailers between releases. Ours will not: YouTube is postponed and the
  public API exposes no such feed. That is the one visible difference from the reference.

**Alternatives rejected.** *Keep the caption under every card and add the panel* — two captions for the same
thing. *Use `episodes_total`* — it describes the announcement, not what is playable. *Fetch all pages up front*
— 98 requests for a rail the viewer may never scroll. *A "load more" button* — the remote has no room for it
and the reference does not have one.

---

## 0044 — The week is a section, and the home rail points at it (2026-11-29)

**Context.** The AndroidTV client ends «Ожидается сегодня» with an arrow that opens the full week of airings.
`scheduleWeek()` already existed in the package (ADR 0043's work), and the rails had just grown the caption
panel — the two pieces the screen needs.

**Decision.**

- «Расписание» is a **section** of the sidebar (tab between «Каталог» and «Настройки»), with its own
  navigation stack, because a schedule card opens a release and that push has to survive a section switch like
  every other one (ADR 0028 §7).
- The arrow at the end of «Ожидается сегодня» is a **trailing tile inside `HomeRail`**, not a second rail type.
  It switches the shell's section rather than pushing a screen onto the home stack: one entrance, one back path,
  and no duplicated screen in two navigation histories.
- One `HomeRail` per weekday, so the schedule inherits the panel, the focus behaviour and the paging rules by
  construction. The first day's rail takes the default focus.
- Grouping is by `release.publish_day.value`. An empty day draws nothing; an entry with no weekday is dropped
  rather than guessed into one.
- Weekday names come from our catalogue (`weekday.1`…`weekday.7`), not from the service's Russian
  `publish_day.description`, because the app is localised into English too.

**Consequences.**

- Two screens now share one rail component; a change to the panel or to the focus treatment lands on both, which
  is the point.
- The schedule keeps its own `EpisodeRangeStore`. Sharing the home one would couple two sections' lifetimes to
  save one detail request per title opened in both.
- The week is fetched once per visit and refreshed in place after a minute — no timer, because a week does not
  change between two glances and the answer is 325 KB.

**Alternatives rejected.** *Pushing the schedule onto «Главная»'s stack* — two histories for one screen, and a
back button that returns to a rail the viewer never left. *A separate rail type for the arrow* — a second
component to keep in sync for one tile. *`publish_day.description` as the day title* — correct in Russian and
wrong in English.

---

## 0045 — Rail geometry read on the television: 34 pt titles, a 48 pt gap, 130 % default (2026-11-29)

**Context.** ADR 0042–0044 shipped the caption panel, the endless rail and the week. On the owner's television
three things were wrong at ten-foot distance: the rail titles read too small, the focused poster's platform lift
almost touched the title above it, and the grown tile reached into its neighbours. The reference he compares
with, the AndroidTV client, has none of the three.

**Decision.**

- Rail titles 29 → 34 pt. The panel below a rail is 40 pt, so the section name still reads as a label rather
  than as a competing headline.
- The carousel carries 28 pt of top padding instead of 8. The platform's lift grows a tile by ~7.7 % and moves
  its top edge about 20 pt up at 150 %, which is the distance that was missing.
- Rails get **their own** gap: `railSpacing` 48 pt. `gridSpacing` stays 28 for the six-column catalogue grid,
  where a poster never lifts and 28 is what makes six columns fit. Sharing one token would have shrunk the grid
  to fix the rails.
- `PosterScale.default` 150 % → 130 % (partly superseding ADR 0036 and ADR 0037). With the wider gap, at 150 %
  the fourth poster ends past the width the shell leaves and only three fit; at 130 % four do. A viewer who
  already stored a scale keeps it — this changes a fresh install and the fallback for an unreadable value.

**Consequences.**

- Four full posters and most of the fifth at the default, measured: pitch 292 / 365 / 414 pt at 100 / 130 /
  150 %, and the clearance between the title's last glyph row and the focused tile is ~24 pt at every scale
  (`RailGeometryUITests` asserts both facts and keeps the frames).
- `SettingsUITests` moved with the design: a fresh install shows 130 %, the pitch assertion is tile width + 48,
  and the suite restores 130 % instead of 150 % so the other suites see the shipped default.
- Existing screenshots and the App Store gallery were shot at 150 %; they show a rail that a fresh install no
  longer draws, and were re-taken.

**Alternatives rejected.** *Widening `gridSpacing` itself* — fixes the rails by shrinking the six-column grid.
*Reducing the lift* — it is the platform's effect, and ADR 0042 chose to keep it. *Keeping 150 % with three
posters visible* — the rail stops reading as a row of posters.

---

## 0046 — The rail panel names one genre, and the endpoints disagree about which (2026-11-30)

**Context.** ADR 0043 gave the rails a caption panel that printed the release's whole genre list («Экшен,
Фэнтези»). The owner compared the shipped app with the official AndroidTV client side by side: that one names a
single genre, and at ten-foot distance a list reads as noise next to the rating and the episode range.

**Decision.** The panel prints the **first** entry of the release's `genres` array, in the order the payload
delivers it, with no sorting and no filtering. An empty array, or a first entry the API left unnamed, drops the
segment instead of borrowing a later genre. The full list stays on the detail screen and in the catalogue
filters, where it is the point. Because «Расписание» reuses `HomeRail` → `RailInfoPanel`, both screens change
together.

**Consequences.**

- Verified on the live feed: the first entry reads as the main genre for all ten releases checked (Ужасы,
  Романтика, Экшен, Комедия, Сёдзе, Исторический, Драма) — it is editorial order, not alphabetical. No release
  in the feed or in `/anime/schedule/now` shipped an empty `genres`.
- **The order is a property of the response, not of the release.** For release 10334 the feed and the detail
  screen return `[Экшен, Фэнтези, Сейнен]` while `/anime/schedule/now` returns `[Сейнен, Экшен, Фэнтези]`; for
  10302 the feed says «Романтика» and the schedule says «Сёнен». So the same title can name a different genre on
  «Главная» and on «Расписание». Making them agree would need a rule the payload cannot supply — either the
  detail request the panel already makes for the episode range (which would swap the genre ~0.4 s after focus),
  or a fixed preference list (a guess). Left as is, and recorded here so it is not rediscovered as a bug.
- `HomeUITests.testRailInfoPanelNamesOneGenreOnly` proves the shape, not the name: every metadata piece except
  the rating (locale decimal comma) and the freshness phrase (comma before the clock) must be comma-free, so a
  return to `joined(separator: ", ")` fails. A wrong-but-single genre is not caught — the test cannot read the
  API.

**Alternatives rejected.** *Keeping the list* — the owner's comparison. *Sorting the genres to make the first
one stable* — invents an order the service did not choose. *Taking the genre from the detail payload* — see
above: it trades a cross-screen difference for a visible swap under the focus.

---

## 0047 — The panel's episode range is prefetched, and the rail's geometry stops following focus (2026-11-30)

**Context.** The owner installed build `202611300015` on his Apple TV and recorded two bugs. The «Серии: 1-9»
segment appeared about a second after the focus landed, so the panel visibly filled itself in; and focusing the
arrow tile «Открыть полное расписание» at the end of «Ожидается сегодня» moved the whole rail upwards.

**Measured, not guessed.** The second was the panel's 400–456 ms dwell plus a 177–365 ms detail request (median
230); publishing the answer cost under 10 ms. The jump was **not** the tile being shorter than a poster — both
were 515.5 pt tall. Under the arrow the panel drew one line instead of two, the content was 42 pt shorter, and
the scroll view, already at the bottom of the page, moved the whole block up by exactly that.

**Decision.**

- `EpisodeRangeStore` gains a bounded prefetch: a rail warms the details of the cards in and just around the
  visible window (the default rail 8 ahead before focus, 6 ahead on each focus change, always 1 behind for a Back
  press), at most **3 requests on the wire**, deduplicated by id, sharing the panel's own asks, cancelled when the
  window moves or the rail disappears, and remembered for the session. A cancelled prefetch is never cached as
  "no episodes".
- `RailInfoPanel` asks the cache first: `loaded` paints in the same pass as the title, `inFlight` waits for the
  request already on the wire instead of spending the dwell again, and only `missing` pays the dwell. The range is
  stored with the release id it belongs to, so a late answer cannot paint the previous card's range under a new
  title.
- The panel's metadata line is **always present and always one line** (`lineLimit(1)`, `minimumScaleFactor(0.8)`),
  and the arrow tile's caption draws the same two-line block. The tile also takes the poster's box
  (`width × width / (2/3)`).

**Consequences.**

- Measured after: cards 2–10 of «Самое актуальное» show «Серии» in the same probe read as the title (0 ms); the
  first card of a cold start still fills once, because its id only exists with the feed.
- The rail's top edge is 316.5 pt with a poster focused and 316.5 pt with the arrow focused, height 511.5 pt in
  both.
- Request budget: about 11 detail requests on the first paint of «Главная» (the default rail's window plus one
  card for each other rail), then only what the window newly covers. `RailEpisodeRangeUITests` fails if the range
  is late, `RailGeometryUITests` fails if the top edge moves.
- Metadata that used to wrap to a second line now shrinks to 80 % instead. A long title still truncates.

**Alternatives rejected.** *Shortening the dwell* — it is what keeps a walked rail from requesting every card it
passes, and the request itself was half the delay. *Prefetching the whole rail* — hundreds of details per rail for
cards nobody focuses. *Fixing the jump by making the tile taller* — the tile was already the poster's height; the
height came from the panel.

---

## 0048 — The player moves between episodes by itself, and the bar carries the two neighbours (2026-11-30)

**Context.** The player played one episode. Reaching the end left the viewer on the last frame, and the only way
to the next episode was to leave the player, find the episode picker and start again — which is what the
"next episode" hint did: it closed the player and re-opened it, with the detail screen flashing in between. The
owner asked for the standard previous/next controls and for autoplay, switchable, on by default.

**Decision.**

- `PlaybackRequest` carries the release's **playable episode list** instead of a single `nextEpisode`. After one
  switch the neighbour the detail screen handed over is no longer the answer, so the player has to own the
  sequence. `EpisodeSequence` (Kit) answers previous/next; a `PlaybackRequest` for another episode is built from
  the same release, so no API call is made to switch.
- The transport bar gets two plain `UIAction`s with the system's own skip glyphs (`backward.end`, `forward.end`),
  placed before the quality menu. They are **absent** — not disabled — on the first and last episode, and the
  payload signature includes their availability so they appear and disappear as the episode changes. The title is
  read by VoiceOver only; tvOS never draws it.
- Switching happens inside the player: the item is replaced, `externalMetadata` follows, the chosen quality is
  kept when the new episode offers it, and playback starts from the beginning. The old episode's position is
  written **before** the request is replaced, so the new episode's progress can never be stored under the old
  episode's id.
- Autoplay listens for `AVPlayerItemDidPlayToEndTimeNotification` and checks the item by identity, so a late
  notification from an item that was already replaced cannot start another episode. It is a setting
  (`tv.anitv.playback.autoplaysNextEpisode`, **on** by default) with a third switch in «Настройки». The default is
  applied in `load()` rather than by `bool(forKey:)`, which cannot tell "never written" from "written as false".
- The "next episode" hint is suppressed while autoplay is on: otherwise the hint and the automatic switch would
  race for the same end of the file.

**Consequences.**

- The last episode simply stops: `hasReachedEnd` is set, nothing starts, no error.
- `PlayerSkipUITests` now turns autoplay off before checking the ending hint — the hint is what that suite is
  about, and autoplay legitimately suppresses it. `DetailAndPlayerUITests` walks the bar from the top because two
  entries were added.
- `PlayerEpisodeNavigationUITests` proves the switch by the episode the player reports, not by a button existing,
  and proves autoplay both ways: with the switch on the next episode starts, with it off the player stays at the
  end. The end is reached by seeking eight seconds before it (a test-only launch argument), so the stream, the
  seek, the end notification and the switch are all real.
- Not proven on a real Apple TV: how the two glyphs read at ten feet, and whether VoiceOver announces them well.

**Alternatives rejected.** *Keeping the hint and skipping the autoplay switch* — the owner asked for autoplay that
can be turned off. *A custom transport bar* — the system one expresses this. *Re-opening the player from the detail
screen on switch* — the flash is what the owner reported as wrong.

---

## 0049 — Delivery runs on an App Store Connect API key, and a build is not delivered until Apple says VALID (2026-11-30)

**Context.** Three builds went to TestFlight on 2026-11-30. The first two used the `xcode` route — the Apple ID
signed into Xcode, `destination = upload`, no credentials anywhere. The third failed with **`exportArchive No
Accounts`**, and behind it **`No "iOS Distribution" signing certificate ... with a private key was found`**: Xcode
had lost the account, and the keychain held only a development identity, because that account had been supplying
the distribution certificate on demand all along. The archive was fine; signing and the upload were blocked, and
nothing in the repository could say so, because nothing in it knows what Apple thinks of a build.

**Decision.**

- The **accountless route is the default** whenever `APPLE_API_KEY_ID` is in the environment
  (`UPLOAD_VIA=apikey`): export with `Config/ExportOptions-apikey.plist` — manual signing, no account — then
  `altool --validate-app` and `--upload-app` with the API key. `altool` without a key now means "automatic signing
  plus altool" and still needs the Xcode account; `xcode` stays as the no-secret route for a machine that has one.
- The signing material lives on the build machine, not in the repository: a `DISTRIBUTION` certificate issued
  through the API for a CSR generated locally (expires 2027-11-30), its private key in the login keychain, and the
  profile `AniTV App Store` (`TVOS_APP_STORE`) installed under `~/Library/MobileDevice/Provisioning Profiles/`.
  The names the export refers to are in `Config/ExportOptions-apikey.plist`.
- **`scripts/asc.py`** signs its own ES256 token with the same `.p8` and answers two questions the repository could
  not answer before: what Apple thinks of the recent builds (`builds`, with `processingState`) and what the team
  holds (`certificates`). It also issues the certificate and the profile, so the two API calls are reproducible
  instead of retyped.
- Credentials never enter the repository: identifiers in `~/.config/anitv/appstoreconnect.env`, the key in
  `~/private_keys/AuthKey_<key id>.p8` (where `altool` looks by default), both readable by the owner only.
- The loop is now written down as a procedure — gates, commit, upload, **wait for `VALID`**, record the build in
  `docs/PROJECT_MEMORY.md` — in `AGENTS.md` §6 and `docs/RELEASE.md` §0, and uploading and checking need no
  further confirmation once the owner has asked for the build.

**Consequences.**

- A lost Xcode account is no longer a blocked release. `xcrun altool --build-status` is not the tool for the status
  check — it wants a `--delivery-id` the Xcode route never prints; the API is.
- The certificate and the profile are per-machine state that CI does not have: the public runners keep their own
  job (build and test), and delivery stays on the owner's Mac until someone puts the same material into a secret
  store.
- Rotation is a date, not a ritual: the certificate expires 2027-11-30, builds expire after 90 days, and
  `Provisioning profile ... doesn't include signing certificate` means the profile drifted from the certificate and
  has to be re-issued.
- Verified end to end: build `202611300239` was exported with the manual plist, uploaded with `altool` (2.97 MB,
  `UPLOAD SUCCEEDED`, delivery `c6d20ec6-9e09-4c3d-a565-5147814d5ced`) and read back as `VALID`.

**Alternatives rejected.** *Signing in to Xcode again* — it fixes this machine and breaks the next one, and it makes
every upload depend on a session that expires. *Transporter by hand* — the same missing certificate, with a GUI.
*Reporting the build after a successful upload without asking Apple* — that is exactly how "uploaded" gets confused
with "delivered".

---

## 0050 — The player asks the television for the video's frame rate itself (2026-11-30)

**Context.** The owner asked for AFR — the television following the frame rate of the film — and reported what
made the question concrete: «Согласовать частоту кадров» is on on his Apple TV, other apps do switch it, but
AniTV never has, in any build. tvOS has no API to set a display mode; the only lever is a *request* through
`AVDisplayManager.preferredDisplayCriteria`, honoured while the owner allows matching
(`isDisplayCriteriaMatchingEnabled`). `AVPlayerViewController` fills that request in by itself, and its
`appliesPreferredDisplayCriteriaAutomatically` is `true` by default (verified by instantiating the controller in
the tvOS 27.2 simulator). It stayed silent for one reason: AniLiberty serves MPEG-TS through a **media** playlist
that carries no `FRAME-RATE` (each quality is its own URL, there is no `#EXT-X-STREAM-INF`), so AVFoundation has
nothing to derive criteria from. Measured on a real segment: H.264, 1920×1080, **23.974 fps**.

**Decision.**

- The player publishes the criteria itself. `DisplayMode` reads the item's video track
  (`load(.nominalFrameRate)`, `load(.formatDescriptions)`), normalises the rate with
  `FrameRateMatching.refreshRate(forNominalFrameRate:)` — nearest broadcast rate within 1 %, otherwise `nil` — and
  writes `AVDisplayCriteria(refreshRate:formatDescription:)` to `view.window?.avDisplayManager`. `nil` means
  "change nothing": a rate the app cannot place is not guessed at.
- `appliesPreferredDisplayCriteriaAutomatically` is switched **off** on our controller, so the criteria have one
  owner and the screen cannot be switched twice or flipped back by AVKit's empty answer.
- The request is made when the window appears and re-made when `player.currentItem` changes (another episode,
  another quality — same rate, so no second black frame), and taken back on `viewDidDisappear`, on
  `dismantleUIViewController` and when the viewer turns matching off. «Главная» is never left in the film's mode.
- The switch is the viewer's, in the app: «Согласовывать частоту кадров»,
  `tv.anitv.playback.matchesDisplayFrameRate`, **on** by default, applied from the next player start like the
  other playback switches. «Настройки» also show whether the Apple TV itself allows matching, read from
  `isDisplayCriteriaMatchingEnabled`; tvOS cannot be asked to open its own settings, so that line is text.
- The skip hint is hidden from `AVDisplayManagerModeSwitchStartNotification` to `…EndNotification`: the picture is
  black during the switch, and a control hovering on it is worse than a second of nothing.
- `QualityPlayerViewController` moved to its own file: the additions pushed `PlayerViewController.swift` past the
  `file_length` limit that `swiftlint --strict` turns into an error. The code moved unchanged.

**Consequences.**

- What the app can promise is a request, not a mode. With matching off on the box nothing happens, and the app
  says so instead of pretending. The status line is the answer to "why did nothing change".
- The first seconds of an episode can be black while the television re-syncs; that is the system, not the player.
  The app keeps its own controls off the screen until the switch ends, and leaves the transport bar to AVKit.
- Only rates within 1 % of a broadcast rate are requested. A stream with an unusable measurement leaves the screen
  alone — the same behaviour as before this ADR, so the feature cannot make playback worse than it was.
- The switch is unverified on hardware until a build is watched on the owner's Apple TV: a simulator reports
  `isDisplayCriteriaMatchingEnabled == false` and never changes mode. The evidence available here is the measured
  frame rate, the build, the tests and the logs (`category: DisplayMode`).

**Alternatives rejected.** *Trust AVKit* — it has done nothing for a year because the playlist gives it nothing;
the owner's report is the measurement. *Read `FRAME-RATE` from the playlist* — the attribute is not there, and the
API returns one playlist per quality rather than a master playlist. *Ask for 24 Hz unconditionally* — wrong for
25 fps (PAL) material and for anything the service adds later; the track already says what it is. *A switch that
turns the Apple TV setting on* — no app can write another app's (or the system's) settings. *Switching the mode
without asking the owner* — the device is theirs, and a black frame on every episode is exactly the kind of thing
a viewer must be able to turn off.

---

## 0051 — Back inside a rail returns to the rail's first card (2026-11-30)

**Context.** On «Главная» a rail holds sixty or more posters, and the only way back to its start was one Left
press per card. The owner asked for one press of Back to put the rail at its beginning, and confirmed two
boundaries: at the first card Menu must keep doing what it does today, and the behaviour must be the same in
«Расписание», which draws the same rail. Nothing in the app handled Menu outside the player and its pickers;
`docs/NAVIGATION.md` §3.4 says Back inside a section pops its stack and, at the section root, never changes the
section.

**Decision.**

- Menu is handled **per card**, not by the rail's container: the poster is the focusable view, so its `Button`
  is where the exit command arrives. Every card except the first carries `.onExitCommand`; the first card carries
  none, so at the start of a rail Menu travels exactly the path it travelled before. That asymmetry is the whole
  design — a handler on the container would have swallowed Menu at the first card too and made «Главная» a place
  the remote cannot leave.
- Focus at the rail level: `HomeRail` owns one `@FocusState<Int?>` and hands each card a `FocusInput`
  (binding + index) through `PosterCard`. A card then reads its focus from that shared state instead of a private
  `@FocusState`; the grid keeps the private one, so «Каталог» is untouched.
- The jump is `ScrollViewReader.scrollTo(0, anchor: .leading)` followed by `focusedCard = 0`, both without
  animation and in that order: a lazy stack builds no view it has not scrolled to, and an eased flight across
  sixty cards would keep the viewer waiting for seconds when Menu means «дай начало».
- The caption panel is set from the list's first release in the same call. After a jump from the far end the
  first card is outside the lazy window and appears already focused, so its `onFocusChange` reports nothing and
  the panel would otherwise keep the caption of the card that was left behind.
- The arrow tile that ends «Ожидается сегодня» behaves the same way; a rail with no cards attaches no handler,
  because there is nothing to return to.

**Consequences.**

- One press instead of N, in every rail of «Главная» and «Расписание». Back at the first card still reaches the
  sidebar exactly as before, which the third UI test pins down (the focus lands on the panel's unnamed row while
  the app stays in the foreground).
- The jump works for cards the lazy stack has not realised, because the scroll precedes the focus change.
- `PosterCard` now has two focus owners in principle — its own `@FocusState` or the rail's slot — but exactly one
  branch is built per card, so the button never carries two `.focused` modifiers.
- Proven by `HomeRailBackUITests`: four Right presses move the focused card to `x ≈ 1504`, one Menu returns it to
  `x ≈ 130` on the same rail and the panel names that release; the same holds for «Обновления в избранном»;
  Menu on the first card leaves the rail alone.

**Alternatives rejected.** *Handle Menu on the rail's container* — it would also catch the press at the first
card, and SwiftUI offers no "pass this one through". *Count Left presses and rewind them* — wrong as soon as the
viewer lands on a card by any other route, and it animates through every card. *Re-issue `defaultFocus`* — it
chooses default focus, not current focus, and would fight the focus engine mid-session. *Scroll without moving
focus* — leaves focus off-screen, and the next Right press drags the rail back.

---

## 0052 — The rail goes home by rebuilding its strip, not by scrolling to a card it no longer has (2026-11-30)

**Context.** ADR 0051 shipped the rail's Back-to-start and passed its UI test. On the owner's Apple TV it did
not work: the caption panel jumped to the first release, focus stayed on the card at the far end and the strip
did not move — recorded on build `202611301345`. The short test had walked four cards, where the first poster is
still inside `LazyHStack`'s window; the owner had walked ten. Reproduced in the simulator from the **sixth** card
on: the first card is removed from the accessibility tree, `ScrollViewReader.scrollTo(0)` does nothing at all
(it cannot scroll to a view that does not exist), and `@FocusState = 0` is silently dropped for the same reason,
while the focus engine keeps — and re-scrolls to — the card that still holds focus. Deferring the focus
assignment by one main-actor turn changed nothing; the scroll itself never happened.

**Decision.** The strip has an identity: `@State private var stripGeneration`, applied as `.id(stripGeneration)`
to the horizontal `ScrollView`. Going home is:

1. put the panel on the list's first release (it lives outside the strip, so it cannot flicker);
2. clear `focusedCard`;
3. bump `stripGeneration` — a new strip starts at its leading edge with poster 0 built, which is both the scroll
   and the view the focus engine needs;
4. one main-actor turn later, set `focusedCard = 0`, because the strip has to be committed before a focus state
   can name a card inside it.

`ScrollViewReader` is gone from `HomeRail`: around a lazy stack it promised a jump it cannot perform. The UI test
now walks until the card it started from leaves the accessibility tree (it did at six), so the far case is the
one that runs, not the near one that passed by accident.

**Consequences.**

- The behaviour no longer depends on the size of the lazy window, which differs between a simulator and a
  television — the exact assumption that made the first test lie.
- Rebuilding the strip is heavier than a scroll: the cards are created again. Artwork comes from the cache, and
  nothing animates, but a flash on real hardware is something only the television can show. If one is seen, the
  next step is to keep the strip and animate the offset, not to re-add `scrollTo`.
- The first card still carries no exit handler, so Menu at the start of a rail keeps the platform path (ADR
  0051 stands; only its mechanism is superseded).
- Proven in the simulator: from the sixth card, one Menu returns focus to `x ≈ 130` with the strip at its
  leading edge and the panel naming that release; the near test, the second-rail test and the first-card test
  still pass. **Not** proven: that the rebuilt strip does not flash on the owner's Apple TV.

**Alternatives rejected.** *`scrollTo` with a deferred focus assignment* — measured: the strip does not move at
all, so there is nothing to focus. *Waiting a fixed time for the lazy stack* — the same race with a timer, and a
number nobody can justify. *An animated scroll from the far end* — sixty posters wide, and it still ends on a
card the stack may not have built.

---

## 0053 — A build goes to TestFlight only when the owner asks for one (2026-11-30)

**Context.** ADR 0049 wrote that uploading and checking are routine "once the owner has asked for the build to
go out", and that sentence was read broadly: three builds were uploaded in one session — the frame-rate work,
the rail's Back, and the fix for that Back — because each looked finished and each wanted a check on the
television. The owner answered plainly: upload only when he has explicitly asked (2026-11-30).

**Decision.** `scripts/release-testflight.sh` runs only on an explicit request for that build. A finished feature,
a regression that "needs checking on the hardware", the end of a session and the fact that a previous build was
wanted are all **not** permission. Checking an already-uploaded build (`python3 scripts/asc.py builds`,
`... certificates`) stays unrestricted: it reads Apple's state and changes nothing. `AGENTS.md` §2.1 and
`docs/RELEASE.md` §0 now say this in those words.

**Consequences.**

- The loop keeps its five steps, but step 3 has a gate in front of it that is the owner's, not the agent's.
- A session that finishes work says so and stops; the build that carries it exists when the owner asks.
- Nothing about the route changes: the accountless API-key export, the certificate and the profile stay as ADR
  0049 describes.

**Alternatives rejected.** *Treat "we need to verify on the TV" as implicit permission* — that is exactly the
reading the owner rejected; the verification can wait for his word. *Ask in every session before uploading* —
the ask is the rule, not a formality: the agent proposes, the owner decides.

---

## 0054 — The rail's return is one short transition, the same length from any card (2026-11-30)

**Context.** ADR 0052 replaced the failed scroll with an instant strip rebuild. On the simulator the owner saw the
behaviour work but called it jerky: the rail appeared at its start with no transition at all. He asked for a
smooth return that does **not** stretch with distance. A true flight across the rail stays impossible for the
reason 0052 records: cards past the lazy window do not exist, so there is no scroll to animate.

**Decision.**

- The rebuild is animated as a whole: the outgoing strip slides 80 pt to the trailing side while fading out, the
  incoming one arrives from the leading side, fading in. Direction reads as "back"; nothing travels across the
  cards.
- **One duration, 0.24 s, ease-out**, held in `HomeRail.returnTransitionDuration` with a comment that it is not
  derived from the distance: the strip is replaced rather than scrolled, so the second card and the sixtieth cost
  the same. That is the owner's requirement, and the reason a distance-proportional easing was rejected.
- Focus is assigned in the animation's completion, not beside it: the incoming strip lands already focused on
  poster 0 instead of flashing unfocused or pulling focus off a card that is on its way out.
- `accessibilityReduceMotion` keeps the instant rebuild with the one-turn focus hop of ADR 0052.

**Consequences.**

- The rail never keeps the viewer waiting, whatever the walk; the motion is a dissolve-and-slide, not a scroll,
  which is the honest shape of "go home" in a lazy strip.
- The animation runs on every return, including a one-card step back, where a real scroll might have looked more
  natural. Uniformity was chosen over a second code path that guesses whether the first poster is still built.
- Unverified: how the 80 pt slide reads at the 150 % poster scale, and whether the rebuilt `LazyHStack` flashes on
  real hardware. Both are watchable only on the owner's television.
- Proven in the simulator: `HomeRailBackUITests` 4/4, `HomeUITests` 9/9, `RailGeometryUITests` 3/3; a temporary
  probe showed focus arriving at 0.746 s after the Menu press, consistent with the 0.24 s completion rather than a
  next-tick rebuild.

**Alternatives rejected.** *Animate `ScrollViewReader.scrollTo`* — it cannot reach a poster that is not built
(ADR 0052). *Distance-proportional easing* — exactly what the owner ruled out. *Stepped scrolling to nearby
anchors* — a visible cascade and a duration that grows with the walk. *Leave it instant* — rejected by the owner.

---

## 0055 — The rail returns by setting the scroll position, not by replacing its strip (2026-11-30)

**Context.** ADR 0052 rebuilt the strip because `ScrollViewReader.scrollTo` could not reach a card `LazyHStack`
had torn down, and ADR 0054 animated that rebuild. The owner still saw jerks, and a display-link probe inside the
app measured the rebuild's cost. A hypothesis worth testing: the newer `scrollPosition(id:)` addresses a position
of the strip rather than a view, so it might reach a card that no longer exists — which would remove the rebuild,
and with it the hiccup, entirely.

**Measured, in the order it was tried** (far test: walk until the first card leaves the accessibility tree, six
cards):

| Attempt | Result |
| --- | --- |
| `scrollPosition = 0` with focus still on the sixth card | **no scroll at all.** The focus engine keeps a focused card on screen and vetoes the programmatic scroll; frames after Menu were the pre-Menu ones |
| focus on 0 first, then `scrollPosition = 0` | same: the focus write names a card that is not built and is dropped, the scroll is vetoed again |
| release focus, `withAnimation(0.25) { scrollPosition = 0 }`, then write focus | **works.** Cards settle at `[129, 509, 874, 1239, 1604]`, focus at the start frame `(129.99, 221, …)`, panel on that release; card 0 materialises on the way |

**Decision.**

- The strip keeps its identity. `.scrollPosition(id: $scrollPosition, anchor: .leading)` on the `ScrollView`,
  `.scrollTargetLayout()` on the `LazyHStack`, every card addressed by its position; the trailing tile gets a
  constant `Int.max` so a page appending behind it does not recreate it.
- `returnToStart()` releases focus, then scrolls with a single `withAnimation(.easeOut(duration: 0.25))`; the
  duration is a constant and does not follow the distance.
- The focus write happens after the scroll lands and is **repeated for up to three short turns**: a focus state
  that names a card SwiftUI has not committed is dropped, and the scroll's completion can fire one frame before
  the card exists — one run in eight settled on the *second* card without the retry, ten of ten with it. The
  repeat is idempotent.
- Reduce Motion: focus released, position set without animation, same focus write.
- The rebuild, `stripGeneration`, `focusValue(for:)`, `stripOpacity`, the fade and the slide are all gone.

**Consequences.**

- The return is a real scroll at frame rate: the probe saw 111 frames in 2.078 s with `maxGap = 0.095 s` at the
  Menu press itself and 17 ms intervals through the 0.25 s return; the rebuild version had three frames over
  33 ms inside the transition.
- The "0.4 s rebuild" figure from the previous attempt was an aggregate of bad frames, not one stall: the worst
  single gap measured 0.085 s. The gain is not a smaller worst frame but regular motion with no content swap.
- Releasing focus for a quarter of a second is what makes the scroll possible; in the simulator the card kept its
  lift during the scroll and the sidebar did not flash, but a 10.7 fps VFR recording is weak evidence — the
  television is the judge.
- Verified: `HomeRailBackUITests` 4/4 (the far one ten times, across 4K and 1080p simulators), `HomeUITests` 9/9,
  `RailGeometryUITests` 3/3, build, `swiftformat --lint .`, `swiftlint --strict`, `swift test` 148/148.
- Unverified: the television's focus-engine timing; Reduce Motion switched on in the system rather than forced in
  code; the trailing tile during paging.

**Alternatives rejected.** *Rebuild the strip* (0052) — works but swaps content and costs frames. *Slide and fade
the rebuild* (0054) — two layers with different scroll offsets, a one-frame flicker and two focus flashes.
*`ScrollViewReader.scrollTo`* — cannot reach a card that is not built. *Keep focus during the scroll* — measured:
the scroll does not happen at all.

---

## 0056 — The rail returns by scrolling to a landmark while focus waits outside the strip (2026-11-30)

**Context.** ADR 0055 moved the rail with `scrollPosition(id:)` and passed its tests. On the owner's simulator it
returned to the leftmost **visible** card in «Самое актуальное» and did nothing at all in «Обновления в
избранном» and «Ожидается сегодня». Reproduced with real distances (20 presses, and walks in both lower rails)
and instrumented:

- `scrollPosition` reaches only cards the `LazyHStack` still has laid out: from card 16, writing position 12 was
  undone within 30 ms and position 0 never moved the content; from card 2, position 0 worked. That is why the
  six-card test passed by accident and the owner's sixty cards did not.
- Releasing the card's focus is not enough: the engine puts focus back on the nearest visible card ~15 ms later
  (from card 20 it chose card 14), or drops focus in a short rail, and in both cases the strip does not move.
- `withAnimation(...) completion:` fires ~30 ms after the scroll starts — it reports the transaction, not the
  travel — so a focus write there landed mid-flight and stopped the strip halfway.

**Decision.**

- The scroll target is a **landmark**, a 1 pt `Color.clear` with `id = "rail.start"` placed in the strip's
  background, outside the horizontal inset and outside `LazyHStack`. It belongs to the strip, not to the lazy
  stack, so `ScrollViewReader.scrollTo` reaches it from any distance; its offset is the content's own start, and
  the first card settles at the same `x = 129.99` as before.
- Focus is **parked outside the scroll view** for the flight: a 2×2 pt button (`returnFocusAnchor`) that enters
  the tree only while `isReturning` is true, sits beside the strip, is hidden from accessibility and draws
  nothing. With no card focused, the engine has nothing to hold on screen and does not fight the scroll.
- The flight is one `easeOut(0.25)` whatever the distance; the focus write waits for that constant plus one
  frame (40 ms) — the animation's own completion cannot be used for the reason above — and is repeated up to
  three times 32 ms apart, because a focus write that names a card SwiftUI has not committed is dropped.
- Reduce Motion: the same route with `withAnimation(nil)` and no flight wait.
- The first card still carries no Menu handler, so the platform keeps Back at the start of a rail.

**Consequences.**

- Works for every rail, at any distance: `HomeRailBackUITests` now walks 20 cards in «Самое актуальное» and
  exercises «Обновления в избранном», «Ожидается сегодня» and the schedule tile — 8 tests, all green, the far
  one twice.
- The fixed waits are honest but fixed: the scroll duration is a constant by design, so waiting for it is a
  constant too. If the duration ever changes, the wait moves with it — both live next to each other.
- Focus is nowhere in the rail for ~0.3 s. Nothing else claims it in that time, but a viewer pressing the remote
  during the flight would land on the parked button.
- Unverified: the television's focus-engine timing, a 60-card rail, and Reduce Motion switched on in the system.

**Alternatives rejected.** *`scrollPosition(id:)`* (0055) — reaches only laid-out cards, so it fails exactly when
the viewer walked far. *Releasing focus without a holder* — the engine takes focus back in milliseconds.
*Rebuilding the strip* (0052) — works, but swaps the content and costs frames. *Timing the focus write off the
animation's completion* — measured, it fires at 30 ms.

---

## 0057 — The parked focus is a plain focusable view, not a button (2026-12-01)

**Context.** Build `202611301714` returned the rail correctly on the owner's television («анимация возврата —
супер»), but a small white oval appeared for about a second during the flight. It is the focus platter around
``returnFocusAnchor``: the platform draws that around any focused **control**, from the focus engine rather than
from the view's own content, so `.focusEffectDisabled()` — which the build already carried — did not suppress it.
Reproduced in the simulator frame by frame: a ~113×50 pt white pill above the rail, 9708 of 20416 pixels in its
box brighter than 0.55, maximum luminance 1.0.

**Decision.**

- ``returnFocusAnchor`` is `Color.clear` at 1×1 with `.focusable()` and `.focusEffectDisabled()`. A non-control
  view has no platter of its own, so there is nothing to draw; 1 pt is the smallest size that still accepts focus
  (a zero-size view is not a target).
- The mechanism of ADR 0056 is untouched: focus leaves the strip for the flight, the strip scrolls to
  ``railStartLandmark``, focus lands on card 0. Nothing else about the return changed.
- A UI test can photograph the flight only if it lasts long enough: a screen capture costs 0.6–1.7 s, the return
  0.25 s. The app reads `-uiTestingRailReturnScale N` and multiplies its animation, its landing wait and the focus
  retry by `N`; without the argument the factor is 1, so production behaviour is unchanged and the route, anchors
  and writes are the same.

**Consequences.**

- `HomeRailBackUITests+Flight.swift` walks twelve cards, presses Menu and counts near-white pixels in the box where
  the oval sat, writing the frames to `/tmp/anitv-rail-glow-*.png`. With the button the same test fails (9708
  bright pixels, max 1.0); with the focusable view it passes (0 bright pixels, max 0.098 = background), and no
  element reports `hasFocus` during the flight.
- Reduce Motion checked with the system switch actually flipped in the simulator: the instant jump draws no effect
  either and lands on card 0.
- `HomeRailBackUITests` is 9 tests, all green; `HomeUITests` 9/9, `RailGeometryUITests` 3/3, `swift test` 154/154,
  build, `swiftformat --lint .`, `swiftlint --strict`.
- Unverified: how the television's bloom and fade behave (the simulator proves the source and its absence, not the
  hardware), and Select pressed during the flight — it now lands on a non-control and does nothing, where before it
  «pressed» the invisible button.

**Alternatives rejected.** *`.focusEffectDisabled()` on the button* — already in the shipped build, the oval
remained. *`.opacity(0)`, `background(Color.clear)`, a smaller button* — the platter is drawn around the control's
frame, not its content. *Moving the anchor outside the clip or off screen* — works, but a focused view outside the
visible area can drag the parent vertical scroll view on the television; more brittle than removing the effect.
*No anchor at all* — measured in ADR 0056: the engine takes focus back on a card within ~15 ms and the scroll is
vetoed again.

---

## 0058 — The frame rate comes from the item's frames, and the request survives an episode change (2026-12-01)

**Context.** ADR 0050 put `AVDisplayManager.preferredDisplayCriteria` behind a switch and was verified only in the
simulator, which never changes mode. On the owner's Apple TV the screen did not switch once. The television was
reachable on the local network, so the app was installed **directly** (`devicectl`, a `TVOS_APP_DEVELOPMENT` profile
issued through the App Store Connect API, no Xcode account) and the console captured from the process — the true
cause was then measured on a real stream instead of guessed:

- **`AVURLAsset.loadTracks(withMediaType: .video)` returns nothing for an AniLiberty HLS media playlist**, even while
  the picture plays. The old code asked once from `viewDidAppear`, got nothing, and wrote `setCriteria(nil)` — and
  never asked again. That alone explains «ни разу».
- Tracks exist on the **`AVPlayerItem`**, about two seconds after the start. Their video `assetTrack` reports
  `nominalFrameRate = 0` and `minFrameDuration = NaN` (no `FRAME-RATE` in the playlist).
  `AVPlayerItemTrack.currentVideoFrameRate` answers but is an average of playback so far (6.0 → 24.49, ~2 % off).
- The exact source is the **presentation timestamps of the presented frames**: 0.041711 s → **23.974427 fps**,
  matching `docs/api-notes.md`.

**Decision.**

- `DisplayModeDecision` (Kit) states the answer once, away from AVKit: `ask(refreshRate:)`, `withdraw`, `none`, from
  the measured rate, the viewer's switch, whether a request already stands, and whether a new item is still being
  measured.
- `ItemFrameRate` (app) measures from the `AVPlayerItem`: `nominalFrameRate` → `1/minFrameDuration` → a 2.5 s frame
  tap (after waiting up to 2 s for the first frame, which a freshly replaced item needs).
- The request is **kept while a new item is measured**. The first version withdrew it, and the device showed the
  cost: a withdraw, a switch back, and a second request a second later — two black flashes for one episode change.
- The request is published on the window change (`PlayerWindowProbe`, `didMoveToWindow`), on `timeControlStatus ==
  .playing`, re-read 0.8 s later and rewritten if lost (at most twice), and withdrawn when the player leaves the
  screen or the app goes to the background. `appliesPreferredDisplayCriteriaAutomatically` is asserted off again.

**Consequences.**

- **Verified on the owner's Apple TV**, three runs, one switch per session:

  ```
  Video track: rate=23.974428 source=presentation formats=1
  Asked for 23.976000 Hz (measured at attempt 3): held=true enabled=true switching=false
  Display mode switch started
  Display mode switch ended
  Actual state: held=true asked=23.976 Hz enabled=true switching=false screen=1920x1080
  ```

  `enabled=true` is the television accepting the request; a quality change inside the session logs only
  `Following a new item` and `Video track:` — no second switch, no black flash.
- An Apple TV is now a normal verification target: the app is installed and its `Logger` read without TestFlight.
  The recipe lives in `docs/RELEASE.md`.
- `swift test` 154/154, both builds, `swiftformat --lint .`, `swiftlint --strict`, `SettingsUITests` 4/4,
  `PlayerSkipUITests` 3/3.
- Unverified: the withdraw paths on the television (leaving the player, leaving the app) — the code is in three
  places, the runs never exercised them; a TestFlight build behaves the same way as the direct one.

**Alternatives rejected.** *Keep reading the asset* — it has no tracks for this playlist. *`currentVideoFrameRate`* —
an average with 2 % error, too coarse to snap to a broadcast family. *Withdraw while measuring* — measured as two
black flashes per episode change. *Query the stream's `FRAME-RATE`* — the playlist does not carry it.

---

## 0059 — The frame tap is rationed, and a display write waits for a clear road (2026-12-01)

**Context.** ADR 0058 worked on the owner's Apple TV — but **the box restarted on every episode change and
sometimes on a quality change** while he was switching episodes. That is a regression of the new code: build
`202611301714` carried the old AFR layer, which never measured, and never restarted. The television went off the
network before a panic report could be pulled (`devicectl … systemCrashLogs` → `CoreDeviceError 4016`, and no
synced `.ips` on the Mac), so the cause below is code, not a crash log. The audit found the shape such a restart
usually has:

- `DisplayMode.apply(item:)` started a measurement for **every** new item, so every episode change and every quality
  change opened a frame tap. With no session cache, `ItemFrameRate` could tap once per retry — up to 24 taps on one
  item, and the device's own log showed the third attempt succeeding, i.e. three attach/remove pairs in 750 ms.
- `AVPlayerItemVideoOutput` was added without checking that the item was still `player.currentItem`, and
  `remove` ran in a `defer` that could fire **after** `replaceCurrentItem` had detached the item — removing a tap
  from a detached item is exactly what the API forbids.
- Nothing stopped a criteria write landing inside a replacement: KVO on `currentItem` is delivered *after* the
  replacement, so the whole write path had no "before" point at all.
- The viewer's switch did not gate the pipeline: with «Согласовывать частоту кадров» off the app still read the
  track and still tapped the frames, so there was no safe mode and no way to isolate the cause.

**Decision.**

- **One tap, reserved.** `FrameRateSession` (Kit) keeps the rates measured in this playback session by
  **release + quality** — episodes of one release at one quality share a rate, so a typical episode change never
  reaches a tap at all — and hands out a single tap only while the switch is on and the item is the player's
  current one.
- **The tap comes off before the replacement.** `DisplaySafePlayer` is an `AVPlayer` that reports
  `replaceCurrentItem(with:)` synchronously, before calling `super`; `FrameRateReader.stop()` removes the tap there
  and nowhere later. A main-thread hop is made, never a drop.
- **Writes wait for a clear road.** `DisplayWriteBlock` (`.replacingItem`, `.switchingMode`) is an `OptionSet` fed
  into `DisplayModeDecision`, which answers `.none` while any bit is set: the question is **deferred, not lost**, and
  asked once when the block clears. `DisplayWriter` is the only writer: it never rewrites the same request, never
  writes during an in-flight switch, reads the manager back and rewrites at most twice.
- **The switch is a safe mode.** With it off, `apply` returns before reading anything, no tap is reserved (two
  independent refusals), and a standing request is withdrawn once.

**Consequences.**

- `swift test` 163/163 (8 new tests in `FrameRateSessionTests`: cache by release+quality, another quality or
  release, a URL without that shape, query strings, switch off → no reservation, one tap at a time, replaced item →
  tap given back and writes blocked; plus `blockedBy` in `DisplayModeDecisionTests`).
- `SettingsUITests` 4/4, `PlayerEpisodeNavigationUITests` 4/4 — the latter drives `replaceCurrentItem` itself
  (next/previous, autoplay, end of episode) — and `PlayerSkipUITests` 3/3 with 1 skip, on the simulator.
- **Unverified on hardware:** the box is off the network, so no run on the television was made; the AFR behaviour and
  the absence of restarts are reasoned from the code and from the untouched publish path, not measured. What settles
  it: switch **on**, two episodes — expect `Item is being replaced: the frame tap is off` → `Tapping the presented
  frames: tap 1 of 2` → `Measured … from presentation` → `Display mode switch started/ended`, and on the **second**
  episode `Measured … from session cache` with no `Asked for`; then switch **off**, two episodes — only
  `Frame-rate matching is off`, no `Tapping`, no `Asked for`, no restart. Restarts with the switch off mean the tap
  was never the cause and the `replaceCurrentItem` path is next; restarts with it on but no `Tapping` line before
  the reboot mean the same.

**Alternatives rejected.** *Keep measuring every item and only fix the removal timing* — leaves a tap and a mode
switch landing together on each episode change, which is the reported trigger. *Drop the tap entirely and use
`AVPlayerItemTrack.currentVideoFrameRate`* — an average with ~2 % error, too coarse to snap to 23.976 (ADR 0058).
*Silence writes for the whole session* — one episode change would then never switch at all.

---

## 0060 — The release page: episodes in a glass panel, and three blocks from data that was already there (2026-12-01)

**Context.** The owner asked for four changes on the release screen: drop the episode list from the page, show who
worked on the release, show the other parts of its franchise, show how many users put it in their collections, and
put the episodes of «Смотреть» into a Liquid Glass panel on the right instead of a full-screen picker. His decision
on the cards: keep the card the page already draws (578.67 pt on the 1920 pt canvas), which makes the panel a single
column about a third of the screen wide.

**What the API already had** (verified by hand 2026-12-01, recorded in `docs/api-notes.md`): `members` come inside
the release payload, with `role.description`, `nickname` and an avatar for the minority of people who have a linked
user; the six `added_in_*` counters come with it too, so neither block costs a request. Related releases need two:
`/anime/franchises/release/{id}` (often `[]` — the release belongs to no franchise) and then
`/anime/franchises/{id}`, which answers `franchise_releases[]` with full releases in `sort_order`.

**Decision.**

- **The panel is a transparent `fullScreenCover`.** Focus cannot be held inside an overlay: measured, Left from a
  card walks straight into the sidebar `TabView` past any `onMoveCommand`. A presented view controller is the only
  focus boundary tvOS offers, and `presentationBackground(.clear)` keeps the page visible under the scrim. The card
  keeps its size (580 pt in the test against 578.67 in the grid); the panel is 640 pt with 30 pt insets, 36 pt of
  lift room above and below the column so the platform's focus lift is never clipped.
- Focus starts on the episode «Продолжить» would play (`pickerInitialEpisodeID`, unchanged logic), Menu closes and
  returns focus to «Смотреть» in two writes (50 ms and 400 ms), because the engine drops a write made in the same
  turn as the dismissal. Choosing an episode stores the request and starts playback in the cover's `onDismiss`, so
  the player never races the slide.
- **The page below the synopsis is `ReleaseExtraSections`**: staff → related → collections, each hidden when it has
  no data. Staff cards are focusable non-buttons (nothing to open) in a five-column grid; the related rail is a
  poster rail with an accent ring, «Вы здесь» and the aggregate line; the collections block is six counters.
- The old `EpisodeSection` and `EpisodePickerScreen` are deleted; `EpisodeGrid` gained a `columns` parameter.

**Consequences.**

- `swift test` 174/174 (12 new: members with and without an avatar, Cyrillic initial, the five counters, an empty
  franchise, a full franchise with sorting and fallbacks); `DetailEpisodePanelUITests` 4, `DetailFocusUITests` 2,
  `DetailResumeUITests`, `DetailLayoutUITests`, `DetailAndPlayerUITests`, `DetailSectionsUITests` — green.
- `DetailFocusUITests` had to change: it asserted that nothing sits below the synopsis, which is no longer true. It
  now asserts that Down reaches one of the new blocks and that `detail.episodeCard` never exists on the page.
- `DetailResumeUITests` measures the transport bar's own playhead (≥ 25 s) instead of sleeping 20 s: on a stalled
  simulator pipeline the old sleep produced **no** saved position at all, and the test failed for a reason that had
  nothing to do with the app.
- Found while testing, not fixed: `PlayerModel.saveProgress` fires and forgets, and the detail screen refreshes the
  resume position once, so closing the player just after the 15 s threshold can show «Смотреть» instead of
  «Продолжить» until the screen is reopened (log: saved at 20.33 s, screen read 16.61 s, next read saw 20.33 s).
- Found while testing, outside this work: on «Поиск» focus never leaves the text field, so results are unreachable
  from the remote (todo).
- Unverified: the raise of a poster scale of 130 % on the related rail (it uses a fixed 220 pt), VoiceOver order in
  the panel, and the television.

**Alternatives rejected.** *An overlay with `focusSection()`* — focus walks out through the sidebar. *Two or three
columns in the panel* — would need smaller cards, which the owner ruled out. *A `NavigationStack` push for related
releases through the host* — the hosts (`HomeView`, `CatalogView`, `ScheduleView`, `ProfileView`) already own a
`NavigationStack`, and `.navigationDestination(item:)` on the screen itself needs no plumbing through them.

---

## 0061 — The player finishes its last write before it dismisses (2026-12-01)

**Context.** Found while testing the release page (ADR 0060): `PlayerModel.saveProgress` wrote fire-and-forget, and
the release screen reads the resume position **once**, when the player's cover is gone. So leaving the player just
after the 15 s resume threshold could lose the position entirely — the screen read the previous periodic save, which
was still under the threshold, and «Продолжить» stayed hidden until the screen was reopened. Measured:

```
Saved progress at 20.33s            ← logged before the write happened
progress refresh: resumable=16.61s  ← the screen read the older periodic save
progress refresh: resumable=20.33s  ← the next read saw it
```

**Decision.**

- `PlayerModel.stop()` is `async` and **awaits** the final `writeProgress` before tearing the player down; a second
  call is a no-op. Periodic saves during playback stay fire-and-forget, as they should.
- `PlayerScreen` gains `leave()`: `await model?.stop()` and only then `dismiss()`. Both the Menu command and the
  close button on the error overlay go through it; `onDisappear` remains as a best-effort path for dismissals the
  screen did not start.
- Nothing about the storage format or `PlaybackProgressStoring` changed, and the write itself caches nothing: if it
  fails, the store keeps the previous position and the screen shows exactly that.

**Consequences.**

- `DetailResumeUITests` now leaves the player at **16 s** — just past the threshold, where the last periodic save is
  usually not yet «resumable» — and requires «Продолжить» on the same, not reloaded screen. Against the old code it
  fails (`playhead reached 18s` → no «Продолжить»); two runs green with the fix (`17s` → offered without relaunching
  → resumed at `19s`).
- `PlayerEpisodeNavigationUITests` 4/4 and `PlayerSkipUITests` 3/3 (+1 skip) still pass — the episode-switch and
  autoplay paths share `stop()`.
- Unverified: a dismissal the screen did not start (system, app going away) can only be best-effort — the last
  second may still be lost if the app is killed, which is accepted because the screen then shows only what the store
  really holds. A failed store write is reasoned from code, not reproduced in a test.

**Alternatives rejected.** *Sleep before dismissing* — a guess at how long a write takes. *Read the progress
repeatedly on the detail screen* — hides the loss instead of preventing it, and reopens the door to the two-flash
behaviour the display work already had to fix.

---

## 0062 — The episode panel takes the space the screen gives it (2026-12-01)

**Context.** The owner looked at the panel in the simulator (ADR 0060) and asked for six things: drop its «Серии /
9 серий» heading, halve the distance to the screen edges («мы теряем полезное пространство»), keep the corners of
the focused card, stop the watched bar from running through the episode number, make the episode title bigger, and
make the cards themselves a little smaller.

Measured on the 1920 × 1080 canvas: the panel sat 92 pt from the top and bottom and 114 pt from the trailing edge —
the tvOS safe area (60 / 80) plus the panel's own 32 pt — 640 × 896, with 578.67 pt cards, two of them visible. The
focus lift of the platform's `.hoverEffect(.lift)` grows a card by about 7.7 % and takes a **snapshot that ignores
`clipShape`**, so a focused card lost its rounding and its accent ring stayed behind at the resting size, looking
inset. The watched bar sat 10–16 pt from the bottom while the text block ended exactly 16 pt from it, so the ordinal
line was drawn under the bar.

**Decision.**

- **The panel ignores the safe area and keeps 28 pt to the frame** (`outerInset`), so the glass nearly touches the
  bezel while the content stays clear of it (28 + 30 pt of inset). 600 × 1024.
- **Card 500 pt** (16:9 → 281.25) instead of 578.67, one column; the list keeps **20 pt of side room** (`listInset`)
  on top of the panel's 30 pt padding. That room is not decoration: the lift needs 500 × 0.0385 ≈ 19.25 pt per side,
  and a card as wide as the list's content was clipped at the list's leading edge — measured, the left corners came
  out square while the right ones were rounded, and the ring's left segment vanished.
- **Corners come back through `.contentShape(.hoverEffect, cardShape)`** with the same rounded rectangle as the clip:
  the system takes that as the shape of the effect. No custom scale was needed, so ADR 0042 stands.
- **The «Продолжить» ring and the Reduce Motion ring moved inside the lifted subtree**, so they rise with the card and
  sit on its edge. The watched bar, the length pill and the grey-out stay outside it.
- **The heading is gone** — the page already says «Серии: 9 из 13». The panel now opens straight into the list.
- **Type:** episode title 23 pt semibold (`episodeTitle`), «N эпизод» 17 (`episodeMeta`), length pill 16
  (`episodePill`). The text block ends 26 pt from the bottom, above the bar's 10–16 pt band.

**Consequences.**

- Rendered geometry, measured by the test: `panel=600x1024 at x=1292 y=28`, resting card `500 × 281.5`, focused
  `540 × 304`, list `x=1322` — the focused card's left edge now coincides with the list's, so nothing is cut.
- `DetailEpisodePanelUITests` asserts the new numbers and that `detail.episodePanel.count` does **not** exist;
  `DetailLayoutUITests`, `DetailAndPlayerUITests`, `DetailResumeUITests` and `ReadmeShotsUITests` are green, and the
  README shot of the panel was taken again.
- Unverified: the television — 28 pt to the bezel may meet overscan on a set that crops, and the Reduce Motion ring
  was not captured (the setting cannot be switched from a UI test in the simulator).
- The lift slack equals the measured growth (20 pt for 20 pt): if the platform ever grows a card more, `listInset`
  has to rise with it.

---

## 0063 — The panel is a window, and the page's grids leave room for the lift (2026-12-01)

**Context.** Second round of notes from the owner, on frames he took in the simulator (ADR 0062):

- scrolled episodes were painted **outside** the panel, above its glass edge;
- he wants **3.5 cards** visible in the panel's height, the episode title and number a little bigger, both the title
  and the length pill clear of the progress bar, and no «Select — смотреть, Menu — закрыть» line at the bottom;
- a faint shadow under a focused card, which he asked to remove;
- «Работа над релизом» and «Коллекции» overlap horizontally when one of their cards takes focus;
- «Связанные релизы»: bigger cards, wider gap, captions in one block under the rail like «Главная», «Вы здесь» on
  the right of the card, and the whole section below «Коллекции».

**Measured, not guessed.** A tvOS `ScrollView` does **not** clip what it scrolls: the cards escaped the list's frame
and the panel had no clip of its own, so they were drawn over the page. The lift grows a grid card by ~12 pt a side,
so the 20 pt gap of the staff grid was smaller than two growths (24 pt) and neighbours had to overlap.

**Decision.**

- **The panel content is clipped to its own rounded rectangle** (`clipShape` before `glassEffect`). The list still
  keeps 20 pt of side room and 24 pt of lift room, so the focused card's ring stays closed inside the clip.
- **Card 440 × 247.5, panel 540 × 1024**: 964 pt of content, 48 pt of lift room and a 267.5 pt step give 3.5 rows.
- **Type 25 / 19 / 18** (title / ordinal / pill) and the text block **34 pt** from the bottom. The pill moved from 14
  to **24 pt**: at 14 it sat inside the watched bar's own 10–16 pt band — the bar and the pill overlapped by design.
- **The hint line is gone**, with its string in the catalogue.
- **Grid gaps follow the lift**: 36 pt for staff (both axes) and 32 pt for the collection tiles; a UI test now asserts
  that the focused frame does not intersect its neighbours instead of trusting the look.
- **Related releases read like a rail on «Главная»**: 300 pt posters, `railSpacing` 48, no per-card captions, one
  inert 40 / 30 pt panel under the rail fed by the franchise's own `Release` (no request per focused card), the
  «Вы здесь» capsule at the top-trailing corner, and the section moved below «Коллекции» — the only block that costs
  a request now closes the page.

**Consequences.**

- `DetailEpisodePanelUITests` 6/6, including a pixel test for the clip: two frames, before scrolling and mid-list,
  differ by **0.00** in the band above the glass while the list inside moved by **68.8** — the check sees motion and
  proves the clip. `DetailSectionSpacingUITests` prints measured frames: staff focused card ends at 466.5 with the
  neighbour at 482.5 (16 pt), a collection tile at 689.5 against 701.5 (12 pt). `DetailSectionsUITests`,
  `DetailFocusUITests`, `DetailLayoutUITests`, `DetailAndPlayerUITests`, `DetailResumeUITests` and `ReadmeShotsUITests`
  are green; README shots re-taken.
- **The shadow does not exist in the build**: the same card focused and at rest, compared row by row under its bottom
  edge, is identical to the pixel (delta 0.00 at 620/640/650 pt). What reads as a shadow is the card's edge against
  the glass plus the lift itself; a real shadow would mean replacing the platform effect with our own (ADR 0042).
- Unverified: the television and overscan (28 pt to the bezel), the Reduce Motion ring (the setting cannot be
  switched from a UI test), and the info panel following the rail's focus — it is `accessibilityHidden` like the one on
  «Главная», so it was checked by eye, not by a test.
- The «Серии: N» piece is `episodes_total`, the announced count: the franchise response carries no published episode
  list, and the owner ruled out a request per card.

---

## 0064 — Room for the lift in the related rail, and air between the episodes (2026-12-01)

**Context.** Two notes from the owner on the frame after 0063: the focused card of «Связанные релизы» had its
bottom corners cut by the block below, and the episodes in the panel sat too close to each other.

**Decision.**

- The related rail keeps **22 pt** above and below its posters, not 20 / 8. Measured on the accessibility frame, a
  300 × 450 poster grows by 20 pt a side under the lift, so the old 8 pt below the rail cut the card's bottom
  corners. The panel under the rail lost its own 10 pt of top padding, so the caption title did not travel down with
  the room the lift needs.
- `EpisodeGrid` spacing **20 → 26 pt**: the step is 273.5, and 3.6 cards still fit the panel's height.

**Consequences.**

- `DetailSectionsUITests` asserts the focused card's frame lies **inside** the rail's frame (`minY ≥ rail.minY`,
  `maxY ≤ rail.maxY`) before and after walking the rail: `rail=(0, 332, 1920, 494)`, `card=(130.5, 334, 343, 490)` —
  2 pt of clearance on each side.
- `DetailEpisodePanelUITests` measures the rhythm: `steps=[273.5 × 6]`, `visible=4`, the fourth at 60 %.
- The clearance is 2 pt: if the platform ever grows a card more, both rail paddings have to rise together.
- Unverified, unchanged from 0063: the television and overscan, and Reduce Motion.

---

## 0065 — The player's «Сведения» describe the release, and a second tab names who made it (2026-12-01)

**Context.** The owner asked for two things in the player: the system's «Сведения» sheet to be filled instead of
showing «ITEM / 1080p · HLS», and a tab about the people who worked on the release, «как актёры в приложении Apple
TV». He also confirmed the sheet opens with plain presses on the remote, which makes it testable.

**What the sheet actually draws** (probed on tvOS 27.2 with unique values, recorded in `docs/api-notes.md`): the
heading is `iTunesMetadataTrackSubTitle`, the body is `commonIdentifierDescription`, the metadata line takes
`quickTimeMetadataGenre`, `commonIdentifierCreationDate` and `iTunesMetadataContentRating` in that order, and the
system appends the asset's duration and the HD badge. `commonIdentifierTitle` is **not** drawn in the sheet (it is
the transport strip's title), **artwork is accepted and never painted**, and a dozen other identifiers are swallowed
silently — including the release date, so the year travels inside the creation-date slot and the episode count has
no slot at all.

**Decision.**

- **`PlaybackInfo`** in the Kit: a compact copy of the release facts (synopsis, poster, year, genres, rating,
  episode count, credits), built by the detail screen it already has, carried by `PlaybackRequest.info`. A host with
  no release passes `nil` and the sheet keeps its old shape.
- Metadata: subtitle «N эпизод · название эпизода», description = the release synopsis, plus the genre / year /
  rating slots. No artwork request: the sheet does not paint it.
- **The crew tab** is `AVPlayerViewController.customInfoViewControllers` (tvOS 15+), a `UIHostingController` whose
  `title` names the tab — «Работа над релизом», the same name the page's block carries. Rows are
  «avatar or letter · nickname · role», sized by `preferredContentSize` (capped at 560 pt) and rebuilt only when
  the credits change, so switching episodes does not disturb the strip.
- Two AVKit behaviours cost a round and are written down: a list handed over **before** the info menu is built is
  dropped (so the tabs are re-applied on the same ticks as the transport menu), and the tab's label comes from the
  string catalogue (a missing entry shows the raw key).
- Avatars load through the Kit's `ImageCache`, the same actor as the posters, and the member's letter stands in
  until the bytes arrive — no `AsyncImage`, no second networking path, one `User-Agent`.

**Consequences.**

- `PlayerInfoUITests` finds a release that credits somebody, opens the sheet with presses, and asserts what the
  accessibility tree actually carries: the strip's title and «N эпизод» line, the existence of both tabs, and the
  first three nicknames inside the app's own tab.
- The sheet's heading, description and metadata line are **not in the accessibility tree** (only the strip is), so
  those are proven by frame (`/tmp/player-info-details.png`) — stated as such rather than claimed as tested.
- 177 Kit tests (three new: a full release, credits with roles and avatars, a release without credits);
  `PlayerEpisodeNavigationUITests` 4/4, `PlayerSkipUITests` 3 (+1 skip), `DetailResumeUITests` green.
- Unverified: the television (row size and network priority on the device) and Reduce Motion.
- Deliberate trade-off the owner can reverse in one line: the sheet's heading is the episode, not the release, so
  the release title lives only in the transport strip.


---

## 0066 — The frame rate comes from the stream's PES timestamps, and nothing touches the video pipeline (2026-12-02)

**Context.** The owner's Apple TV restarted on quality changes and episode changes (build `202612011556`, commit
`58f5b3f`, which already carried the rationing of ADR 0059). Five `panic-full` logs were still on the device and
all five are the same fault:

```
panic: PMGR CLLT Escalated
  SSW name:PMGR
  @AppleSoCErrorHandlerT8150.cpp:3059
```

`bug_type 210`, `com.apple.driver.AppleT8150` in the backtrace, the panicked thread is a kernel `thread call` of
the SoC error handler, and there is **no userspace frame** in any log — no `AVFoundation`, no `VideoToolbox`, no
AniTV process stack. AniTV was alive 41–182 s in every case, so the escalation happens during playback but it is
not a crash of the app. `ResetCounter` shows `rst wdog,reset_in_1`: the box resets by watchdog after the panic.
The same signature appears on other Apple silicon, which makes it a platform-class fault that our code can only
trigger, not cause.

The isolating runs on the owner's box:

| Build | Criteria writes | Frame tap | Result |
| --- | --- | --- | --- |
| `202612011556` | on | on | restarts on 480→1080 and on an episode change (green lower half of the picture) |
| switch off in «Настройки» | — | — | 1080→480→1080, an episode change and a whole episode: clean |
| D1 | **off** | on | restart again (`PMGR CLLT Escalated`), journal shows nothing from the app for the 54 s before it |
| D2 | on | **off** | clean; proved the tap is the trigger and the write is not |
| D3 | on | off, rate from `currentVideoFrameRate` | clean but no request: that average ramps 0 → 25 and jitters ±2.5 %, so no four samples ever agree within 0.35 % |
| D5 | on | off, rate from PES DTS | clean, one switch per session, picture steady |

**Decision.**

- **`AVPlayerItemVideoOutput` is not used at all.** The tap — one attach and remove at the start was enough — is
  what escalated the PMGR fault. `FrameTap.swift`, `ItemFrameRate.swift` and the `FrameRateSession` reservation
  are deleted; `AVPlayerItemVideoOutput` has no occurrence in the sources.
- **The rate comes from the stream itself.** `PESFrameRate` (Kit) parses 188-byte TS packets, finds video PES
  headers (`stream_id 0xE0…0xEF`), takes PTS/DTS at 90 kHz, uses the median step after dropping double-frame
  jumps and outliers, and normalises through `FrameRateMatching`. `PESRateProbe` (app) is the only network side:
  one request per `host + release + quality`, read as a byte stream and abandoned after ten intervals or 300 KB,
  five-second budget, our `User-Agent`, cached in memory.
- **One request per playback session.** `DisplayMode.rateLocked` is set after the write and makes an item
  replacement neither re-measure nor re-ask; the request is withdrawn when the player leaves the screen and when
  the viewer's switch goes off, and restored **at most once per session** if the screen dropped it.
- The segment URL is derived from the playlist (`…/{hash}.m3u8` → `…/{hash}_00000.ts`), which saves a second
  request; a stream of another shape simply yields no rate and the screen is left alone.

**Why not the obvious alternatives.** *Keep the tap* — it is the trigger of the panic. *`currentVideoFrameRate`* —
measured on the box: it ramps from 0 to 25 and jitters ±2.5 %, which cannot separate 23.976 from 25. *SPS VUI
timing* — verified absent: `timing_info_present_flag = 0` in every SPS of 1080p, 720p and 480p segments, and the
media playlist has no `EXT-X-FRAME-RATE`. *Hard-code 23.976* — true for the catalogue today and dishonest for the
day a 25 fps stream appears; the PES read costs 300 KB once per quality.

**Consequences.**

- Verified on the owner's television (2026-12-02): `pes rate=23.976 steps=12 took=969 ms from
  cache.libria.fun/1080p`, one `Asked for 23.976 Hz`, seven item replacements (480 ↔ 1080, episode 2 and back)
  **without a second switch or a black frame**, `Request withdrawn` on leaving the player, and no restarts.
- The switch lands about a second after playback starts — the price of reading the stream instead of the picture,
  and the owner sees only a short flash at the beginning.
- `swift test` 174 (five new `PESFrameRateTests`, fixture: the first 100 KB of a real 480p segment); simulator
  build, `swiftformat --lint .` (0/200) and `swiftlint --strict` (0) clean.
- Unverified: leaving the app altogether while a request stands (the code path exists, the run did not cover it),
  Reduce Motion, and a stream from another host.


---

## 0067 — The crew tab is a rail like the TV app's cast row; the info sheet still cannot show a picture (2026-12-02)

**Context.** The owner compared the player's info panel with the Apple TV app's: tabs «Сведения» / «В кадре» /
«Продолжить просмотр» above a card that sits at the bottom of the screen, with a still, a title, a metadata line
and chips. Ours had a vertical column of credits, which made the whole sheet drift into the middle of the screen,
and no picture. His instruction was explicit: follow the reference, do not invent.

**Decision.**

- **«Работа над релизом» is a horizontal rail**, the shape of «В кадре»: 200 pt cards on glass, a 168 pt face per
  card (through `ImageCache`, the member's letter until the bytes arrive), the nickname at 22 pt and the role at
  17 pt in two lines. The rail takes focus — Down from the tab strip lands on the first card, Right scrolls — with
  the platform lift of the poster cards plus a white ring. The system's own white focus platter is replaced,
  because with it the card became a white rectangle and the face disappeared.
- **The sheet now sits at the bottom.** The tab's height is `168 + 16 + 62 + 2·20 ≈ 286 pt`; the tall column was
  what pushed the whole panel up, so no layout hack is involved.
- **No picture in the system sheet.** The earlier conclusion was re-tested properly rather than trusted: an
  `AVMutableMetadataItem` with `.commonIdentifierArtwork`, `value` as `Data`, `dataType` JPEG (PNG by signature),
  no language and no timecode, loaded through `ImageCache` before the player was created and applied before
  `play()`. The sheet still paints nothing and its layout stays intact. The code was removed again, and
  `docs/api-notes.md` now records the experiment instead of a guess.

**Consequences.**

- `PlayerInfoUITests` asserts the rail: at least two `player.staffCard` cards, a nickname from the page, focus
  after Down and a different card after Right. Green in 52 s. `PlayerEpisodeNavigationUITests` 4/4,
  `PlayerSkipUITests` 3 with 1 skip.
- The system sheet's own text stays outside the accessibility tree, so its description and metadata line are
  proven by frame (`/tmp/player-info-details.png`) — and the picture's absence is proven the same way.
- `swift test` 174, simulator build, `swiftformat --lint .` 0/200, `swiftlint --strict` 0.
- Unverified: the television (card size and role legibility at ten feet, overscan) and Reduce Motion — the lift is
  not suppressed there, and the static ring may be the better answer once it is seen.


---

## 0068 — The custom info panel was built, seen and rejected; the system sheet stays (2026-12-02)

**Context.** The owner compared the player's panel with the Apple TV app's, which shows a 16:9 still, a title, chips
and actions in a card at the bottom. The system sheet cannot paint artwork (ADR 0067, four separate attempts with
frames), so the only way to that look was a panel of our own.

**What was built.** The research first answered the API question: `AVPlayerViewController.playbackControlsIncludeInfoViews`
(tvOS 11+) with `showsPlaybackControls = true` removes the built-in «Сведения / Субтитры / Аудио» panels while the
transport, scrubbing, quality menu and audio menu stay, and `customOverlayViewController` (tvOS 13+) is the
sanctioned place for a panel of one's own — its chip remains in the transport even with info views off (the
accessibility label is «Показать дополнительные параметры»). On top of that a `PlayerInfoPanel` was written: a tab
strip «Сведения» / «Работа над релизом», a 16:9 still from `Episode.previewURL`, the episode title, the synopsis
with «ЕЩЕ», a metadata line with chips (`HD`, year, the API's age rating, the score) and the actions «С начала» and
«Продолжить с 1:36», with the crew rail reused inside the second tab. It worked: frames at 02:25:34 and 02:25:39,
Menu closed it and the transport took the remote again, quality and audio menus untouched.

**Decision.** The owner looked at it and rejected it — «фигня, возвращай системную панель, обойдёмся без
картинки». The panel build is **reverted in full** (working tree back to `3d72170`, the file deleted, the project
regenerated), and the player keeps the system sheet with its two tabs and the crew rail from ADR 0067.

**Consequences.**

- No picture in the player's info panel, by decision, not by defect: the system sheet has no slot for one, and a
  panel of our own is not wanted.
- The knowledge is kept so nobody repeats the work blind: `playbackControlsIncludeInfoViews`, the behaviour of
  `customOverlayViewController` and its chip, and the four failed artwork routes are in `docs/api-notes.md`.
- `swift test` 174 and the simulator build are green on `3d72170`; `xcodegen generate` is required after removing
  a file, otherwise the generated project still lists it as an input.


---

## 0069 — The crew cards take their numbers from a photograph of the TV app (2026-12-02)

**Context.** Two earlier attempts at the «Работа над релизом» rail were rejected by the owner: dark opaque tiles
with an oversized letter, then glass plaques 260×368 with a 210 square portrait. Both were guesses at the TV app's
shape. The owner then sent a photograph of the real panel — tabs «Сведения | В кадре | Продолжить просмотр» and one
credit card under them — with the note «сильно скруглённые углы карточки, а фото вписано в круг».

**Decision.** The card copies the photograph: plaque **270×260** with a **36** corner, a **round 150** portrait
inset by 28 from the top, the nickname at **24 semibold** over two centred lines and the role at **18** in white at
72 %, light glass behind them and the platform's lift for focus, no ring. The rail keeps no glass strip of its own:
in the photograph the card floats on the video, and a full-width backing also cut the last card at its edge. A
member without an avatar gets the same circle filled with white at 18 % and a hairline ring, with the letter at
54 pt, so the placeholder reads as an avatar rather than as a hole.

**Consequences.**

- The rail's pane is 308 pt (260 + 2×24), and the panel's height is counted from it, so the sheet sits at
  **594 pt on both tabs** — `PlayerInfoUITests` asserts the two edges are equal within 1 pt. The 416 pt pane of the
  earlier attempt is what used to push the sheet upwards when the crew tab opened.
- The first card starts at the panel's inset, lining up with the «Сведения» tab, as in the photograph.
- Only 2 of 11 credits on release 9723 have an avatar (`docs/api-notes.md`), so most circles are letter
  placeholders — a limit of the data, not of the layout.
- Verified in the simulator by frames and by the UI test (six cards, each fully inside 1920×1080, focus and a
  scroll to the right); 174 Kit tests, build, `swiftformat` and `swiftlint --strict` are green. Not verified: the
  television (overscan, glass density) and Reduce Motion, where the lift does not grow the card.


---

## 0070 — The crew cards shrink to the info card, and the focus effect becomes ours (2026-12-02)

**Context.** With the 270×260 plaques of ADR 0069 the owner saw two defects on the television: the focused card
showed **two contours**, and the panel was taller than it had to be. The first was the platform's focus platter — a
grey rounded rectangle with its own smaller radius painted over the card's own 36 — and the second was the rail's
308 pt pane, which is taller than the «Сведения» card's 229 pt: AVKit sizes the sheet by its tallest tab, so the
rail was pushing the whole panel upwards and the info card sat higher than its content needed.

**Decision.** The card is **240×222** with a **31** corner, a **138** round portrait and the fields scaled with it
(nickname 22, role 16, letter 46), and the rail's pane **equals the card** — no vertical padding at all. 222 is
below the info card's 229, so the crew tab can no longer be the tallest one. The platform focus effect is off
(`focusEffectDisabled()`) and the card carries its own: a white 16 % backdrop and `scaleEffect(1.05)` with
`DesignTokens.Motion.focus`, the same recipe the home posters use, so there is exactly one contour.

**Consequences.**

- The tab strip moved from 594 to **670** with the sheet, which is the visible proof that the panel is now sized
  by the info tab and not by the rail.
- `PlayerInfoUITests` no longer compares the sheet's edges — that assertion passes at any shared height and proved
  nothing. It measures the info card (`AVInfoPanelDescriptionView`, 229) and the rail's cards (222) and asserts
  `rail ≤ info + 1`, plus every card inside the screen, the focus and a scroll to the right.
- Verified in the simulator by frames: one contour on the focused card, the rail's bottom edge level with the info
  card's; 174 Kit tests, build, `swiftformat` and `swiftlint --strict` green. Still not verified: the television
  (overscan, the 1.05 growth at ten feet) and Reduce Motion, where the growth is a plain animation we do not
  switch off.


---

## 0071 — «Медиатека» is built on the local history and the account's own lists (2026-12-02)

**Context.** The owner asked for a library section with «Продолжить просмотр», «Избранное» and a rail per
collection, formatted 1:1 like «Главная». The service publishes everything but the history: `favorites/releases`
and `collections/releases?type_of_collection=` both answer `{data: [Release + genres + episodes], meta}` pages
(verified against the public OpenAPI document). `/views/history`, however, is empty for this app — the player
writes progress into `UserDefaults` only and never posts `views/timecodes`, so a server-side history would show
nothing until the sync exists.

**Decision.** «Продолжить просмотр» comes from `PlaybackProgressStore`, not from the service, and therefore works
signed out — as the owner put it, the same behaviour as the Android TV client. `PlaybackProgress` gained three
optional fields (`releaseTitle`, `posterURL`, `episodeOrdinal`) so a stored record describes itself; a record from
an older build decodes with `nil` and still gets its bar. The screen is `HomeRail` verbatim — same posters, one
caption panel under the row, the viewer's poster scale, the same `ReleaseRoute` — with one additive parameter
(`progress: [Int: Double]`) that draws a thin bar on the cards of the history rail and changes nothing on the
other rails. Favourites and the five collections page like «Самое актуальное» (focus within five cards of the
end fetches the next page); an empty collection rail is not drawn at all; an account with nothing shows one
«Медиатека пуста» state; a failed rail keeps its error to itself. Section order and titles: «Смотрю», «В планах»,
«Просмотрено», «Отложено», «Брошено».

**Consequences.**

- `AniLibertyKit` gained `collectionReleases(_:token:page:limit:)` (favourites already existed) and
  `recentProgress` / `recentResumableProgress` on the store, which read the domain's snapshot once instead of per
  key; the resumable filter runs before the limit, so a title watched to the end does not empty the rail.
- The player now writes the title, the poster and the episode ordinal with the position, which is what lets a
  history card be drawn without a request per title; a record written before this change resolves its release by
  alias instead (at most four requests at a time, twelve aliases cached).
- Fixtures for the two account endpoints are synthesised from the schema — no authenticated response has been
  recorded — so the live shapes stay `unverified` in `docs/api-notes.md` until the next signed-in run.
- The next step, by the owner's decision, is the progress-sync spike: `views/timecodes` writes, `views/history`
  reads, batched and best effort, with the newer `updated_at` winning.
- Verified in the simulator: `LibraryUITests` both states (signed out: three seeded cards with 63 %, 21 %, 83 %;
  signed in: favourites and two non-empty collections), navigation, home and resume regressions; 187 Kit tests,
  build, `swiftformat` and `swiftlint --strict` clean. Not verified: the television, the focus feel on the rails,
  a failed-rail network and the empty state with an account.


---

## 0072 — «Медиатека» refreshes in place, and the app says when its own data changed (2026-12-02)

**Context.** The owner added a release to «В планах» and «Отложено» and saw the library change only after a
relaunch. The cause was structural: `LibraryView.onAppear` → `LibraryStore.activate()` → `loadIfNeeded()` on each
rail, and that method returns immediately for anything not `.idle`. Nothing else triggered a load — not the return
from a pushed release, not a return to the tab, not the foreground. A second, smaller fault lived in the same
place: two `onAppear` calls (the section root and the stack) cancelled and restarted an in-flight load, so the
first paint made 15 requests where 9 were needed.

**Decision.** Every event that can change the data now names itself, and the price of the response follows the
event: `.anitvCollectionsChanged` (posted by `ReleaseAccountModel` after a successful mutation) reloads the five
collection rails, `.anitvFavoritesChanged` reloads favourites, a new `.anitvPlaybackProgressChanged` (the player's
final write on the way out, not the periodic ones) re-reads the local history, and a single `RefreshLoop` with
`AutoRefreshPolicy.Kind.library` handles time and life-cycle (180 s, and "away ≥ 3 s" → one cycle). A refresh never
sets `.loading`: the old array stays until the new one replaces it wholesale — merging would keep a release that
was removed from a collection in the tail of the pages.

**Consequences.**

- Two appearances in a row cost **zero** requests (hidden `LibraryProbe` under `-uiTestingLibraryProbe`), and a
  real return after being away costs one refresh, with no skeleton and the row still in place.
- Empty and non-empty rails are handled by the same rule as before: a rail that empties disappears, one that fills
  appears.
- `DetailCollectionMenuUITests` was loosened where it depended on the system popover's rows leaving the
  accessibility tree after a tap; the outcome is still read from the button and the menu.
- Verified in one app session without a relaunch: frames of «В планах» before, after adding «Блич» from the release
  screen and after removing it; `LibraryUITests`, `LibraryRefreshUITests`, `LibraryCollectionSyncUITests` and the
  detail/home regressions green; 187 Kit tests, build, `swiftformat`, `swiftlint --strict` clean.
- Not verified: the whole «Медиатека → релиз → плеер → назад» loop as one test (each half is covered), and the
  return of the history rail past the twelve-alias cache.


---

## 0073 — The history card says which episode the bar belongs to (2026-12-02)

**Context.** The owner watched a seeded library and reported that the progress bar had no episode indication —
a share of *something* under a poster of a series with hundreds of episodes says very little. `PlaybackProgress`
already carried `episodeOrdinal`, and the card already had the fraction, but neither reached the screen.

**Decision.** The episode belongs to the caption panel, not to the poster — the owner's wording was «чтоб вовсе не
трогать постер». The line now opens with «Серия 3 · 63 %», then the release metadata as before. The percentage is
computed **once**, in `ContinueWatchingMeta`, and the bar's width, the panel's text and the card's accessibility
value all read that one integer, so they cannot drift apart. A record written before the ordinal existed shows the
percentage alone — never a dangling «Серия ·». The rail takes `history: [Int: ContinueWatchingMeta]` instead of a
bare fraction map, which keeps the two values together by construction.

**Consequences.**

- `RailInfoPanel` gained an optional `history` input and one leading piece; a rail that passes nothing renders the
  same string as before, which `HomeUITests` still asserts on «Главная».
- Two String Catalog keys carry the wording (`library.info.episodeProgress`, `library.info.progress`), Russian and
  English.
- Verified by `LibraryUITests` in both states: the history panel reads «Серия 3 · 63 %», the favourites panel has
  neither word, and the percentage in the panel is built from the card's own value rather than a constant.
- Not verified: the ordinal-less branch as a screen (every seeded record has an ordinal), the English rendering,
  and the television's large text.


---

## 0074 — Test fixtures are swept on every launch, and the caption refuses episodes a release does not have (2026-12-02)

**Context.** The owner saw «Герб демонов — Серия 7 · 83 %» on a release that publishes five episodes. The store
explained it: `-uiTestingSeedProgress` wrote three fabricated records (bleach 3, hunter-x-hunter 12, demons-crest 7,
all with synthetic episode identifiers `A1000000-…`) into the app's **standard** defaults and never removed them, so
they outlived every relaunch and read as real history next to a genuine record.

**Decision.** Two defences, because the first alone leaves a visible lie possible. `LibraryProgressSeed.prepare()`
runs on every launch: it always sweeps the three fixture identifiers from their three aliases — a record is kept
unless its `episodeID` is one of the synthetic ones — and only a launch with the argument writes them back. Second,
the caption shows «Серия N» only when the release actually publishes that episode (`Release.lastPublishedEpisodeOrdinal`
from the release the rail already fetched, or the announced count, and no hiding at all when neither is known); the
percentage and the bar stay either way. The value is filtered in the view model, before it reaches the card or the
panel, so a stale record cannot name an impossible episode.

**Consequences.**

- The sweep reads three keys at every launch, in release builds too, and compares identifiers rather than titles —
  real progress for the same releases, including another episode of the same title, is untouched
  (`LibraryFixtureIsolationUITests` prints `2->1` for such a pair; a filter by alias would print `2->0`).
- `LibraryFixtureIsolationUITests` also relaunches without the argument and asserts none of the three cards return.
- The simulator was left clean: one real slot (`kanata-kara` from `DetailResumeUITests`), no fixtures.
- Not verified: a second real record on the same alias in the store itself (the filter is proven on values in
  memory, with the production predicate), the branch where a release has no episode list at all, and the
  television.


---

## 0075 — The progress-sync spike: what the service really does, and how the sync will be built (2026-12-02)

**Context.** The owner wants watch progress synced to the service, after the library and with a spike first. The app
had only ever written progress into `UserDefaults`, so the shape and the behaviour of `views/timecodes` and
`views/history` were taken from the OpenAPI document and never observed.

**What the spike proved** (measured from inside the app, token read from the Keychain and never logged, account
empty before and after, raw log in `.build/evidence/`; the details live in `docs/api-notes.md`):

- `POST /views/timecodes` accepts the episode UUIDs the detail payload already carries, answers `200` with an empty
  body, and the record reaches `GET /views/history` in **114 ms**, where it comes with the **full release and
  episode** — a history card needs no second request.
- The service **silently drops** any write inside a 10-second window per episode: `200`, applied, nothing. So `200`
  is not a confirmation and the newest sent value is not necessarily the stored one.
- `/views/timecodes` answers positional triples and **lags ~5 s**; `updated_at` came back ~5 s ahead of the device.
- A well-formed UUID that does not exist is accepted with `200`; unauthorised calls answer `403`, never `401`;
  malformed ids and arrays over 1000 answer `422`.

**Decision — how the sync will be built (next step, not yet in the player).** A separate
`ProgressSyncQueue` actor owns everything network: a map `episodeID → latest value` (latest wins), one request in
flight, batches of 20–50, a token bucket well under the documented 120 writes/minute. It is fed on pause, on leaving
the player, on the end of an episode (`is_watched: true`), on an episode change, and by a safety tick every 15 s —
never more often than every 10 s per episode, because that is wasted. The queue persists its unsent items next to
the local progress, retries with backoff, stops on `403` (keeping every local record and asking the viewer to sign in
again), drops an item on `422`, and waits 30 s on `429`. Every request has a timeout: the first spike run hung on a
request that never returned.

Reading happens once per launch/activation, not on a timer: `GET /views/history?f[status]=unwatched&limit=20`
upserts into the local store (alias, title, poster and ordinal come with the release), and the library keeps drawing
from the local store, so nothing in the UI changes. A server value is applied only when it is newer than the local
one **by at least 30 s**, because the two clocks disagree by ~5 s; the local resume point is never lowered, and only
an explicit "remove from history" clears it. Episode ordinals from history are decoded as `Double`.

**Consequences.**

- The client grew `AniLibertyClient+Progress` (read/write/delete, the history filters, a 20 s watchdog) and the
  models `WatchProgress`, `WatchHistory`, `ProgressExchange`, with three fixtures taken from the real answers plus
  one observation: `user_id` and the account's signed stream URLs were stripped, because the repository is public.
- `ProgressSyncSpike` (four small files under `App/Sources/Support/`) stays behind `-uiTestingProgressSyncSpike` and
  `-uiTestingProgressSpikeCleanup`, so the proof can be re-run on the television; without the argument it does
  nothing.
- Still unknown: the real `429` threshold (not probed on purpose), the cause of the ~5 s lag and clock offset, how
  two devices writing inside the same 10-second window behave, and `?since=`.
- 197 Kit tests, simulator build, `swiftformat` and `swiftlint --strict` clean.


---

## 0076 — The sync queue: latest wins, ten seconds per episode, and a 200 that proves nothing (2026-12-02)

**Context.** ADR 0075 measured that `POST /views/timecodes` answers `200` for writes it silently drops inside a
ten-second window, that the read endpoint lags ~5 s, and that a well-formed but unknown UUID is accepted. A naive
"send after every save" would therefore lose positions while looking healthy.

**Decision.** The Kit owns a `ProgressSyncQueue` actor; the app only feeds it. It keeps the latest value per episode
(a later enqueue overwrites an unsent one), waits **10 s per episode** from the last request before sending again
while remembering the newest value, batches up to **50**, keeps **one request in flight**, and limits itself to
**40 writes a minute** — a third of the documented 120. Unsent items live in `tv.anitv.progressSync.pending` and are
removed only on `2xx`/`422`, so a write in flight when the app dies leaves with the next launch (a test covers it).
Errors: `403` or no token stops the queue and reports `awaitingSignIn` without dropping anything; `422` drops the
element the response names; `429` waits for `Retry-After` or 30 s; transport and `5xx` retry 2 → 60 s with a cap.
Every request has a 20 s watchdog, because the first spike run hung on one that never returned. Nothing ever reads a
`200` back or treats it as confirmation.

`ProgressHistorySync` reads one page of unwatched and one of watched history, and merges with a **30 s tolerance**
(the two clocks disagree by ~5 s): a server value replaces a local one only when strictly newer, a local position is
never lowered, `is_watched` sets `PlaybackProgress.isFinished`, and a fractional `ordinal` (`12.5`) is stored as
`nil` rather than rounded into a different episode.

**Consequences.**

- `PlaybackProgress` gained `isFinished` (decoding as `false` for older payloads) and `isResumable` is now `false`
  for a finished episode, so a watched series leaves «Продолжить просмотр».
- `ProgressMutation` carries `retryAfter`, parsed from the header, so the queue can obey the service instead of
  guessing.
- 218 Kit tests in 25 suites, `swiftformat` and `swiftlint --strict` clean.
- Not verified: the live service through this queue — the spike called the endpoints by hand, and the first real
  synced session will be the television's.


---

## 0077 — The sync runs from a switch that starts on, and the settings page learned to scroll (2026-12-02)

**Context.** With the queue in the Kit (ADR 0076) the app had to decide when to feed it, when to read history, and
how the viewer turns the whole thing off. The owner asked for a settings switch, **on by default**.

**Decision.** One `ProgressSyncService` per process owns the queue, and the switch writes through it:
`tv.anitv.progressSync.enabled`, absent meaning on. Turning it off pauses the queue — the in-flight request is
cancelled back into the pending items, which survive — and makes `syncOnActivation` return immediately, so nothing is
sent and no history is read; turning it on resumes and delivers what accumulated. The player enqueues after **every**
local save (periodic and final) and flags `isWatched` when the item reached its end or fewer than the 30 s that count
as credits are left; the local write stays awaited, so the exit race of ADR 0061 is untouched, while the network work
is fire-and-forget. History is read once per launch and once on returning to the foreground — never on a timer — only
with the switch on and a token present; `notSignedIn` is silent, and `applied > 0` posts
`.anitvPlaybackProgressChanged` so «Медиатека» re-reads its rail. A `403` shows one line under the switch instead of
a modal, and every pending record survives it.

**Consequences.**

- The settings page is now a `ScrollView`: the fifth switch pushed the captions past the screen and a fixed `VStack`
  squeezed every caption into one truncated line — caught on the frame before the commit. `SettingsLayoutUITests`
  asserts the focus walks all five switches into the poster chips and that no caption is a single line.
- UI tests launch through `launchForTesting()`, which passes `-uiTestingSession` and gives them offline doubles and
  their own defaults domains. `TESTMANAGERD_*` cannot be the test marker: it lingers in the simulator's environment
  after a run and reaches a plain `simctl launch`.
- Verified: 218 Kit tests, simulator build, `swiftformat` 0/240, `swiftlint --strict` clean, 13 UI tests green
  (`SettingsUITests`, `SettingsLayoutUITests`, navigation, library, resume). A real launch without arguments read
  the live history with the account's token and merged nothing, because that account's history is empty.
- Not verified: a real **write** through the queue to the service (the spike wrote by hand), a live `403`, and the
  television.


---

## 0078 — «Настройки» read like the system's settings, and the poster size is a menu (2026-12-02)

**Context.** The owner asked to rebuild «Настройки» after the tvOS Settings app: an illustration and the words on
the left, the controls on the right, and the settings split into sections — and, in the same breath, to turn the
poster size from a row of six chips into a context menu like the collection menu on a release.

**Decision.** The screen is two levels. The root lists four sections («Воспроизведение», «Синхронизация»,
«Внешний вид», «Об этом приложении») as capsule rows at the right, with the app's own tile and a sentence on the
left; each section repeats the tile (its own symbol) and the explanation, with its rows on the right under small
uppercase group labels. The focused row is the platform's white-with-black-text pill, everything else is dark glass.
The selected poster size is a `Menu` opened with Select — the pattern of `ReleaseHeroView.collectionMenu`, and for
the same measured reason: `.contextMenu` needs a long press that tvOS does not deliver to a test. The current value
carries the system checkmark, the row prints it («130 %»), and the choice is written to `PosterScaleStore` at once.
The section path lives in `ShellNavigationState`, so switching tabs and coming back returns to the open section,
and Menu walks back to the root with focus on the row you came from.

**Consequences.**

- `PosterScaleControl` (the six chips) is gone; its accessibility identifiers moved to the menu's items
  (`settings.posterScale.100…150`), and `RailGeometryUITests` now opens the menu instead of hunting a chip.
- The switch identifiers stayed as they were, so the tests that assert values still read the same elements.
- The AL monogram in the root tile is drawn with a font, not the real artwork: the icon ships inside the brand
  assets as layers, so an exact mark needs an new image set (the child session could not reach
  `Resources/Assets.xcassets`).
- Verified: 218 Kit tests, simulator build, `swiftformat` 0/244, `swiftlint --strict` clean; five settings tests,
  the layout test (captions 41–61 pt, never one line), the rail geometry test and the navigation and library
  regressions green. Frames of the root and all four sections were captured at 1920×1080.
- Not verified: the television, Reduce Motion and the English locale; the «нужен вход» line still needs a real
  `403`.


---

## 0079 — The resume point is the newest *resumable* record, and episode order decides «Продолжить» (2026-12-06)

**Context.** The owner installed build `202612021541` (from `cdd70aa`) and reported that the watch history was
broken on most releases — no «Продолжить», not even in «Медиатеке», «not even the local one» — while it had
worked before the progress sync landed. The container copied from the box said otherwise: 27 progress records,
13 releases with a record worth resuming, and only 9 of them offering «Продолжить». Nothing was lost; the wrong
record was being chosen.

**Cause.** `PlaybackProgressStore.progress(forReleaseAlias:)` took the newest record of the release and
`resumableProgress` tested it afterwards, so a release was judged by a single record. Two kinds of records now
outrank a real pause: an episode watched to the end (`isFinished`, and skip-endings guarantees it ends at the
file's last second) and the 0.5 s record the player writes when autoplay moves to the next episode. Neither
existed before the sync: the store only held what this box had played, and `isFinished` did not exist.
`recentResumableProgress` had the same shape — `latestRecords().filter(\.isResumable)` — so the rail dropped the
release instead of showing its pause. Separately, `ProgressHistorySync` stamped `clock.now()` on a history entry
without `updated_at`, which made that entry the newest record of its release forever.

**Decision.** The resume point of a release is the newest record whose `isResumable` holds, chosen by filtering
*inside* the store (`resumableProgress(forReleaseAlias:)` is now a protocol requirement, with the old
single-record behaviour as the default implementation), and the rail does the same per release. A history entry
without `updated_at` is stored with `.distantPast`: it is kept, but it never wins a date comparison. Episode
order is applied in the app, next to the loaded release, because the store does not know how long a release is:
the furthest recorded episode, when finished, moves «Смотреть» — and the episode panel's initial focus — to the
next playable episode, and a pause behind it is dropped only when the finished episode is newer than the pause.
A pause newer than the finished episode is the viewer coming back, and stays.

**Consequences.**

- On the owner's data the rail went 9 → 13 cards and the release screens 9 → 12 «Продолжить» buttons; the
  thirteenth release has its last episode finished, where a resume button would walk backwards.
- `tate-no-yuusha…-4` (episode 8 finished, episode 4 paused) now shows a single «Смотреть» that opens episode 9,
  and the panel opens on episode 9; before the app-side correction it offered «Продолжить» at 0:00 next to
  «Смотреть» from episode 1.
- The rail card still names the episode of the stored pause while the release screen may point further ahead
  (the rail does not load episode lists). Accepted: the alternative was losing the card entirely.
- `DetailTestOverrides` / `DetailDecisionProbe` exist for the UI tests only, behind launch arguments, and write
  nothing into `UserDefaults`.
- Not verified: the television, Reduce Motion and the English locale; the full UI suite was not run, only
  `DetailContinuationUITests` and `LibraryUITests`.


---

## 0080 — ▶❚❚ marks an episode, and a watched release keeps its card (2026-12-06)

**Context.** After `202612052233` the owner noticed two gaps in the history work. A release whose last episode was
watched vanished from «Продолжить просмотр» completely: the rail was built from resumable records only, and ADR
0079 deliberately stopped offering that release a resume button. And he wanted to mark an episode watched himself,
by holding OK on a card.

**Decision.** Marking is **Play/Pause on the focused card of the episode panel**, an ordinary press, with a second
press taking the mark off. Holding OK was dropped: tvOS context menus need a long press that XCUITest cannot
produce, so the whole path would have been untestable, while `XCUIRemote.press(.playPause)` is a real press that
tests can drive. The confirmation is drawn on the card («Просмотрено» / «Не просмотрено», 1.5 s), because a
press on a remote has to answer where the eye is. The feature has its own switch in «Воспроизведение»
(`settings.episodeMarking`, `tv.anitv.episodeMarking.enabled`, on by default), and the switch's caption is the
only place the gesture is explained — the panel gained no hint line.

The rail moved from `recentResumableProgress` to `recentWatchingProgress`: one record per release — the newest
resumable one when there is one, the newest record of any kind otherwise — and the cards are ordered by the last
touch of the release (the maximum `updatedAt` over its records), not by the record the card happens to show. A
finished record draws a full bar and «Серия N · просмотрено».

Marking writes through `PlaybackProgress.setEpisodeFinished` and feeds the same `ProgressSyncService` path the
player uses; taking the mark off enqueues a `delete`. The queue now carries a kind per entry (old entries without
one read as `post`), drains one kind per batch, and sends `DELETE /accounts/users/me/views/timecodes` with
`[{release_episode_id}]`, which `docs/api-notes.md` already documented and the spike had proved.

**Consequences.**

- A release watched to the end stays in the library; a release whose mark was taken off comes back as a 0 % card,
  because the store keeps a record with position 0 rather than removing it. Accepted for now.
- `setEpisodeFinished` is a protocol requirement with a real default implementation built on `save`/`progress`;
  `PlaybackProgressStore` does not duplicate it. `deleteTimecodes` has a default that answers «accepted» so the
  UI-test double compiles; a double that cares about deletions implements it.
- Verified: 237 Kit tests, the build, `swiftformat` 0/260, `swiftlint --strict` clean; `EpisodeMarkingUITests` (2,
  driven through `.playPause`), `LibraryWatchedRailUITests`, `LibraryUITests` (5), `SettingsUITests` (5),
  `DetailContinuationUITests` (4) and `DetailEpisodePanelUITests` (6) green.
- A pre-existing red test came along: `DetailEpisodePanelUITests.testSelectingAnEpisodeInThePanelStartsIt` looked
  for a label beginning with the episode title, while the info sheet has read «2026 • 1 эпизод · <title>» since
  ADR 0065. The predicate looks inside the label now.
- Not verified: the television (the feel of the button, whether the plate is readable), Reduce Motion, the English
  locale; the page's buttons under the panel are covered by the panel, so their recomputation is checked in code
  rather than by a test; 1.5 s is not asserted — the test stretches the plate to 6 s.


---

## 0081 — The skip pills count down, and «Смотреть» came back (2026-12-06)

**Context.** The owner asked for the classic Liquid Glass look on the skip offers and for a timer drawn on the pill
itself: with autoskip on, a five-second offer that skips by itself; with it off, two pills — a ten-second
«Пропустить» and «Смотреть» — that disappear when the timer runs out or «Смотреть» is pressed. The build before
that had one pill without a timer, lasting thirty seconds, and the setting made the app jump over the segment
silently.

**Decision.** The pills are `UIButton`s with system glass configurations: `prominentGlass` for the action, `glass`
for «Смотреть», no colour or gradient of their own. The countdown is a template image — a 3 pt track with an arc
that drains, the seconds inside — as the button's leading image, so the system lays it out and tints it like the
title. Countdowns are 5 s with the setting on and 10 s with it off; the ring advances only while the player is
playing, so pausing freezes it, and leaving the segment hides the pill *without* marking the segment handled, so a
seek back offers it again. A segment handled by a press, by «Смотреть» or by its countdown is never offered again.

**The second control** had been removed from this overlay earlier because the remote could not reach it: a
`UIHostingController` inside `contentOverlayView` never gave the focus engine a focus item. This time the focus
question was settled before the layout: two `UIButton`s in the overlay do take focus, Left/Right walk between them,
and Select presses the focused one — recorded in `PlayerSkipUITests.testBothPillsTakeFocusAndSelectActsOnWatch`.

**Consequences.**

- `productionHintLifetime` (30 s) is gone; the lengths live with the behaviour table, and the test override shortens
  only the five-second value, the setting-off countdown being twice it.
- With autoskip on and an ending, the countdown skips, and then the old rules apply: autoplay starts the next
  episode, or, with autoplay off, the next-episode pill appears.
- Verified: 237 Kit tests, the build, `swiftformat` 0/262, `swiftlint --strict` clean; `PlayerSkipUITests` 7 passed
  (one deliberate skip for a one-episode feed) and `PlayerEpisodeNavigationUITests` 4/4 in two runs.
- A flakiness in the navigation tests was found and fixed on the way: they assumed the day's first poster had an
  episode with both neighbours. They now walk up to eight cards, check the panel and fail with a readable message.
- The ring's diameter is 32 pt with the number inside; at two digits (10) it is tight, measured only in frames.
  Not verified: the television, Reduce Motion, and the English locale.


---

## 0082 — The skip pills live above the player, and the bar starts closed (2026-12-06)

**Context.** Build `202612060956` on the owner's Apple TV showed the left pill taking focus and Select pressing it, while Right
never reached the second pill: the press scrubbed instead. Measured in the simulator with the `PlayerFocus` log: the pill takes
focus, 80 ms later AVKit's own `_AVFocusContainerView` (1920×1080) takes it back, and the pill only wins on a second
`setNeedsFocusUpdate`. The same log explains the owner's «rectangle for a second»: the first focus update arrives at the pill with
its default 60×24 pt body, the configured 263×52 body comes later. Revealing the transport bar on the same press pulled focus from
the second pill back to the first one 100 ms in, because the bar is a focus environment of its own. Two more facts the owner
asked for: the bar should not cover the opening seconds of an episode or of the next one.

**Decision.** `PlayerHostViewController` owns `QualityPlayerViewController` as a child and draws the pills as a sibling *above*
the whole player, outside AVKit's view tree. Focus is explicit: the host offers the row while an offer is on screen and the player
otherwise, the row offers its leading pill. The owner's row: with autoskip on «Смотреть» leads and is focused and «Пропустить»
with the 5 s ring follows; with it off «Пропустить» with 10 s leads and is focused. Pills are configured (order, both titles, ring)
and laid out before they are added, in one pass without animation, so the first frame is the capsule. `showsPlaybackControls` is set
to `false` before the player is on screen and turned on by the first press — `Up`/`Down` while the pills are up, since they cannot
move inside a row of two; the first press of anything else deliberately goes to the pills. An episode switch (`episodeOrdinal`)
closes the bar again.

**Consequences.**

- Play/pause is handled by the host: a focused pill's responder chain no longer passes through AVKit. Forwarding the press to the
  player instead recursed until the app crashed (`AniTV-2026-12-06-144342`, `EXC_BAD_ACCESS` in `os_log` from `pressesBegan`).
- While an offer is on screen, `Menu` still leaves the player, and `Up`/`Down` open the transport bar; `Left`/`Right`/`Select` stay
  with the pills.
- The pills sit at the same place as before (120 pt from the trailing edge, 300 pt above the bottom): the change is which layer
  they are in, not where they are drawn.
- `PlayerFocus`, `PlayerTransportBar` and playhead notes stay on `info`: they are the only way to see this on a television without a
  debugger.
- Verified: 237 Kit tests, the build, `swiftformat` 0/267, `swiftlint --strict` clean; `PlayerSkipUITests` 9 passed + 1 known skip,
  `PlayerTransportBarUITests` 2, `PlayerSkipPillAppearanceUITests` 1, `PlayerEpisodeNavigationUITests` 5, all green in the lead's
  own run. Frames in `.build/skip-pills/`.
- **Not verified:** the television — whether Right now moves between the pills there is the owner's to confirm; also Reduce Motion,
  the English locale and the glass look on the device. The «rectangle» did not reproduce in the simulator at all; the 60×24 → 263×52
  log is the only trace of it here.


---

## 0083 — The host is gone: one pill, and the player's own presses back (2026-12-06)

**Context.** Build `202612061415` carried ADR 0082 — the pills above the player in `PlayerHostViewController` — to the owner's
television. Two things that had worked stopped: **AFR no longer matched the screen** and **play/pause did nothing until the player
interface had been summoned once**. The host had taken the place of `QualityPlayerViewController` as the presented controller and as
the owner of presses, and the display-mode layer stayed attached to the controller that was no longer on screen. The second pill the
host was built for turned out to be worth nothing: the owner asked for it to be removed rather than fixed again.

**Decision.** The host controller is deleted and the player is presented directly again; the pills are back in
`contentOverlayView`. There is **one** control: «Пропустить опенинг/эндинг», a `prominentGlass` pill with the countdown ring as its
leading image — 5 s then skip with autoskip on, 10 s then the pill leaves without skipping with it off, and no «Смотреть» at all,
because watching the opening is simply doing nothing. The closed transport bar stays, implemented inside the player subclass:
`showsPlaybackControls = false` before the controller is on screen, Select or an arrow reveals it once per episode and is then handed
to AVKit's own handling, play/pause with the bar closed toggles the picture instead of revealing the bar (AVKit answers play/pause
only from its bar — measured, `Player pressesBegan type=6 barHidden=true`), and a switch to another episode closes the bar again.
Nothing is forwarded to `AVPlayer`/AVKit by hand: that recursion crashed the app in 406f46f.

The pill is the controller's `preferredFocusEnvironments` only while the bar has not been opened in this episode. Answering "the
pill" after the bar exists made the bar's own controls unreachable — `PlayerEpisodeNavigationUITests` failed with «The remote never
reached the next-episode control» on exactly that — so the flag clears on the first reveal and on every episode change.

**Consequences.**

- With the bar closed and no pill on screen, an arrow does not open the bar in the simulator: AVKit takes the direction itself and
  does not pass it up. Select always opens it, and with the pill up the arrows work. Unverified on the television.
- A pill that appears after the bar was opened in the same episode does not take focus; the countdown still skips, a manual press
  would need the viewer to reach the pill. Accepted for now.
- The second control is gone on the owner's decision; the "watch the opening" answer is the 10 s countdown running out.
- Verified: 237 Kit tests, build, `swiftformat` 0/267, `swiftlint --strict` clean; `PlayerSkipUITests` 5 passed + 2 skips from the
  day's feed, `PlayerTransportBarUITests` 2, `PlayerSkipPillAppearanceUITests` 1, `PlayerEpisodeNavigationUITests` 5, all green in the
  lead's own run. `DisplayMode` logged «Asked for 29.97 Hz» both before and after the rollback in the simulator, so the AFR
  regression is not reproducible there — the hardware is the only proof, and the owner has it.
- **Not verified:** AFR, play/pause and the bar on the television; Reduce Motion; the English locale.
