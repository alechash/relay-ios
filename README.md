# Relay for iOS

A native SwiftUI client for [Relay](https://github.com/alechash/relay), a personal life tracker and task board. One target builds for iPhone, iPad, Mac and Vision Pro.

## Run it

1. Open `Relay.xcodeproj` in Xcode 27 and pick your team under Signing & Capabilities.
2. Run on a device or simulator.
3. Enter your Relay server's address, for example `relay.<you>.workers.dev`.
4. Tap **Sign in**. Relay's approval page opens in a browser sheet. Sign in there if asked, keep **Human / app** selected, and approve.

Alternatively, tap **Use a token instead** and use a token created in Relay → Settings → Tokens. Pick the kind **human**: tokens of kind *agent* send every change to sign-off.

## What's in it

Relay is a life tracker whose main input is your AI agents: they log food, workouts and notes and update tasks through Relay's API and MCP. The app is where you glance at the day, adjust things and sign off on what the agents did.

The app reads like a daybook, not a dashboard: what matters today comes first, and food and
water are supporting detail. The full design language is in [`DESIGN.md`](DESIGN.md).

| Tab | What it does |
| --- | --- |
| Today | The day page. A greeting and one sentence about the day, a calm note when agents need you, then the day's **intention**, up to three tasks in **focus** (tick to finish, with Undo), **rhythms** (habits you tick by tapping), **body** (nourish, hydrate and move as plain-language meters, plus one-tap water), **mind** (mood and journal), and what's been logged so far. After 6 pm, Mind moves up and asks how the day went. |
| Days | Your life a day at a time. A week strip moves between days. Each day has a header and a sentence of totals, its journal as the day's story (intention, words, mood), then entries grouped by time of day, each saying who logged it. Tap an entry for detail, editing or deletion. |
| Inbox | Agent changes awaiting sign-off, grouped by agent session and written as plain sentences with expandable before → after diffs. Approve keeps a change; reject undoes it. **History** shows every change by anyone. The tab badge counts pending changes. |
| Plans | Boards, columns and cards: editing, labels, comments, moves and history. Reads come from the local cache, so they work offline. |
| You | Your name for the greeting, this week compared with last, trends, habits, the library, targets and time zone, connected agents (tokens), sync and sign-out. |

**+** (on Today and Days) opens **Log**: instant water, then a tile each for food, saved items, workouts, body metrics, the journal and custom water.

## Design system

`DESIGN.md` is the locked design language ("Daybook"): principles, vocabulary, colour, type,
space, components, motion, voice and accessibility. Amend it first when the system needs to grow,
then the code in `Relay/DesignSystem/`. Don't style views ad hoc.

- **Theme.swift** holds the tokens:
  - spacing on a 4-pt grid (`Theme.Space`, with `page` for screen margins);
  - radii (`Theme.Radius`);
  - colours, defined in the asset catalog with dark variants: paper (`Canvas`, `Surface`, `SurfaceRaised`, `Hairline`), `Ink` for text and primary buttons, and one ember accent (`AccentColor`);
  - semantic colours: `agent` (iris), `positive` (moss), `warning` (ember), `danger` (brick);
  - type (`Theme.Typo`): New York serif for the reading voice (titles, intention, journal, figures) and SF Pro for everything else;
  - motion (`Theme.animation`, which snaps when Reduce Motion is on);
  - `applyChrome()` for serif navigation titles.
- **`LifeKind`** gives each kind of thing one symbol, one muted hue and its life-area word (Nourish, Hydrate, Move, Measures, Rhythms, Mind, Plans).
- **Daybook.swift** has `DayHeader`, `AgentNote`, `BalanceMeter` and `MoodPicker`.
- **Components.swift** has:
  - `surfaceCard()`, `raisedWell()`, `canvasList()`;
  - `SectionHeader`, `Eyebrow`, `IconBadge`, `ActorTag` ("You" or ✦ agent name), `Pill`, `Chip`;
  - `RowView`, `EntryRow`, `EmptyState`;
  - the `.relayPrimary` (ink) and `.relaySecondary` (raised, or tinted for quick and destructive actions) button styles.
- **Metrics.swift** has `ProgressCapsule`, `TargetBar`, `StatTile` and `DeltaLabel`. There are no rings or gauges.
- **Scaffold.swift** has `ScreenScroll`, `ScreenSection` and `formToolbar`.

The rules: no raw colours, padding values or font sizes in feature code; one primary button per screen; words before numbers; and every place that shows a change says who made it.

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
  MyApp.swift, ContentView.swift   app entry, sign-in gate, tabs, toasts
  DesignSystem/                    tokens, Daybook components, components, metrics, scaffolds
  Core/                            API client, session/OAuth, sync cache, LifeStore (today/days/actions), Keychain, dates, JSON
  Models/                          Codable mirrors of the API's schemas (+ typed log-data accessors)
  Features/                        Today, Timeline (Days tab), Inbox, Tasks (Plans tab), You, QuickAdd, SignIn
```

## Not yet

- **Apple Health import.** The server side is ready: `POST /logs/batch` with `source: "apple_health"` and the sample UUID as `external_id` upserts samples, and `deletes` removes them. The app needs the HealthKit capability, which you add in Xcode under Signing & Capabilities.
- **Offline writes.** Writes currently need a connection. Because every write is already idempotent, they can be queued and replayed later.
- **Widgets and Live Activities** for today's targets and habits.
