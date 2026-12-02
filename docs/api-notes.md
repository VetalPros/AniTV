# AniLiberty API — verified notes

Facts below were verified by hand against the live service (2026-11-10). Anything not marked
`verified` is an assumption and must be re-checked before being relied on.

## Hosts

- API base: `https://aniliberty.top/api/v1` (the OpenAPI document declares `servers: [{url: "/api/v1"}]`).
  Also reachable as `https://anilibria.top/api/v1`.
- The legacy `api.anilibria.tv` host is dead (**HTTP 410 Gone**) — do not use it.
- Health probe: `GET /app/status` → `{ "is_alive": true, "available_api_endpoints": ["https://aniliberty.top"], "request": { …, "country": "FI" } }`.
  Verified. Useful as the first network call on launch and for a "service status" banner.
- HTTP client: `User-Agent: AniTV/0.1 (test)` is accepted (200). No `RateLimit-*` / `X-RateLimit-*`
  response headers were observed — still, cache and throttle by convention.

## Catalog (no auth required)

| Endpoint | Notes |
| --- | --- |
| `GET /anime/releases/latest` | Returns a **bare JSON array** (14 items at the time of checking), not an object. |
| `GET/POST /anime/catalog/releases` | Main catalog with filters/paging. |
| `GET /anime/releases/list` | Paginated list. |
| `GET /anime/releases/random` | Random release. |
| `GET /anime/releases/recommended` | Recommendations. |
| `GET /anime/releases/{idOrAlias}` | Release detail — accepts numeric id **or** alias. |
| `GET /anime/releases/{id}/members` | Voice actors / staff. |
| `GET /anime/releases/{id}/episodes/timecodes` | Skip-timecodes for the whole release. |
| `GET /anime/releases/episodes/{releaseEpisodeId}` | Single episode; `/timecode` for one episode. |
| `GET /anime/releases/{releaseId}/rating`, `POST`, `DELETE` | Rating needs auth for POST/DELETE. |
| `GET /anime/catalog/references/{age-ratings,genres,production-statuses,publish-statuses,seasons,sorting,types,years}` | Reference data for filters. |
| `GET /anime/genres`, `/anime/genres/random`, `/anime/genres/{genreId}`, `/anime/genres/{genreId}/releases` | Genres. |
| `GET /anime/schedule/now`, `GET /anime/schedule/week` | Airing schedule. |
| `GET /anime/torrents`, `/anime/torrents/release/{releaseId}`, `/anime/torrents/rss`, `/anime/torrents/{hashOrId}` (+ `/file`) | Torrents — out of scope for a streaming tvOS client. |
| `GET /anime/franchises[…]` | Franchise grouping. |
| `GET /app/search/releases` | Search. |
| `GET /media/{manifest.xml,promotions,vasts,videos}` | Promos/ads — **do not render ads** in our client. |
| `GET /teams/` | Team info. |

The full OpenAPI document (71 paths) is at
`https://anilibria.top/storage/api/docs/v1?aniliberty-api-v1-docs.json`; browsable docs at
`https://anilibria.top/api/docs/v1`.

## Catalogue, filters and reference data (verified 2026-11-16)

`POST /anime/catalog/releases` takes `{"page": 1, "limit": 15, "f": {…}}` and answers
`{"data": [Release…], "meta": {"pagination": {"total", "count", "per_page", "current_page",
"total_pages", "links": {"next"}}}}`. `limit: 15` works; the maximum was not probed.

**Every filter lives under `f`.** Top-level keys are accepted and silently ignored — a request with
`"genres": [25]` at the top level came back with `total: 1946`, the unfiltered count, which is exactly
the kind of silence that makes a UI look broken while the network is fine.

| Filter | Shape | Verified result |
| --- | --- | --- |
| `f.search` | string | `{"f":{"search":"маска"}}` → `total: 6` |
| `f.genres` | array of integer ids | `{"f":{"genres":[25]}}` → `total: 147` |
| `f.years` | **object** `{from_year, to_year}`, not an array | `{"f":{"years":{"from_year":2010,"to_year":2012}}}` → `total: 83` |
| `f.types` | array of enum values (`TV`, `MOVIE`, `ONA`, …) | with `f.sorting` below → `total: 149` |
| `f.sorting` | enum (`FRESH_AT_DESC`, `RATING_DESC`, …) | see `f.types` |

