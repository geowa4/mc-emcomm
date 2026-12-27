---
type: integration
title: Resend Email and Inbound Webhooks
description: How McEmcomm sends mail through Swoosh and Resend (account and membership notifiers, async delivery under TaskSupervisor, failure handling) and how it receives Resend webhooks (manual Svix-style HMAC verification, raw body caching, svix-id dedupe, Inbound.handle_event).
tags: [resend, swoosh, email, webhooks, svix, inbound, security]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-27T00:32:13.457Z
sources:
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-91b4cf076019f5e7fc6dbce5
    resource: repo://config/dev.exs
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-dd8f2a5b6db98b770fc0a0b9
    resource: repo://lib/mc_emcomm_web/controllers/webhook_controller.ex
  - id: openwiki-source-35e7648cdfb7262dbe3eb892
    resource: repo://lib/mc_emcomm_web/endpoint.ex
  - id: openwiki-source-01224e938b97f40f4529497b
    resource: repo://lib/mc_emcomm_web/live/user_live/login.ex
  - id: openwiki-source-be986e8f8e2a129d00d57f1d
    resource: repo://lib/mc_emcomm_web/plugs/cache_raw_body.ex
  - id: openwiki-source-e1522e7f5c0f152963846091
    resource: repo://lib/mc_emcomm_web/plugs/verify_resend_signature.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-2eace9aea7c1cbc13e165d8f
    resource: repo://lib/mc_emcomm/accounts.ex
  - id: openwiki-source-1b971993aeeff3589f670f7a
    resource: repo://lib/mc_emcomm/accounts/user_notifier.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-79a3965501e74ce3e079f9dc
    resource: repo://lib/mc_emcomm/inbound.ex
  - id: openwiki-source-b5c9ee1d6dfc935989d73c77
    resource: repo://lib/mc_emcomm/inbound/webhook_event.ex
  - id: openwiki-source-345bc3fac5161bb00d77e04e
    resource: repo://lib/mc_emcomm/mailer.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-2479dda81c76cb82389badfd
    resource: repo://lib/mc_emcomm/members/member_notifier.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-8a2e67ddcaa7ec2197b7e29e
    resource: repo://test/mc_emcomm_web/controllers/webhook_controller_test.exs
  - id: openwiki-source-206473dedc03332cba902d8b
    resource: repo://test/support/resend_helpers.ex
generated: { by: "claude-code", at: "2026-12-27T00:32:13.457Z" }
---

# Resend Email and Inbound Webhooks

McEmcomm uses Resend in two directions. **Outbound** mail is built with Swoosh and sent through `McEmcomm.Mailer`, which uses the Resend adapter in production. **Inbound** is a single endpoint, `POST /webhooks/resend`. It verifies Resend's Svix-style signatures, dedupes deliveries, and hands events to `McEmcomm.Inbound`. For the account and membership flows that trigger the mail, see [Membership and Accounts](../concepts/membership-and-accounts.md). For wider hardening context, see [Security Hardening](../concepts/security-hardening.md).

## Outbound email

### Mailer and configuration

- `McEmcomm.Mailer` is a bare `use Swoosh.Mailer, otp_app: :mc_emcomm`. The adapter and credentials come from config (`config/config.exs`, `config/runtime.exs`).
- `config/config.exs` sets `Swoosh.Adapters.Resend` with `Swoosh.ApiClient.Req`.
- `config/dev.exs` swaps in `Swoosh.Adapters.Local`, so mail is browsable at `/dev/mailbox`. `config/test.exs` uses `Swoosh.Adapters.Test`.
- In production, `runtime.exs` reads `RESEND_API_KEY` for the adapter and `RESEND_WEBHOOK_SECRET` for webhook verification. Both use `System.fetch_env!`, so a missing value stops boot.
- `MAIL_FROM` overrides the `:mail_from` sender address. It must be on a domain verified in Resend. The default is `contact@example.com`.
- In dev, `RESEND_WEBHOOK_SECRET` is optional. It falls back to a fixed `whsec_` dev secret, and outbound mail stays on the local adapter either way.

### Notifier modules

