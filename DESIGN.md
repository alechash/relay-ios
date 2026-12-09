# Design — Relay for iOS: "Daybook"

The locked design language for the app. Every screen follows this file; when the system needs
to grow, amend this file first, then the code in `Relay/DesignSystem/`.

Relay is where a life is kept: what matters today, the rhythms you're building, how your body
and mind are doing, and the plans you're carrying, with AI agents doing most of the writing.
The app should feel like a well-kept daybook that someone else helps you fill in, not like a
dashboard, a task board or a calorie counter.

## Principles

1. **A day, not a dashboard.** Screens read top to bottom like a page. Words come before
   numbers, and numbers before charts. A sentence ("About halfway to your water") beats a gauge.
2. **What matters leads.** The day's intention and focus come first. Habits, body and mind
   follow. Food and water are supporting detail, never the headline.
3. **Agents are collaborators, quietly signed.** Their work appears inline, marked with ✦ and
   the agent's name in iris. Anything that needs you is one calm line ("Claude logged 3 things
   for you to check"), never an alarm.
4. **One gesture for the common case.** Tap to tick, tap again to undo. Long-press for more.
   Forms exist only for detail.
5. **Paper, ink and one ember.** Warm neutral surfaces, ink-coloured text and a single ember
   accent for *now* and *selected*. Each life area keeps its own muted hue, used only in its
   icon and meter.
6. **Honest and calm.** Never invent a number: show "—". No streak guilt and no red unless
   something is actually wrong. An empty day is fine and says so kindly.

## Vocabulary

The app names life areas, not database tables. Use these words in UI copy.

| Area | What it covers | Hue token |
| --- | --- | --- |
| Intention | The day's one line: what would make today good | `ember` (accent) |
| Focus | The few tasks that matter today | `slate` |
| Rhythms | Habits | `teal` |
| Body | Nourish (food), Hydrate (water), Move (workouts), Measures (weight, sleep, HR) | `ochre`, `lake`, `moss`, `rose` |
| Mind | Mood and journal | `plum` |
| Plans | Boards and cards (the "Plans" tab) | `slate` |
| Agents | Anything an agent did | `iris` |

The tabs are **Today · Days · Inbox · Plans · You**.

## Colour

All colours live in `Assets.xcassets`, each with a tuned dark variant. Feature code uses them
only through `Theme`, never by hex or by system colour name.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `Theme.canvas` (Canvas) | `#F6F2EA` | `#12110F` | Behind every screen. Warm paper, never pure white or black. |
| `Theme.surface` (Surface) | `#FFFDF9` | `#1C1A17` | Cards and list rows. |
| `Theme.raised` (SurfaceRaised) | `#EFE9DF` | `#272420` | Wells inside cards, inputs, secondary buttons. |
| `Theme.hairline` (Hairline) | `#E3DBCD` | `#36312A` | 0.5-pt card edges and dividers. |
| `Theme.ink` (Ink) | `#221E19` | `#EFE8DC` | Text and primary buttons. `.secondary` and `.tertiary` derive from it. |
| `Theme.accent` (AccentColor, "ember") | `#B9532B` | `#E8875B` | Today, selection, links, the intention. At most about 5 % of a screen. |
| `Theme.agent` (Iris) | `#6552C8` | `#A497F2` | ✦ agent marks, sign-off. |
| `Theme.positive` (Moss) | `#4F7F3A` | `#8EBE6C` | Done, approved. |
| `Theme.danger` (Brick) | `#B23A2A` | `#E77B68` | Overdue, reject, delete. Only when something is actually wrong. |
| `Theme.warning` | = ember | = ember | Streaks and gentle attention. |

The life-area hues (`ochre #996A14`, `lake #3A78A0`, `moss #4F7F3A`, `rose #AE5470`,
`teal #2B8279` (asset `Spruce`, to avoid clashing with `Color.teal`), `plum #7E5584`, `slate #4C6889`, `iris #6552C8`, plus dark variants) reach
code through `LifeKind.tint`. A hue appears at full strength only on a glyph or a meter fill.
Backgrounds use the hue at 12 % opacity at most.

## Typography

Two families, both system fonts, so Dynamic Type works everywhere:

- **Display: New York** (`Font.Design.serif`), always roman and never italic. Use it for screen
  titles, the day header, section titles, the intention, journal text and hero figures. It is
  the reading voice.
- **Text: SF Pro.** Use it for rows, labels, buttons, captions and numbers in rows (with
  `monospacedDigit()`).

| Role | Token | Spec |
| --- | --- | --- |
| Day / screen header | `Theme.Typo.display` | largeTitle, serif, bold |
| Hero figure | `Theme.Typo.figure` | title, serif, semibold |
| Section title | `Theme.Typo.sectionTitle` | title3, serif, semibold |
| Intention / quote | `Theme.Typo.statement` | title3, serif, regular |
| Journal / reading | `Theme.Typo.reading` | body, serif, regular |
| Row title | `Theme.Typo.rowTitle` | body, medium |
| Row subtitle | `Theme.Typo.rowSubtitle` | subheadline |
| Stat in a row | `Theme.Typo.metric` | headline, monospaced digits |
| Caption | `Theme.Typo.caption` | caption |
| Eyebrow | `Eyebrow` | caption, semibold, uppercase, +0.6 tracking, secondary ink |

No fixed point sizes outside icons. Never italic in headings.

## Space and shape

- **Spacing:** a 4-pt grid (`Theme.Space`): xxs 2 · xs 4 · s 8 · m 12 · l 16 · xl 24 · xxl 32.
- **Gaps:** screen side margins use `Theme.Space.page` (20). The gap between sections is
  `xxl` (32); inside a section, `s` to `m`.