Also in the schema and unused by the app so far: `f.seasons` (`winter`…), `f.age_ratings`,
`f.publish_statuses`, `f.production_statuses`, and top-level `include` / `exclude`.

Reference data (all `GET`, 200, no auth):

| Endpoint | Shape |
| --- | --- |
| `/anime/catalog/references/genres` | `[{"id": 15, "name": "Боевые искусства"}, …]` |
| `/anime/catalog/references/types` | `[{"value": "TV", "description": "ТВ"}, …]` |
| `/anime/catalog/references/seasons` | `[{"value": "winter", "description": "Зима"}, …]` |
| `/anime/catalog/references/sorting` | `[{"value": "FRESH_AT_DESC", "label": "Обновлены недавно", "description": "…"}, …]` |
| `/anime/catalog/references/years` | `[1995, 1996, …]` — bare integers, not objects |

The full OpenAPI document used to check all of the above lives at
`https://anilibria.top/storage/api/docs/v1?aniliberty-api-v1-docs.json` (71 paths); the browsable
rendition is `https://anilibria.top/api/docs/v1`.

## Accounts, device pairing and favourites (verified 2026-11-16)

Auth is bearer: the OpenAPI document declares one security scheme, `sessionToken` (`http`, `bearer`).
Without it, `/accounts/users/me/profile` answers **403 `{"message": "This action is unauthorized."}`**.

| Endpoint | Notes |
| --- | --- |
| `POST /accounts/otp/get` `{"device_id": "<uuid>"}` | **Anonymous, 200.** Returns `{"otp": {"code": "485733", "device_id": …, "expired_at": "…+00:00"}, "remaining_time": 299.56}` — the code is a **string** of digits and lives ~5 minutes. |
| `POST /accounts/otp/accept` `{"code": 54233}` | Called by the user's *other* client (site or phone), not by the TV. |
| `POST /accounts/otp/login` `{"code": 485733, "device_id": "…"}` | Returns `{"token": …}` once the code was accepted. **Before that it answers 500 `{"message": "Server Error"}`** — polling has to read that as "not accepted yet", not as a broken server. |
| `POST /accounts/users/auth/login` `{login, password}` | `{"token": …}`. |
| `GET /accounts/users/me/profile` | The user model (`id`, `login`, `email`, `nickname`, `avatar{src,preview,thumbnail,optimized}`, …). |
| `GET /accounts/users/me/favorites/releases` | Favourites list; `POST /accounts/users/me/favorites` takes `[{"release_id": 9023}]`. |
| `GET /accounts/users/me/views/history` | Episode view history. |

Nothing authenticated has been called against the live service yet: no account credentials exist for
this project, so every authenticated response shape below is derived from the OpenAPI schema rather
than observed. Treat profile/favourites fixtures as synthesised until someone with an account records
them.

## Release DTO (verified keys)

`id, type, year, name{main, english, alternative}, alias, season, shikimori, mal, rating,
poster{src, preview, thumbnail, optimized{...webp}}, fresh_at, created_at, updated_at, is_ongoing,
age_rating, publish_day, description, notification, episodes_total, external_player,
is_in_production, is_blocked_by_geo, is_blocked_by_copyrights, is_comments_closed, comments_count,
added_in_*, average_duration_of_episode, genres, background_covers, members, sponsors, episodes,
torrents`

Geo/copyright flags matter: a blocked release can still be listed, so the UI must handle a
`is_blocked_by_geo: true` release gracefully (badge + explanation, no player).

## Episode DTO (verified keys)

`id` (UUID), `name`, `ordinal`, `opening{start, stop}`, `ending{start, stop}`, `preview{…}`,
`hls_480`, `hls_720`, `hls_1080`, `duration`, `rutube_id`, `youtube_id`, `updated_at`,
`sort_order`, `release_id`

`hls_*` are absolute `.m3u8` URLs. Prefer 1080 → 720 → 480 in that order, degrade on failure.

## HLS playback (verified)

- Example URL shape:
  `https://cache.libria.fun/videos/media/ts/{releaseId}/{episode}/{480|720|1080}/{hash}.m3u8?countryIso=FI&isAuthorized=0&isWithVideoAds=1&isWithVideoAdsAlways=1`