Two notifier modules build plain-text emails. Each has a private `deliver/3` that builds the `Swoosh.Email`, sets the sender to `{"Monroe County ARES/RACES", mail_from}`, and returns `{:ok, email}` or the mailer's `{:error, reason}`.

| Notifier | Emails |
| --- | --- |
| `McEmcomm.Accounts.UserNotifier` | login (magic link), confirmation, update-email, additional-address confirmation, account-merge instructions, two-factor lock notice |
| `McEmcomm.Members.MemberNotifier` | new-member notice to leadership, membership approved, admin invitation |

Behaviours worth knowing before you change them:

- `UserNotifier.deliver_login_instructions/3` picks the template from account state. An unconfirmed user (`confirmed_at: nil`) gets the confirmation email. A confirmed user gets the magic-link email, sent to the requested address, which defaults to the primary one.
- Additional-address and merge emails go to the address being claimed, not to the user's primary address. `Accounts` chooses between them: no existing owner means additional-address instructions, and an owning account means merge instructions.
- `MemberNotifier.deliver_new_member_notice/3` sends one message per recipient, so position holders' addresses are not exposed to each other. A failed delivery does not stop the others; it returns `{:error, [{recipient_user_id, reason}]}` listing every failure, and `Members` logs each one by user id.
- `MemberNotifier` is called from inside the `McEmcomm.Accounts` and `McEmcomm.Members` contexts, where no web caller can pass a URL builder. It resolves links itself with verified routes (`~p"/users/log-in"`, `~p"/admin/members"`).
- `UserNotifier.deliver_two_factor_locked/3` tells the primary address that wrong two-factor codes locked a login method. It says whether the password or a login link was used, what to do if that was not the member, and links to the login page without a token.
- Invitation emails carry no login token. Login links expire within minutes, so the invitee requests a fresh link from the login page.

### Delivery timing and failure handling

Delivery timing differs between the two notifiers.

- **Membership mail is asynchronous.** `Members` starts each delivery with `Task.Supervisor.start_child(McEmcomm.TaskSupervisor, ...)`. This covers `notify_new_member_registered/1`, the invitation notice, and the approval notice. The supervisor is started in `application.ex`. The comments state the intent: a mail outage must never fail a registration, invitation, or status transition that has already committed. Recipients are resolved synchronously. A missing member profile or an empty recipient list is a no-op returning `:ok`. Inside the task a delivery failure is logged through `Members`' `log_delivery_failure/3` (naming the user by id, never the address) rather than raised, so the task does not crash. It is not retried and the caller never sees it.
- **Account mail returns its result to the caller.** The `Accounts` functions return the notifier's `{:ok, email} | {:error, term}`. In the login LiveView, `submit_magic` always shows the same neutral flash. On `{:error, reason}` it only logs with `Logger.error`, so a delivery failure cannot reveal whether an address is registered.
- **The two-factor lock notice is the exception.** `Accounts` sends it under `McEmcomm.TaskSupervisor` after the count commits, once per streak of locks, and logs a failure by user id. A mail outage can therefore neither undo the lock nor hold up the login page.

## Inbound webhooks

### Request path

```mermaid
sequenceDiagram
    participant R as Resend
    participant E as Endpoint Parsers
    participant V as VerifyResendSignature
    participant C as WebhookController
    participant I as Inbound
    participant T as TaskSupervisor
    R->>E: POST /webhooks/resend
    E->>E: CacheRawBody keeps raw chunks
    E->>V: parsed params plus raw_body
    V-->>R: 401 invalid signature (on failure)
    V->>C: verified conn
    C->>I: record_event(svix_id, type)
    I-->>C: duplicate error
    C-->>R: 200 empty (duplicate)
    I-->>C: ok
    C->>T: start_child handle_event(params)
    C-->>R: 200 empty
```

Verified deliveries are recorded, dispatched to a supervised task and acknowledged with 200. Duplicates are acknowledged without processing.

The router (`router.ex`) scopes `/webhooks` under the `:resend_webhook` pipeline. That pipeline has `plug :accepts, ["json"]` and `VerifyResendSignature`. The session and browser pipelines are not used, because webhooks are authenticated by signature.

### Raw body caching