- **Radii:** cards 20 (`Theme.Radius.card`), inner tiles and wells 12, chips and buttons are
  capsules. Corners are always continuous.
- **Elevation:** flat. Cards are separated by tone and a hairline, not shadow. Only floating
  layers (the toast) cast a shadow.
- **Boxes:** hairlines over boxes. Group rows in one card with inset `RowDivider`s; never nest
  a card inside a card.

## Components

Each element has one job and one look. They live in `Relay/DesignSystem/`.

| Component | Rule |
| --- | --- |
| `DayHeader` | Eyebrow date, serif display title, and one sentence that reads the day. Every top-level screen starts with a header in this shape. |
| `ScreenSection` / `SectionHeader` | Serif section title, an optional quiet detail, and an optional "See all ›" link in ember. |
| `surfaceCard()` | The one container. Surface fill, hairline edge, 20 radius. |
| `RowView` / `EntryRow` | Icon, title and subtitle, with trailing time or value. A row is always fully tappable. |
| `IconBadge` | An area glyph on a 12 % tint square. Use it only in lists that mix kinds; single-kind lists use none. |
| `Chip` | A choice. Selected is filled with ink (paper text); unselected is a surface with a hairline. An area tint colours only the chip's glyph. |
| `Pill` | A state or count, tinted 14 %. Never interactive. |
| `ActorTag` | "✦ Name" in iris for agents, "You" in secondary ink for the user. Shown wherever a change is shown. |
| `AgentNote` | The one-line "your agents need you" prompt: an iris ✦, a sentence naming the agent ("Claude made 3 changes for you to check"), a chevron, on an 8 % iris wash. It is the only way agent attention is surfaced on Today. |
| `BalanceMeter` | Label, plain-language status ("About halfway"), the value with its target, and a thin bar in the area hue. Replaces rings and gauges. |
| `StatTile` | An eyebrow, a serif figure and a caption, in a raised well. Used for comparisons (This week, Trends). |
| `MoodPicker` | Five faces with words (Low · Meh · Okay · Good · Great). Tap to set; tap the same face to clear. Saving is silent. |
| Primary button | Ink fill, paper text, capsule, full width. **One per screen.** |
| Secondary button | Raised fill, ink text, capsule. |
| Quick button | Area tint at 13 %, area text ("+250 ml"). Only for one-tap logging. |
| Destructive | Brick text. It gets a confirmation only when it can't be undone. |
| `EmptyState` | Three beats: what's empty, why it matters, one action. |
| `ToastBanner` | A floating capsule with Undo. Only for effects that leave the screen. |

## Motion and feedback

- **Silent success.** If the result is visible (a tick, a moved card, a filled meter), show no
  toast. Toasts are for effects that leave the screen (a sheet closed after logging) and for
  undoable removals. Every toast offers Undo when an undo exists.
- **Optimistic.** Ticks, moods and moves update at once, roll back on failure and surface the
  error.
- **Animation:** `Theme.spring` (0.35 s, damping 0.85) for state changes. Use
  `.contentTransition(.symbolEffect(.replace))` for glyph toggles. No bounces, no looping
  motion, no animated entrances on scroll.
- **Reduce Motion:** when on, `Theme.animation` returns nil, so changes snap.
- **Haptics:** `.success` when something completes (tick, log, approve), `.selection` for
  choices, a medium impact for reject or delete. Navigation has no haptics.

## Voice

- **Person:** second person, calm, specific. Sentence case everywhere. No exclamation marks.
- **Buttons are verbs:** "Log water", "Approve 3", "Write", "Set intention". Never "OK",
  "Submit" or "Done!".
- **Greetings:** follow the time of day ("Good morning", "Good evening"), plus your name when
  you've set one in You.
- **Agents:** named by name ("Claude logged lunch"), or "your agents" when there are several.
- **Errors:** what happened, why, what to do. Never "Oops".
- **Typography:** curly quotes ("like this"), the en dash for ranges (10–20), the ellipsis
  character (…), and a space before units (250 ml).

## Screen patterns

- **Today:**
  1. `DayHeader`.
  2. `AgentNote`, when needed.
  3. Intention.
  4. Focus.
  5. Rhythms.
  6. Body: Nourish / Hydrate / Move as `BalanceMeter`s plus quick water.
  7. Mind: mood and journal.
  8. So far today: the feed.

  After 6 pm, Mind moves up under Focus and asks "How did today go?".
- **Days:** a week strip, then the day's header and its sentence, then the journal as the
  day's story, then the totals sentence, then entries by time of day.
- **Inbox:** one summary with the screen's single primary action (Approve all). Then a card
  per agent session, each change as a sentence with an expandable diff.
- **Plans:** board chips, then columns as sections of rows. Done columns stay collapsed.
- **You:** profile and name, This week, then grouped links: Tracking · Agents · App.
- **Sheets:** a title, the fewest fields that do the job, and a confirm in the toolbar.

## Accessibility

- Dynamic Type works everywhere. Layouts wrap at accessibility sizes.
- Touch targets are at least 44 pt.
- Never colour alone: state always has a glyph or a word too.
- Rows combine into one VoiceOver element with a value ("Water, 1,250 of 2,500 ml").
- Text contrast is at least 4.5:1 on canvas and surface in both modes.

## Don'ts

- Rings, gauges, confetti, streak-loss warnings or red badges for normal states.
- Raw `Color.orange`-style system colours, hex values, fixed font sizes or magic paddings in
  feature code.
- More than one primary button per screen.
- Italic headings, emoji in headings, or exclamation marks.
- Cards inside cards, or shadows on cards.
- Invented numbers or placeholder data presented as real.