- The playlist is `#EXT-X-VERSION:6`, `#EXT-X-PLAYLIST-TYPE:VOD`, `TARGETDURATION:12`, with
  **absolute** `.ts` segment URLs.
- **No `#EXT-X-KEY`** → plain MPEG-TS, no DRM, no AES. `AVPlayer` plays it as-is.
- **Measured on a real 1080p segment, 2026-11-30** (release 10339, episode 8): H.264 `avc1`, 1920×1080,
  **23.974 fps** nominal. The media playlist carries **no `FRAME-RATE`** — there is no `#EXT-X-STREAM-INF`
  at all, each quality is its own URL — so AVFoundation cannot derive a display mode from the playlist and
  `AVPlayerViewController`'s automatic frame-rate matching never fires. The app therefore builds
  `AVDisplayCriteria` from the video track itself (ADR 0050).
  **Where the track actually lives, verified on tvOS 27.2, 2026-12-01 (ADR 0058):**
  `AVURLAsset.loadTracks(withMediaType: .video)` returns **nothing** for this media playlist, even while the
  picture plays; the tracks appear on the **`AVPlayerItem`** about two seconds after the start. That track reports
  `nominalFrameRate = 0` and `minFrameDuration = NaN`, so neither answers the rate.
  `AVPlayerItemTrack.currentVideoFrameRate` does, but it is an average of playback so far (6.0 while starting,
  24.49 a moment later — ~2 % off). The exact source is the **presentation timestamps of presented frames**:
  0.041711 s apart → **23.974427 fps**, which snaps to 23.976 Hz.
- Segment URLs answer with a `302` to a `cache8.libria.fun` host; `AVPlayer` follows it, as does `curl -L`.
- Segment responses are `video/mp2t` and may arrive via HTTP redirects; `AVPlayer` follows them.
- The query parameters (`countryIso`, `isAuthorized`, `isWithVideoAds`) are cosmetic for playback:
  they are not needed for the segments themselves. Do not attempt to strip or bypass geo/ads
  policy — the client plays exactly what the API returns.

## Staff, franchises and collection counters (verified 2026-12-01)

- `members` arrive **inside** the release payload (`GET /anime/releases/{id}`), and `GET /anime/releases/{id}/members`
  answers the same array. Each entry: `{id, role: {value, description}, nickname, user}`. `role.description` is what
  the site shows as the second line («Озвучка», «Работа со звуком», «Перевод и адаптация», «Оформление»,
  «Кодирование HEVC»). **`user` is `null` for most people** — an avatar exists only for the minority with a linked
  account (2 of 11 on release 9723: `user.avatar.optimized.thumbnail`, absolute after the `/storage/…` prefix). The
  UI therefore needs an initial-letter fallback.
- Related releases are a **franchise**, reached in two steps:
  `GET /anime/franchises/release/{releaseId}` → a (usually empty) array of franchises the release belongs to;
  `GET /anime/franchises/{franchiseId}` → `{name, first_year, last_year, total_episodes, total_duration,
  total_duration_in_seconds, franchise_releases: [{release_id, sort_order, release: <full Release>}]}`.
  Release 10339 belongs to none (empty array); release 9660 has 8 parts. `/anime/franchises` returns all 278
  franchises **without** their releases, so it cannot be used to find a release's franchise.
- The six collection counters come with the release: `added_in_planned_collection`, `added_in_watching_collection`,
  `added_in_watched_collection`, `added_in_postponed_collection`, `added_in_abandoned_collection`,
  `added_in_users_favorites`. These are **how many users**, never the viewer's own status.

## Accounts (Bearer `sessionToken`)

- `POST /accounts/users/auth/login`, `POST /accounts/users/auth/logout`.
- OTP device flow (the right choice for tvOS — no `WKWebView`):
  1. `POST /accounts/otp/get` with `{ "device_id": "<uuid>" }` → returns a code + OTP metadata.
  2. User enters the code in the app: `POST /accounts/otp/accept` with `{ "code": <integer> }`.
  3. `POST /accounts/otp/login` → returns the `sessionToken`.
  The code is displayed on the TV and confirmed by the user elsewhere; there is no browser step.
