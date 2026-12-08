# Relay for iOS

A native SwiftUI client for [Relay](https://github.com/alechash/relay), a personal life tracker and task board. One target builds for iPhone, iPad, Mac and Vision Pro.

## Run it

1. Open `Relay.xcodeproj` in Xcode 27 and pick your team under Signing & Capabilities.
2. Run on a device or simulator.
3. Enter your Relay server's address, for example `relay.<you>.workers.dev`.
4. Tap **Sign in**. Relay's approval page opens in a browser sheet. Sign in there if asked, keep **Human / app** selected, and approve.

Alternatively, tap **Paste a token instead** and use a token created in Relay → Settings → Tokens. Pick the kind **human**: tokens of kind *agent* send every change to sign-off.

## What's in it

| Tab | What it does |
| --- | --- |
| Today | Nutrition against your targets, habits due, tasks that are overdue, due or in progress, workouts, journal and recent entries. Includes quick water and habit check-ins. |
| Log | A day-by-day life log covering food, water, workouts, metrics and saved items, plus habits, the journal, the library and progress charts. |
| Boards | Boards, columns and cards, with card editing, labels, comments, moves and history. Reads come from a local cache, so they work offline. |
| Sign-off | Review agent changes: approve or reject them individually or all at once. The activity feed is here too. |
| Settings | Targets and time zone, tokens, sync status and sign out. |

## How it talks to Relay

The server's contract is documented in the Relay README under *Building a client*, typed in `/api/v1/openapi.json`, and readable at `/docs`.

- **Sign-in.** OAuth 2.1 with PKCE (`Core/Session.swift`). The app registers itself once per server and redirects to `relayapp://oauth`. The access token is stored in the Keychain and never in UserDefaults or the repo.
- **Requests.** `Core/RelayAPI.swift`:
  - every write sends an `Idempotency-Key`, and a dropped connection is retried with the same key, so nothing is applied twice;
  - errors are decoded from `{"error": {"code", "message"}}`;
  - a 401 signs you out.
- **Offline cache.** `Core/SyncStore.swift` mirrors boards, columns, cards, comments, habits and the library through `GET /sync`, and stores the copy in Application Support. Sync runs on launch, when the app returns to the foreground, and on pull-to-refresh.
- **Live data.** Day views, Today, progress and reports are computed by the server, so they're fetched live.
- **Models.** `Models/` mirrors the server's response schemas. Fields the app doesn't know about are ignored, so newer servers don't break older builds.

## Layout

```
Relay/
  MyApp.swift, ContentView.swift   app entry, sign-in gate, tabs
  Core/                            API client, session/OAuth, sync cache, Keychain, dates, JSON
  Models/                          Codable mirrors of the API's schemas (+ typed log-data accessors)
  Features/                        Today, Log, Insights (habits, library, progress), Boards, Review, Settings, Shared
```

## Not yet

- **Apple Health import.** The server side is ready: `POST /logs/batch` with `source: "apple_health"` and the sample UUID as `external_id` upserts samples, and `deletes` removes them. The app needs the HealthKit capability, which you add in Xcode under Signing & Capabilities.
- **Offline writes.** Writes currently need a connection. Because every write is already idempotent, they can be queued and replayed later.
- **Widgets and Live Activities** for today's targets and habits.
