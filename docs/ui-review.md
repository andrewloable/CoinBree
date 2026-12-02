# UI review: the mobile app

Reviewed on 1 December 2026 and scored again after the UI foundations epic, version 0.1.0, on an iPhone 17 Pro simulator (402 × 874 points) with
invented demo data, in light, dark and a large system text size (iOS "Accessibility Medium").
The screenshots come from `tool/ui_tour.sh`, which runs `integration_test/ui_tour_test.dart`;
run it again to reproduce them. Android uses the same Material screens; where a finding is
iOS-only it says so.

The goal is at least **95 out of 100 for every view**. The work to get there is in Beads under
the three UI epics (UI foundations, Core screens, Secondary screens), ending with a re-review.

## How a view is scored

Each view starts at 100 and loses points per finding, in six areas:

| Area | Most it can lose | What is judged |
|---|---|---|
| Hierarchy and layout | 25 | The most important thing is the most visible; grouping, spacing, alignment, nothing covered. |
| Accessibility | 25 | Large text without clipping, wrapping or overlap; contrast; screen-reader labels; touch targets of 48 points. |
| Typography and readability | 15 | Sizes and weights, amounts easy to read and compare, no truncated labels. |
| Consistency and conventions | 15 | The same pattern for the same job across screens; platform habits (back, sheets, tabs). |
| States and feedback | 10 | Empty, loading, error and success states say what happened and what to do. |
| Dark mode | 10 | Colours and contrast in the dark theme. |

A deduction is 2 to 3 points for a polish issue, 5 to 8 for a clear problem a user will notice,
and 10 or more for something broken (clipped text, an overlap that hides information).

## Scores

The "1 Dec" column is the first review. "Now" is the latest score from a new tour, scored the
same way: after the UI foundations epic (large text, the accessibility audits, one style for
amounts, the + button only on Home and Transactions, charts that follow the text size) and the
UI core screens epic (Home, the entry sheet, Transactions, Insights), the UI secondary
screens epic (first run, accounts, settings, data and sync screens), and the owner's requests
of 2 December 2026 (a Close button and a lighter entry sheet, overspending on Home, the year
in Insights, categories from names), re-reviewed on 2 December 2026.

Decided by the owner on 1 December 2026: the floating + button stays on Home and Transactions.
It hides while scrolling down; where it sits over the end of the last visible row at rest, no
points are taken off.

| View | 1 Dec | Now | What still costs points |
|---|---|---|---|
| First run: the question | 84 | 96 | Each choice has a line saying what it does. |
| First run: the set-up form | 70 | 95 | A header with back; labelled account type; no counter. |
| Home | 68 | 96 | Summary card with the total's currency, money in and out, and what is left this month or "Over by" in red; no-rate amounts inside the card; account type icons. Headings plain. |
| New entry sheet | 72 | 96 | A Close button; airier: type, amount, name, six name chips, then account, date and category as one row of chips with icons; typing a known name fills its usual category. |
| Edit entry sheet | 74 | 96 | "Edit transaction"; Delete set apart in red with an icon. |
| Transactions | 70 | 96 | Filters from the left edge with icons, Clear first when filtering; a net total on each day header. |
| Insights: by category | 62 | 95 | Tabs in the bar; currency and period chips one row each; dots match the slices. The period row scrolls sideways past "Last 3 months". |
| Insights: by name | 70 | 95 | Same tabs and rows; amounts styled. |
| Insights: income and spending | 60 | 96 | The year so far (money in, money out, saved or overspent), then the chart with legend and value labels, only months with data. |
| Settings | 78 | 96 | No + button; headings in the primary colour; theme switch fits at every text size. |
| Accounts | 76 | 96 | Type icons, styled balances, archived rows marked. |
| Edit account | 68 | 95 | Labelled type, helper in full, actions grouped under Manage; Delete red, or greyed with the reason. |
| Categories | 82 | 96 | Larger colour dots and an edit cue; an action fills blank categories from names after a preview. |
| Currencies and rates | 76 | 95 | An intro on what rates are for; the main currency starred. Space below the short list. |
| Rate dialog | 78 | 95 | The question in full, the field labelled Rate with the main currency beside it. |
| Backup and export | 78 | 96 | Warnings as calm info boxes; full-width buttons. |
| Restore from a backup file | 72 | 96 | Says what a backup holds, what restoring changes, and that a preview comes first. |
| Sync (not linked) | 72 | 96 | What sync is, three facts, and when to use each button. |
| Link this device | 70 | 96 | Three cards, each saying when to use it. |
| App lock | 76 | 96 | Key icon; Lock after as one row with a menu. |
| About | 82 | 96 | A copy button beside the address; nothing opens it. |
| Lock screen | 86 | 95 | Clean and calm in both themes. |
| Home, empty | 66 | 95 | $0.00 card, "Nothing recorded this month", and an invitation with "Add a transaction". |
| Transactions, empty | 70 | 95 | Icon, "No transactions yet" and "Add a transaction". |
| Transactions, no match | 74 | 95 | Icon, "Nothing matches" and "Clear filters" right under it; Clear also first in the filter row. |
| Insights, empty | 64 | 95 | No tabs or chips; an icon, one sentence on what appears here, and "Add a transaction". |
| Transfer entry | 70 | 95 | From and To labelled; what is still missing is a grey hint, not an error. |
| Import from PocketMoney | 72 | 95 | Says what is imported and that running it again adds only what is new. |
| QR code scanner, no camera | 76 | 95 | Icon, message, and the alternative right under it. |
| Restore preview | 78 | 95 | Counts in a card; Done when nothing would change. |
| Add a device | 84 | 96 | The privacy warning boxed with a lock. |

**Average: 95.5** over 31 views, from 73.5. Lowest now: 95. Dark mode is good across the app and loses no
more than 1 to 2 points anywhere. Both audits pass on every view: `test/ui/text_scale_audit_test.dart`
(no clipped, broken or overlapping text at 1.0, 1.5 and 2.0, on Android and iOS) and
`test/ui/accessibility_audit_test.dart` (tap targets, labels and contrast, light and dark).

The tour reaches every view above. Not reached: the first-run "Receiving your data" step,
which needs a second device that is sharing its key; it is a status line and a Back button.
The QR scanner is scored in its camera-unavailable state, which is what a simulator shows.

## What most views share

Fixed by the UI foundations epic:

- Large text broke layouts (segmented buttons, chips, the Transactions filters) and chart text
  ignored the text size.
- Amounts were small, grey and alike for money in and out, with no grouping while typing.
- The + button showed on every tab and covered content.

Fixed by the UI core screens and UI secondary screens epics: labelled pickers with icons,
compact Insights with tabs, at most six name chips, explanations on the sparse screens, and
empty states that offer a way to start.

On Android the screens cannot be photographed: the app blocks screen capture there on purpose
(privacy). Android layouts are covered by both audits, which run every screen as Android and
as iOS.