- Password recovery: `/accounts/users/auth/password/forget`, `.../password/reset`.
- Social login exists (`/accounts/users/auth/social/authenticate`, `/auth/social/{provider}/login`)
  but is impractical on tvOS without a web view — keep OTP as the primary path.
- User data: `/accounts/users/me/{profile, collections, favorites, views/history, views/timecodes}`.
- **Timecodes** (skip intro/outro sync): `GET/POST/DELETE /accounts/users/me/views/timecodes`.
  - `POST` body: an **array** of `{ time: number, is_watched: bool, release_episode_id: uuid }`,
    `maxItems: 1000`.
  - `DELETE` body: an array of `{ release_episode_id }`.
  - This is the canonical way to persist watch progress across devices — no CloudKit needed.

## Client design implications

- `sessionToken` belongs in the **Keychain** (`kSecClassGenericPassword`, `kSecAttrAccessibleAfterFirstUnlock`),
  never in `UserDefaults`, never in logs, never in the repository.
- Decode into `Sendable` value types; dates as `Date` via ISO-8601 with fractional seconds tolerance.
- Wrap the API in a typed `AniLibertyClient` actor: `URLSession` + `URLCache` + retry/backoff,
  one place for `User-Agent`, one place for error mapping.
- Cache reference data (genres, years, types) for the session; posters through a disk+memory image
  cache actor.

## Favourites (2026-11-17)

Authenticated, all with `Authorization: Bearer <sessionToken>`.

| Call | Behaviour |
| --- | --- |
| `GET /accounts/users/me/favorites/ids` | plain JSON array of integers, e.g. `[9023, 9024, 9025]` |
| `POST /accounts/users/me/favorites` body `[{"release_id": 9023}]` | add; answers with the resulting list of ids |
| `DELETE /accounts/users/me/favorites` body `[{"release_id": 9023}]` | remove; answers with the remaining ids |

The `DELETE` carries a body, which is legal but has to be set explicitly on the request. Shapes are taken
from the OpenAPI document — no authenticated call has been recorded yet (no account in the toolchain), so
the fixtures and the tests say so. If the service ever answers `204` without a body, the decode in the kit
has to allow that.

## Catalogue caching (2026-11-17, measured)

`POST /anime/catalog/releases` answers `cache-control: no-cache, private` and sends **no** `etag` header.
A request with `If-None-Match` is not honoured: the service still answers `200` with the whole body, so a
conditional request saves nothing. Message-level caching has to be done by the client keyed by the request
(page + limit + filter), which is what `CatalogCache` does.

## Pairing codes are not always six digits (2026-11-17)

`otp/get` returns `code` as a **string**, and leading zeros are dropped: the app's own log recorded
`Pairing code requested: 766` and a five-digit `47588`. Anything that asserts "exactly six digits" is
wrong; the code is numeric, one to six characters.

## Playback progress storage (2026-11-17)

Not an API fact but a format that outlives builds: `tv.anitv.playbackProgress.<alias>` used to hold one
JSON object and now holds an array of per-episode records. Reads accept both shapes; the first save after
the upgrade rewrites the key in the array shape. An older build reading the new shape treats it as "no
data" — a downgrade loses history, which is documented on the store.

## The release payload carries more than the client used (2026-11-28, verified)

`GET /anime/releases/latest` (200, 117 KB for 14 items) returns these keys besides the ones above — all of
them optional in the schema:

```json
"shikimori": {"id": 63061, "url": "https://shikimori.io/animes/63061", "votes": 266, "rating": 7.65},
"mal":       {"id": 63061, "url": "https://myanimelist.net/anime/63061", "votes": 4323, "rating": 7.1},
"publish_day": {"value": 6, "description": "Суббота"},
"is_in_production": true,
"average_duration_of_episode": 23,
"comments_count": 15,
"rating": {"average": 9.32, "votes": 28,
           "distribution": {"1": 0, "2": 0, … "8": 3, "9": 6, "10": 18}},
"added_in_users_favorites": 3920,
"added_in_watching_collection": 658,
"latest_episode": {"id": "a3556b6a-…", "name": "Раку кричит", "ordinal": 21, "opening": {…}}
```

Things that bite:

- `rating.distribution` uses **string** keys `"1"…"10"`; all ten are always present, even at zero.
- `added_in_*_collection` and `added_in_users_favorites` are **how many users** added the release, not the
  viewer's own flags. The viewer's status comes from `/accounts/users/me/collections`.