HMAC verification needs the exact bytes Resend signed, but `Plug.Parsers` consumes the body. `McEmcommWeb.Plugs.CacheRawBody` is installed as the `:body_reader` of `Plug.Parsers` in `endpoint.ex`.

- It only captures requests whose first path segment is `webhooks`. Every other request is read untouched, so no other route pays for the copy.
- Chunks are accumulated as a reversed list in `conn.assigns.raw_body`. A body larger than the reader's `:length` arrives over several `{:more, chunk, conn}` reads, so each chunk is prepended rather than replacing the last.
- The verifier reverses the list and joins it with `IO.iodata_to_binary/1`.

### Signature verification

`McEmcommWeb.Plugs.VerifyResendSignature` implements the Svix scheme by hand. This is deliberate: **do not add a `svix` dependency** (CONTRIBUTING.md, "Inbound webhooks"; `test/project/dependencies_test.exs` refuses it).

1. Exactly one each of `svix-id`, `svix-timestamp` and `svix-signature` must be present.
2. The timestamp must be an integer, and `abs(now - t)` must be at most 300 seconds. Both stale and future timestamps are rejected.
3. The signed content is `"#{id}.#{timestamp}.#{raw_body}"`. The key is the `:resend_webhook_secret` config value with the `whsec_` prefix removed and then base64-decoded. The expected signature is the base64 of HMAC-SHA256.
4. The signature header may hold several space-separated entries. Only entries tagged `v1,` are considered, and anything with another scheme is ignored. Any `Plug.Crypto.secure_compare/2` match passes.
5. Any failure sends `401 "invalid signature"` and halts. The response does not say which check failed, and nothing is recorded.

Because the body is read once and verified before parsing results are used, a tampered body fails the HMAC check. `Base.decode64!` means a malformed configured secret raises instead of silently passing.

### Dedupe and dispatch

`WebhookController.resend/2` takes the `svix-id` header and calls `Inbound.record_event(svix_id, params["type"])`.

- `record_event/2` inserts a `McEmcomm.Inbound.WebhookEvent`. The `webhook_events` table has a unique index on `svix_id`, so any insert error, including a unique-constraint violation, maps to `{:error, :duplicate}`.
- On `{:ok, _}`, the controller starts `Inbound.handle_event(params)` under `McEmcomm.TaskSupervisor` and responds `200` with an empty body at once.
- On `{:error, :duplicate}` it responds `200` with an empty body and does nothing else. This stops Resend from retrying a delivery that was already seen.
- Only the `svix_id`, `event_type` and an insert timestamp are persisted. Email metadata is never stored in the database. `email.received` events carry metadata only. If full content is needed, fetch it from Resend's Receiving API using the event's email id.

Dedupe records the event before processing, so a crash inside `handle_event/1` is not retried by Resend. That is acceptable only while the handler is a no-op.

### Extension point

`McEmcomm.Inbound.handle_event/1` currently returns `:ok` and does nothing. It is where future processing belongs, such as Receiving API fetches or agent workflows. Keep new work idempotent-safe, handle errors inside the task, and keep the controller's fast 200.

## Operations checklist

- Point the Resend webhook at `https://<host>/webhooks/resend`.
- Set `RESEND_WEBHOOK_SECRET` to the `whsec_...` signing secret, along with `RESEND_API_KEY` and `MAIL_FROM`.
- Keep server clocks accurate, because the tolerance is ±300 seconds.

## Tests

- `test/support/resend_helpers.ex` (`McEmcomm.ResendHelpers`) provides `sign_webhook/3`, `signature/4` and `received_event/1`. They sign with the configured secret and build an `email.received` payload. `config/test.exs` fixes the secret to `"whsec_" <> Base.encode64("test-webhook-secret")`.
- `test/mc_emcomm_web/controllers/webhook_controller_test.exs` covers:
  - a valid event, acknowledged and recorded
  - redelivery of the same `svix-id`, recorded once
  - several signatures with one valid
  - a non-`v1` scheme, rejected
  - a wrong secret, a tampered body, a timestamp 301 seconds old, and missing headers, all returning 401 with no event recorded

See [Test Strategy](../testing/test-strategy.md) for the wider approach. Outbound tests use the Swoosh test adapter.
