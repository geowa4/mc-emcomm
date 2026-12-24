---
name: add-liveview
description: Add or move a page or route in the Phoenix app. Use when creating a LiveView, adding a route or live action, or changing who may reach a page.
---

# Add a LiveView or route

Follow `openwiki/workflows/adding-a-liveview-or-route.md`. It covers choosing the
audience and `live_session`, the page itself, search metadata, and the tests for
each gate. It is generated, so where it disagrees with
`lib/mc_emcomm_web/router.ex` or the tests, they win.

If it is not clear who may see the page, ask the user. Do not guess a tier.

These must not be missed:

- **Gate the data as well as the route.** The `live_session` and its plug decide
  who opens the page. The context function decides which records and fields come
  back. Never load a record and hide parts of it in the template. SPEC.md §3 has
  the tiers and §20 says what each may see.
- **`test/mc_emcomm_web/route_policy_test.exs`** fails for a route outside the
  member, admin, and `/dev` paths until it is listed. Listing it is a decision
  about who may reach it, not a formality.
- **`test/mc_emcomm_web/template_contract_test.exs`** fails for a form without an
  id, a reference to an id that does not exist, and an event without a handler.
- **Pointer interactions need an equivalent** that works from the keyboard and
  with a screen reader (SPEC.md §23): a map picker has a latitude and longitude
  form, and drag-and-drop has Move up and Move down buttons.
- **Each gate outcome needs a test**, and so does a public page showing only
  public records.

Then look at the page in a browser with the `run-dev-app` skill. Tests do not run
the JavaScript hooks. Check it as each kind of user who can reach it, with the
keyboard alone, at phone width, and in the light and dark themes.

Update SPEC.md in the same change if the page adds a rule, and finish with
`mix precommit`.