- `publish_day.description` is already localised by the service («Суббота»), `value` is 1…7.
- `average_duration_of_episode` is in **minutes** (23), while `Episode.duration` in the detail payload is in
  seconds.
- The feed still carries no `episodes` array; the detail endpoint does.

## Rating and collections are writable (2026-11-28, from the OpenAPI document)

Both need `sessionToken`, so an anonymous client gets the same authorisation failures as favourites.

| Call | Body | Answer |
| --- | --- | --- |
| `GET /anime/releases/{id}/rating` | — | `{"release_id": 9000, "score": 7}` or `"score": null` |
| `POST /anime/releases/{id}/rating` | `{"score": 1…10}` | the same object |
| `DELETE /anime/releases/{id}/rating` | — | the same object |
| `POST /accounts/users/me/collections` | `[{"release_id": 123, "type_of_collection": "WATCHING"}]` | array of update results |
| `DELETE /accounts/users/me/collections` | `[{"release_id": 123}]` | array of delete results |

`type_of_collection` is exactly `PLANNED`, `WATCHED`, `WATCHING`, `POSTPONED`, `ABANDONED`. The bodies are
**arrays even for one release**, and `DELETE` removes the release from collections as a whole — there is no
"remove from one status" call. `GET /accounts/users/me/collections/ids` lists the release ids the account
has collected.

### The rating read lags the rating write (measured 2026-11-29)

The service acknowledges a write before its own read reflects it. On release `10268`:

```
POST /api/v1/anime/releases/10268/rating  200  {"release_id":10268,"score":5}
GET  /api/v1/anime/releases/10268/rating  200  {"release_id":10268,"score":6}   ← 4.9 s after the POST
```

Both responses carry `Cache-Control: no-cache, private` and `cf-cache-status: DYNAMIC`, so this is the
origin lagging, not a CDN cache. A fresh app process about ninety seconds after the write saw `5`. The lag
was observed at up to ~90 s; nothing suggests it can be longer, but it is not documented by the service.

Consequence for the client: a screen opened right after a rating must not let that stale read overwrite the
score the service itself confirmed. `ReleaseRatingWriter` keeps the confirmed score for a grace period
(180 s, a safety margin) and drops it as soon as the service agrees. Measured repeat: `GET 6 → write 5 →
reopen reads 6` on the old code, `keeps confirmed 5` on the new one.

## The airing schedule, and what "today" means (2026-11-29, verified)

`GET /anime/schedule/now` → `200`, ~185 KB, `Cache-Control: no-cache, private`, `cf-cache-status: DYNAMIC`,
no `ETag` — the answer cannot be revalidated, so the client fetches it once per screen visit instead of
polling.

```json
{"today": [ …7 entries… ], "tomorrow": [ …13… ], "yesterday": [ …5… ]}
```

Each entry has exactly four keys, and the embedded `release` is the **full** Release object, identical to
`/anime/releases/latest`:

```json
{"release": {…}, "full_season_is_released": false,
 "published_release_episode": {…} | null, "next_release_episode_number": 10}
```

Things that bite:

- `next_release_episode_number` is **nullable**: a finished season sends `null` (release `10293`,
  `full_season_is_released: true`). A non-optional `Int` fails to decode the whole payload.
- `published_at` on an episode exists **only** in the schedule; the release-detail payload has no such key,
  so the field is `nil` there.
- The buckets follow the **service's** calendar, not the device's — the response carries no day or timezone
  of its own, and which timezone defines "today" is `unverified`. Render the buckets as they arrive; do not
  re-bucket entries by `published_at`.
- The schedule is **not** "releases with `is_ongoing: true`": on 2026-11-29 the `today` bucket held seven
  entries, two of them `is_ongoing: false` (`Блич`, id `8452`, with `notification: «выход серий задержится
  на неопределённый срок»`), and two of the seven already carried a non-null `published_release_episode`.
  "Ожидается сегодня" therefore means: `published_release_episode == null` **and**
  `full_season_is_released == false`.
- `GET /anime/schedule/week` answers a bare array of 39 entries in the same shape, with no day grouping.
  Not implemented — the `now` bucket is what the home rail needs.

