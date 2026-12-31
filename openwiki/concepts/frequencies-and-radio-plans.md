---
type: domain concept
title: Frequencies and Radio Plans
description: The ICS 217A frequency list administrators keep and the ICS 205 radio plan built from it for each operation - data model, copy-on-add semantics, editing and ordering, member views, and printing.
tags: [frequencies, radio-plans, ics-205, ics-217a, operations, printing]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-01eba2bb730584b725b997f1
    resource: repo://assets/css/app.css
  - id: openwiki-source-75c08d2a72fce85e4ce3f466
    resource: repo://lib/mc_emcomm_web/components/frequency_components.ex
  - id: openwiki-source-fc0a5fdfcd8a76403c5d9d1a
    resource: repo://lib/mc_emcomm_web/live/admin_live/radio_plan.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-dfdf898fb153ded0b2544038
    resource: repo://lib/mc_emcomm/frequencies.ex
  - id: openwiki-source-9345a6dc8bddb8117b68d5f6
    resource: repo://lib/mc_emcomm/frequencies/band.ex
  - id: openwiki-source-281c0edfa9b176bbd5f2bde8
    resource: repo://lib/mc_emcomm/frequencies/frequency.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Frequencies and Radio Plans

`SPEC.md` §35 covers this area. Administrators keep one list of the frequencies the group can use, and build each operation's radio plan from it. The list prints as an ICS 217A (Communications Resource Availability Worksheet) and the plan as an ICS 205 (Incident Radio Communications Plan). Both are for members only; nothing of either appears on a public page.

Related pages: [Operations and RSVPs](operations-and-rsvps.md), [Permissions and Tiers](permissions-and-tiers.md), [Data Model and Persistence](../architecture/data-model-and-persistence.md).

## Pages and access

| Route | LiveView | Who |
|---|---|---|
| `/app/frequencies` | `AppLive.Frequencies` | Approved members and admins |
| `/app/operations/:id/ics-205` | `OperationLive.RadioPlan` (view and print) | Approved members and admins |
| `/admin/frequencies` | `AdminLive.FrequencyIndex` | Admins |
| `/admin/operations/:id/ics-205` | `AdminLive.RadioPlan` (build) | Admins |

The member pages link admins to the matching editor. The member operation page shows a `#radio-plan-link` once the operation has a plan.

## The frequency list

`McEmcomm.Frequencies` owns `McEmcomm.Frequencies.Frequency`. Frequencies are in MHz and are given as a member's radio is programmed, so receive is the repeater's output.

- `McEmcomm.Frequencies.Band` is the only list of bands. The schema, admin form, filters and range check all read it, so adding a band is one line. A band key is stored with each frequency and appears in URLs, so a key in use must not be renamed or removed.
- More than four decimals is refused rather than rounded, because a rounded frequency is a different channel.
- Receive is required except under `:other` (for a trunked talkgroup), and must lie inside its band's range.
- `list_frequencies/0` orders by band, then receive frequency (blank last), then name.
- Deleting one already deleted is not an error.

## Radio plans

There is at most one plan per operation (`operation_radio_plans`, unique on `operation_id`). The functions live in `McEmcomm.Operations`.

- **Created lazily.** Opening the editor saves nothing. The first successful save or the first channel added creates the plan; `ensure_radio_plan/2` inserts with `on_conflict: :nothing`, so two administrators get the same one. A refused save leaves no empty plan behind.
- **Defaults.** The period starts as the operation's window. The preparer is the administrator's member name and call sign, and the time prepared is their browser's clock (`ClientTime`).
- **Channels are copies.** `add_radio_plan_channels/3` copies the frequency's details and its remarks, skips frequencies already on the plan and unknown ids, and appends in list order under a `FOR UPDATE` lock on the plan. Changing or deleting a frequency afterwards never changes a plan; `frequency_id` only marks what is already on it, and is cleared when the frequency is deleted. To pick up a correction, remove the channel and add it again.
- **Plan-only fields.** Zone group, channel number, function, assignment and remarks are the only fields `RadioPlanChannel.changeset/2` casts. They save when the field loses focus, announced in `#radio-plan-status`.
- **Ordering.** Move up and Move down renumber positions under the same lock. A colocated `.MoveFocus` hook keeps keyboard focus on the arrow that was pressed.
- **Stale pages.** An edit to a channel another administrator removed reports that it is no longer on the plan.
- Copying an operation does not copy its plan. Deleting an operation deletes it.

## Band filter and URL state

`FrequencyComponents.band_filter/1` renders a checkbox per band with select all and none. On `/app/frequencies` the choice lives in the `bands` query parameter: none given means all bands, and `bands=none` means none. In the plan editor the filter is socket state, and a frequency selection made under other bands is kept when the filter changes.

## Printing

The forms are HTML with a print stylesheet; a PDF comes from the browser's "Save as PDF".

- The "Print or save PDF" button dispatches `mc:print`, which `assets/js/app.js` turns into `window.print()` because the CSP forbids inline handlers.
- A page containing `.ics-form` prints only the form, on landscape Letter in black on white (`assets/css/app.css`).
- The 217A is hidden on screen and printed 15 rows to a sheet, padded with blank rows. It covers exactly the frequencies shown.
- The 205 is shown on screen and padded to at least 8 rows. Signature and IAP page are left blank for ink. Times print as entered, without a zone.

## Tests

`test/mc_emcomm/frequencies_test.exs`, `test/mc_emcomm/radio_plan_test.exs`, and the LiveView tests `admin_live/frequency_index_test.exs`, `admin_live/radio_plan_test.exs`, `app_live/frequencies_test.exs` and `operation_live/radio_plan_test.exs` under `test/mc_emcomm_web/live/`.
