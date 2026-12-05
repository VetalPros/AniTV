# Test fixtures — provenance

Every file here is read through `Bundle.module`, so the tests never touch the network.
This note records where each payload comes from, because «looks like the API» is not the
same thing as «recorded from the API».

## Recorded from the live service

| File | Request | Recorded |
| --- | --- | --- |
| `releases_latest.json` | `GET /api/v1/anime/releases/latest` | 2026-11-10 |
| `release_detail.json` | `GET /api/v1/anime/releases/10308` | 2026-11-10 |
| `release_metadata.json` | `GET /api/v1/anime/releases/latest`, trimmed to two releases and the new metadata fields | 2026-11-28 |
| `schedule_now.json` | `GET /api/v1/anime/schedule/now`, trimmed to **one entry per bucket** | 2026-11-29 |
| `schedule_week.json` | `GET /api/v1/anime/schedule/week`, trimmed to **one entry per weekday** (`publish_day.value` 1…7) | 2026-11-29 |
| `catalog_page.json` | `POST /api/v1/anime/catalog/releases` `{"page":1,"limit":3}` | 2026-11-16 |
| `catalog_search.json` | `POST …/catalog/releases` `{"page":1,"limit":2,"f":{"search":"маска"}}` | 2026-11-16 |
| `reference_*.json` | `GET …/catalog/references/{genres,types,seasons,sorting,years}` | 2026-11-16 |
| `otp_get.json` | `POST /api/v1/accounts/otp/get` (anonymous) | 2026-11-16 |
| `otp_login_pending.json` | `POST /api/v1/accounts/otp/login` for a code nobody had accepted yet — the service answers **HTTP 500** `{"message":"Server Error"}`; the body is recorded as-is | 2026-11-16 |
| `franchises_for_release.json` | `GET /api/v1/anime/franchises/release/9660`, trimmed to **three of the eight parts** (sort orders 1, 5 and 7) | 2026-12-01 |
| `franchises_empty.json` | `GET /api/v1/anime/franchises/release/10339` — the bare `[]` the endpoint returns for a release outside any franchise | 2026-12-01 |
| `pes-480p-first-100k.ts` | first 102 400 bytes of `https://cache.libria.fun/videos/media/ts/10308/6/480/6fb3e4fdb61d6ecafe0574dd0a12c349_00000.ts` (the 480p HLS segment of release 10308, episode 6) — 20 PES DTS values at 23.974427 fps | 2026-12-02 |

`otp_get.json` carries a real one-time code. It is expired, tied to a throwaway device
identifier, and was never accepted, so it is not a credential — it is kept verbatim
because the shape (`code` as a *string*, `remaining_time` as a *float*) is exactly what
the decoder has to survive.

`release_metadata.json` is a **trimmed fragment**, not a verbatim response: the two release
objects keep their real `id`, `alias`, `name` and every field the release-metadata tests
need, and drop the rest of the payload (posters, genres, episodes, counters). The values are
copied unchanged from the live feed on 2026-11-28; the trim keeps the fixture readable.

`schedule_now.json` is trimmed the same way: the live response of 2026-11-29 carried 25
entries (7 today, 13 tomorrow, 5 yesterday), and the fixture keeps **one complete entry per
bucket** — every key of the embedded `Release`, the episode and the entry itself is left as
the service sent it. The three kept entries are deliberately different: `today` has a
published episode with `published_at`, `tomorrow` has `published_release_episode: null`, and
`yesterday` is a finished season with `full_season_is_released: true` and
`next_release_episode_number: null`.

`schedule_week.json` is a bare **array** on the wire, not an object. The live response of
2026-11-29 carried 39 entries (publish days 1→13, 2→4, 3→6, 4→1, 5→3, 6→5, 7→7), and the
fixture keeps **one complete entry per weekday** in the service's own order — seven entries,
`publish_day.value` 1…7 exactly once each. Entries are verbatim: every key of the embedded
`Release`, the episode and the entry itself is left as the service sent it, including the
finished season `10293` with `full_season_is_released: true` and
`next_release_episode_number: null`. The embedded release has no `latest_episode` here,
unlike `/anime/releases/latest`.

`franchises_for_release.json` is a trimmed fragment as well: the live answer of 2026-12-01 for
release `9660` holds one franchise with **eight** parts (44 KB), and the fixture keeps three —
sort orders 1, 5 and 7 — with every other field of the franchise and of the embedded releases
verbatim. `franchises_empty.json` is the whole answer for release `10339`: `[]`, which is what
most releases get. The release-detail fixture recorded on 2026-11-10 already carried `members`
and all six `added_in_*` counters, so the staff and collections decoders are tested against
recorded data without a new capture.

## Synthesized — **not** recorded, because no account exists

| File | Source of the shape |
| --- | --- |
| `user_profile.json` | OpenAPI `models.users.v1.user`; every value is fictional. The `torrents.passkey` value is a placeholder — the model deliberately never exposes it |
| `favorites_releases.json` | OpenAPI `responses.v1.accounts.users.me.favorites.releases`; the release objects are copied verbatim from the recorded catalogue payload, the envelope and pagination are hand-written |
| `favorites_releases_empty.json` | the same OpenAPI envelope with `data: []` and a zero-total pagination, to prove an empty list is a normal page |
| `collection_releases.json` | OpenAPI `responses.v1.accounts.users.collections.releases` for `GET /accounts/users/me/collections/releases`; the two release objects are copied from `favorites_releases.json`, the `episodes` array of the first one and the one-page envelope are hand-written |
| `collection_releases_empty.json` | the same OpenAPI envelope with `data: []` and a zero-total pagination |
| `collection_memberships.json` | OpenAPI `responses.api.v1.accounts.users.me.collections.ids`: the answer of `GET /accounts/users/me/collections/ids` is an array of `[release_id, "TYPE"]` positional pairs; the identifiers are fictional |
| `timecodes_delete_request.json` | the **request body** of `DELETE /api/v1/accounts/users/me/views/timecodes`, not an answer: OpenAPI documents an array of `{release_episode_id}`. The identifier is the one `release_detail.json` carries for episode 6 of release 10308, and the file exists so the delete body is pinned (array, one key, `Content-Type` set) |

All four files start with a `_provenance` key that says the same thing inside the JSON
itself. The Kit's decoders ignore unknown keys, so the marker costs nothing at runtime.

**What this means:** no authenticated call (`profile`, `favorites`, password login) has
ever been executed against the live service. Their decoders are tested against schemas,
not against reality; field names could still differ in practice.