## The weekly schedule (2026-11-29, verified)

`GET /anime/schedule/week` → `200`, **325 KB**, `Cache-Control: no-cache, private`. The answer is a **bare
array**, not the `today`/`tomorrow`/`yesterday` object `schedule/now` returns, and it has no date field of its
own: the weekday lives in `release.publish_day.value` (1…7).

- 39 entries on 2026-11-29, histogram `1→13, 2→4, 3→6, 4→1, 5→3, 6→5, 7→7` — every weekday present, Thursday
  the thinnest with one. Do not assume a day is always non-empty on another date; the screen must render an
  empty day as nothing rather than an empty header.
- Each entry has the same four keys as a `schedule/now` entry, and the embedded `release` has `year`,
  `season`, `genres` — but, unlike `/anime/releases/latest`, it has **no `latest_episode`**. An episode range
  cannot be derived from this endpoint; only the release detail's `episodes[]` can give it.
- The order is the service's, not sorted by weekday; group by `publish_day` and keep the service's order
  inside a day.

## Catalogue paging is the way to an endless rail (2026-11-29, verified)

`POST /anime/catalog/releases` with `{"page": N, "limit": 20, "f": {"sorting": "FRESH_AT_DESC"}}`:

- the sorting reference offers `FRESH_AT_DESC` / `FRESH_AT_ASC` / `RATING_DESC` / `RATING_ASC` / `YEAR_DESC` /
  `YEAR_ASC`; only the first means "the ones updated recently", which is what a «Самое актуальное» rail wants;
- 2026-11-29: `total 1945`, `total_pages 98`, twenty per page. Page 1 spans 29 → 25 November and page 2
  continues 25 November → 24 October, so the ordering is monotone across the boundary and the 40 ids of the
  two pages do not intersect; page 1 starts with the same three ids as `/anime/releases/latest`;
- `GET /anime/releases/latest` accepts `limit` but **ignores `offset`** (asked for `offset=5`, got the head of
  the feed again), so it cannot be paged — the catalogue is the only way to walk past the first handful;
- the catalogue item carries `year`, `season`, `genres`, `rating`, `fresh_at`, `updated_at`, `notification`
  and `publish_day`, but **no `latest_episode`** (the feed has it) and no `episodes`, so an episode range is
  only ever available from `GET /anime/releases/{id}`.

## The player's «Сведения» panel: which metadata it draws (2026-12-01, verified on the simulator)

`AVPlayerItem.externalMetadata` is the only input the system player's info sheet takes, and it is far more
selective than its docs suggest. Every identifier below was set with a unique probe value on tvOS 27.2 and the
panel was read back on screen:

| Identifier | What the sheet does with it |
| --- | --- |
| `commonIdentifierTitle` | **not in the sheet** — it is the title of the transport strip («Некий ITEM тёмной стороны» над таймлайном) |
| `iTunesMetadataTrackSubTitle` | the sheet's heading; also joined into the strip's small line as `<creationDate> • <subtitle>` |
| `commonIdentifierDescription` | the body text under the heading, drawn in full with a «ЕЩЕ» expansion |
| `quickTimeMetadataGenre` | first piece of the metadata line |
| `commonIdentifierCreationDate` | second piece of the metadata line |
| `iTunesMetadataContentRating` | third piece of the metadata line (a rating fits it — no label is printed) |
| `commonIdentifierArtwork` | **silently ignored**: bytes are accepted, no poster is drawn anywhere in the sheet |
| `commonIdentifierCreator`, `commonIdentifierSubject`, `commonIdentifierPublisher`, `commonIdentifierContributor`, `commonIdentifierType`, `commonIdentifierFormat`, `commonIdentifierLanguage`, `commonIdentifierCopyrights`, `commonIdentifierAlbumName`, `commonIdentifierArtist`, `commonIdentifierAuthor`, `commonIdentifierAccessibilityDescription`, `quickTimeMetadataYear`, `quickTimeMetadataCreationDate`, `quickTimeMetadataTitle`, `quickTimeMetadataArtist`, `quickTimeMetadataAuthor`, `iTunesMetadataReleaseDate`, `iTunesMetadataUserGenre`, `iTunesMetadataTrackNumber`, `iTunesMetadataAlbum`, `iTunesMetadataDescription`, `iTunesMetadataCredits`, `iTunesMetadataCopyright`, `iTunesMetadataUserComment`, `id3MetadataTrackNumber`, and a custom `key`/`keySpace` item | **silently swallowed** — nothing appears |

Consequences, all of them in the shipped code:

- the metadata line is three values joined by «·», with the asset's own duration and the HD badge appended by
  the system: «Фантастика, Экшен · 2026 · 23 мин · 8,9 ▽HD»;
- a year and an episode count cannot be shown as separate rows — only `creationDate` prints one value, so the
  year goes there and the episode count has no slot at all;
- the episode duration needs no item: the sheet takes it from the asset;
- the poster is not shown by this panel, so the player does not spend a request on it.

The sheet is **not in the accessibility tree**: only the strip's title and small line are (inside
`player.screen`), while the heading, description and metadata line are drawn by private views. A UI test can
therefore assert the strip's title and «N эпизод» line, the tab strip's behaviour and the content of the app's
own info tab — and has to fall back to a screenshot for the description.

`AVPlayerViewController.customInfoViewControllers` (tvOS 15+) is the way to add a tab. Two facts cost a round
of debugging: the tab's label comes from the controller's `title` (a missing string-catalogue entry shows the
raw key), and AVKit **drops the list** when it is handed over before the info menu is built — exactly like
`transportBarCustomMenuItems`. Re-applying it when the transport settles is what makes the tab appear; the tab
strip itself is `AVInfoMenuCollection` and is empty in the accessibility tree, so the remote walks into it by
dead reckoning (down from the timeline onto the strip, right along it, Select).

## AniLiberty streams: where the frame rate really lives (2026-12-02, verified on live segments)

- **The media playlist carries no `EXT-X-FRAME-RATE`** (0 occurrences; only `EXT-X-VERSION:6`,
  `TARGETDURATION:12`, `PLAYLIST-TYPE:VOD`).
- **SPS has no VUI timing.** Parsed the SPS of the first segment for `10308/6/1080` (12 SPS), `10308/6/720` (12),
  `10308/6/480` (10) and `10322/9/1080` (13): H.264 High profile, level 4.0 / 3.1 / 3.0, VUI present with an
  aspect ratio, but `timing_info_present_flag = 0` in **every** one. There is no `num_units_in_tick`/`time_scale`
  to read.
- **PES timestamps are exact.** In the first segment the video PES (`stream_id 0xE0…0xEF`, 90 kHz) steps by
  `3754` ticks (13 times), `3753` (4), `7508` (2) and `7507` (1); the median `3754 / 90000` = **23.974427 fps**,
  which matches the tap's earlier `23.974428` to 0.007 %. Ten PES headers fit in 249 KB, twenty in 445 KB, so a
  256–300 KB prefix of `…/{hash}_00000.ts` is enough.
- **`cache.libria.fun` answers 302 and loses `Range` on the redirect** (a full 200 download); the signed
  `cache6.libria.fun` in `Location` honours it (`206`, `Content-Range: bytes 0-262143/5917488`). A streaming read
  that stops after N bytes needs one request and no Range at all.
- **`AVPlayerItemTrack.currentVideoFrameRate` is unusable as a source:** it ramps with playback (0 → 5 → 11 → 16
  → 22 → 25) and then jitters between 23.83 and 25.13 (±2.5 %), so it cannot separate 23.976 from 25.
- **`AVPlayerItemVideoOutput` on these items is dangerous:** one attach/remove pair during a session was enough
  for the Apple TV to escalate `PMGR CLLT Escalated` in the SoC error handler and reset by watchdog, 54 s later,
  with no application activity in between. Do not tap these streams.

**Artwork, second attempt (2026-12-02):** `AVMutableMetadataItem` with `.commonIdentifierArtwork`, `value` as
`Data` (JPEG/PNG `dataType`, no language, no timecode), loaded through `ImageCache` before the player existed and
applied before `play()`. The sheet still paints nothing — no still, no poster — and its layout is unaffected.
The picture slot the TV app shows belongs to its own player UI, not to this sheet.

## Player panels: what AVKit actually allows (2026-12-02, measured in the simulator)

- **`AVPlayerViewController.playbackControlsIncludeInfoViews` (tvOS 11+)** is the switch that removes the built-in
  «Сведения / Субтитры / Аудио» panels: with `showsPlaybackControls = true` and this `false` the transport stays
  (title, scrubber, quality chip, audio chip) and Down/Select opens nothing. Set `showsPlaybackControls = false`
  and the whole transport disappears, so the two are not the same knob.
- **`customInfoViewControllers` only appends** a tab; there is no public way to remove a built-in one while keeping
  its chip.
- **`customOverlayViewController` (tvOS 13+)** is the sanctioned place for a panel of one's own. Its chip stays in
  the transport even with info views off (accessibility label «Показать дополнительные параметры», reachable with
  Select → Up → Right ×3 → Select), and the header warns against installing one's own swipe recogniser.
- **Artwork in the system sheet does not paint**, in four independent attempts with frames: `commonIdentifierArtwork`
  before playback, the same after `readyToPlay`, `iTunesMetadataCoverArt`, and `MPNowPlayingInfoCenter` (which
  crashes inside `_MPToMRNowPlayingInfoDictionary` on this project). `value` cannot be a `UIImage` either — the
  property is typed `NSCopying & NSObjectProtocol`.


## Watch progress on the server: measured 2026-12-02 with the test account

The spike ran inside the app (token from the Keychain, never logged), against an account whose history was empty
before and after it. Raw evidence: `.build/evidence/progress-sync-spike-run.log`.

**Writing.** `POST /api/v1/accounts/users/me/views/timecodes` takes an **array** of
`{"time": number, "is_watched": bool, "release_episode_id": "<uuid>"}` and answers **`200` with an empty body**, so
success is the status alone. Limits and traps, all observed:

| Case | Answer |
| --- | --- |
| `[{"time":123,"is_watched":false,"release_episode_id":"b374ec00-…"}]` | `200`, empty body, the record appears in history **114 ms** later |
| 1001 elements | `422` `{"errors":{"timecodes":["No more than 1000 timecodes at once."]}}` |
| Three writes 2.5 s apart | all `200`, **only the first applied** — the service silently drops anything inside a 10-second window; 11 s later a write lands again |
| Well-formed but non-existent UUID (`0000…`) | `200` — **no validation by the service**, so the app must send only ids it holds |
| Malformed id | `422` `{"errors":{"0.release_episode_id":["Количество символов в поле … должно быть равным 36."]}}` |
| No `Authorization` header / bogus token | `403` `{"message":"This action is unauthorized."}` — **never 401** |
| `DELETE` an id that is already gone | `200` |

**Reading.** `GET /views/timecodes` answers positional triples `["<uuid>", time, is_watched]` with no release data,
and it **lags the write by ~5 s** (right after a `POST` it still returns the previous snapshot, and after a `DELETE`
it still lists the deleted record). `GET /views/history?f[status]=unwatched&limit=20` is the fresh source: each
entry is the flat record (`id`, `time`, `user_id`, `is_watched`, `updated_at`, `release_episode_id`) **plus**
`release_episode` (a full episode) **plus** `release_episode.release` (a full release) — so a history card needs no
second request. `f[status]` (`unwatched`/`watched`) and `f[period]` (`today`/`yesterday`/`week`/`month`) filter
correctly, and `meta.counts` carries the five counters.

`is_watched: true` is exactly the "finished" flag and it is reversible: the episode leaves the unwatched bucket and
returns when a later write says `is_watched: false`, even inside the 10-second window (a position that goes
backwards is accepted — only the *frequency* is throttled).

**Timestamps and ordinals.** `updated_at` came back **~5 s ahead of the device clock** (written 14:02:44.9, stored
14:02:50), so comparing it to a local `Date` naively always says "the server is newer"; the sync needs a tolerance.
`release_episode.ordinal` is a **number**, and the schema allows halves (`12.5`), while the Kit's `Episode.ordinal`
is `Int` and would drop the whole episode array on such a value.

**Per-release endpoints.** `GET /anime/releases/episodes/{id}/timecode` answers the flat record but is **cached for
1–2 minutes** (it still said `time=123` after the value had become 400), so it must not be read right after a
write. `GET /anime/releases/{idOrAlias}/episodes/timecodes` is the **user's progress for that release**, not skip
timecodes — the earlier line in this file that called them timecodes was wrong.
