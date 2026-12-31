---
type: workflow
title: "Workflow: Registration to Approved Member"
description: End-to-end trace of how a visitor registers, confirms their email through a magic link, triggers a leadership notice, is approved or invited by an admin, receives the approval email, and first reaches the /app member portal.
tags: [onboarding, registration, magic-link, member-approval, invitations, email-notifications, workflow]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-c61de00df69b9aecaee7714e
    resource: repo://lib/mc_emcomm_web/controllers/user_session_controller.ex
  - id: openwiki-source-ba3e6289243cb705a2033dae
    resource: repo://lib/mc_emcomm_web/live/admin_live/member_index.ex
  - id: openwiki-source-01277c06bfa75c8acf6ae92d
    resource: repo://lib/mc_emcomm_web/live/user_live/confirmation.ex
  - id: openwiki-source-01224e938b97f40f4529497b
    resource: repo://lib/mc_emcomm_web/live/user_live/login.ex
  - id: openwiki-source-1a58fc5a326fbcdb86ff6727
    resource: repo://lib/mc_emcomm_web/live/user_live/registration.ex
  - id: openwiki-source-291e64a593dcc1d316bf823a
    resource: repo://lib/mc_emcomm_web/member_auth.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-c29de7890a9b5fbf025b0ac4
    resource: repo://lib/mc_emcomm_web/user_auth.ex
  - id: openwiki-source-4f255826505d5fae0dd240c4
    resource: repo://lib/mc_emcomm/account_merge.ex
  - id: openwiki-source-2eace9aea7c1cbc13e165d8f
    resource: repo://lib/mc_emcomm/accounts.ex
  - id: openwiki-source-96fbceb5bf2216a96b872a24
    resource: repo://lib/mc_emcomm/accounts/scope.ex
  - id: openwiki-source-1b971993aeeff3589f670f7a
    resource: repo://lib/mc_emcomm/accounts/user_notifier.ex
  - id: openwiki-source-4550d620752485f245caab64
    resource: repo://lib/mc_emcomm/accounts/user_token.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-2479dda81c76cb82389badfd
    resource: repo://lib/mc_emcomm/members/member_notifier.ex
  - id: openwiki-source-416e4e1b5d6f34566438bd3e
    resource: repo://lib/mc_emcomm/members/member.ex
  - id: openwiki-source-796369250c8bc504dea5e782
    resource: repo://lib/mc_emcomm/members/membership_audit.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-a181d4cb6e2d594e0edc387f
    resource: repo://test/mc_emcomm/account_merge_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Workflow: Registration to Approved Member

A person becomes a usable member of the portal through two independent gates: **email ownership** (proved by a magic link) and **membership approval** (an admin decision recorded on the member profile). Neither implies the other. A user can confirm their email and log in while still `pending`, and an admin can approve a profile whose email was never confirmed. Only an approved member (or an admin) gets past the `/app` gate; a pending member can reach just their own profile, `/app/profile`, so that it is complete when an admin reviews them.

See [Membership and Accounts](../concepts/membership-and-accounts.md) for the data model, [Permissions and Tiers](../concepts/permissions-and-tiers.md) for what each tier may reach, and [Resend Email and Webhooks](../integrations/resend-email-and-webhooks.md) for how mail is actually delivered.

## Sequence

```mermaid
sequenceDiagram
    actor V as Visitor
    participant Reg as UserLive.Registration
    participant DB as Repo
    participant Acc as Accounts
    participant Mem as Members
    participant TS as TaskSupervisor
    participant Notif as MemberNotifier
    actor L as Leadership holder
    participant Conf as UserLive.Confirmation
    participant Sess as UserSessionController
    actor A as Admin
    participant Idx as AdminLive.MemberIndex
    participant App as /app live_session

    V->>Reg: submit email, name, call sign
    Reg->>DB: Multi insert user then member (pending)
    Reg->>Mem: notify_new_member_registered(user)
    Mem->>TS: start_child delivery task
    TS->>Notif: deliver_new_member_notice
    Notif-->>L: one plain-text email each
    Reg->>Acc: deliver_login_instructions
    Acc-->>V: Confirmation instructions email with magic link
    Reg-->>V: flash, redirect to /users/log-in
    V->>Conf: open /users/log-in/token
    Conf->>Sess: POST /users/log-in with token
    Sess->>Acc: login_user_by_magic_link
    Acc->>DB: set confirmed_at, delete all tokens
    Sess-->>V: session cookie, redirect
    L->>Idx: open /admin/members
    A->>Idx: Approve
    Idx->>Mem: transition_status(member, approved, admin)
    Mem->>DB: lock row, update status plus audit row
    Mem->>TS: start_child approval email
    TS->>Notif: deliver_membership_approved
    Notif-->>V: approval email with log-in URL
    V->>App: GET /app
    App-->>V: dashboard if approved, else redirect to / with flash
```

The diagram shows the self-registration path from signup through first `/app` access; the invite path is described separately below.

## 1. Registration

`McEmcommWeb.UserLive.Registration` (`/users/register`) collects email, full name, and an optional call sign. It validates with a schemaless changeset (email and name required, email must look like `x@y` with no spaces). Already-signed-in visitors are redirected away on mount. When the call sign field is left, a hint (`#registration-callsign-hint`) says whether it is in license records or has expired. It names nobody, never blocks the form, and says nothing when the records could not be checked (see [Call-Sign License Lookup](../integrations/call-sign-lookup.md)).

On `save`, `register/1` first validates every field and looks the email up, so the response does not reveal whether an address already has an account. For a new address it runs an `Ecto.Multi` that inserts the `User` (email only, no password) and then a `Member` through `Member.registration_changeset/2` in one transaction. The member's `status` defaults to `:pending` (`Member.statuses` are `pending approved rejected inactive`). A failure in either insert rolls both back and the form re-renders with errors. A call sign another member already holds is dropped rather than reported. An address that already has an account gets no new rows; its holder is only sent a login link.

Only after a new account's transaction commits does the LiveView do the two side effects, in this order:

1. `Members.notify_new_member_registered/1` (leadership notice, below).
2. `Accounts.deliver_login_instructions/3` with a builder for `/users/log-in/:token` URLs, which stores a `login` email token and sends the mail to the address. The same login-link send is the only effect for an existing account.

It then flashes a message and navigates to `/users/log-in`. The user is **not** logged in by registration.

### Failure behavior

- The account already exists once the transaction returns, so a failed confirmation send must not crash the LiveView. `flash_confirmation_delivery/2` logs the error and shows an error flash telling the user to request a login link from the login page.
- The login page (`UserLive.Login`, `submit_magic`) is the retry path: it always shows the same neutral flash ("If your email is in our system…") whether or not the address exists or delivery fails, so it cannot be used to enumerate accounts.

## 2. New-member notification to leadership

`Members.notify_new_member_registered/1` emails the holders of every `Position` whose `notify_on_new_member` flag is set, provided the holder's member status is `approved`. `list_new_member_notification_recipients/0` returns each user once (distinct, ordered by email) even if they hold several flagged positions.

Properties worth knowing before changing it:

- It is sent at **signup time**, before the address is confirmed, so leadership hears about signups that never confirm. The body says so ("They have not confirmed their email address yet") and links to `/admin/members`.
- Recipients are resolved synchronously, but delivery is run via `Task.Supervisor.start_child(McEmcomm.TaskSupervisor, …)`, so a mail outage cannot fail the registration.
- It is a no-op (returns `:ok`) when the user has no member profile or when no approved holder of a flagged position exists.
- `MemberNotifier.deliver_new_member_notice/3` sends one message per recipient so holders' addresses are not exposed to each other, and keeps sending after a failed delivery, returning every failure as `{recipient_user_id, reason}`. Messages are plain text sent from the configured `:mail_from` address through `McEmcomm.Mailer`.
- `MemberNotifier` builds the `/admin/members` URL itself with verified routes because it is called from context code with no web caller to supply a URL builder.

## 3. Confirmation via magic link

The confirmation email is produced by `UserNotifier.deliver_login_instructions/3`, which chooses wording by state: an unconfirmed user (`confirmed_at: nil`) gets "Confirmation instructions", a confirmed user gets "Log in instructions". Both carry a `/users/log-in/:token` link.

- `UserLive.Confirmation` (`/users/log-in/:token`) calls `Accounts.get_user_by_magic_link_token/1` on mount. An invalid or expired token flashes "Magic link is invalid or it has expired." and redirects to `/users/log-in`. Magic-link tokens are valid for 15 minutes (`UserToken`'s `@magic_link_validity_in_minutes`).
- Merely opening the link does nothing destructive. The page renders a confirm form (unconfirmed user) or a log-in form (confirmed user); clicking sets `trigger_submit`, which makes the browser POST the token to `UserSessionController`. A "stay logged in" button sets `remember_me`.
- `Accounts.login_user_by_magic_link/1` handles three cases: a confirmed user is logged in and the token is deleted; an unconfirmed user without a password is confirmed (`confirm_changeset`) and **all** of their tokens are deleted, including sessions; an unconfirmed user who somehow has a password raises, to block session fixation.
- If the user has TOTP enabled, `UserSessionController` parks the login and sends them to the two-factor challenge before a session is minted.
- `UserAuth.log_in_user/3` redirects to the stored `:user_return_to` path if one exists and otherwise to `signed_in_path/1`, which for a fresh login resolves to `/`.

At this point the user is authenticated but their `Member` is still `pending`. They can edit their own profile, on the website or through the MCP connector, but nothing else opens until an admin acts.

## 4. Admin approval

Admins work in `McEmcommWeb.AdminLive.MemberIndex` (`/admin/members`, behind the `:admin` live_session and its `MemberAuth :require_admin` hook). Pending members are split into a "Pending approval" table with Approve, Reject, and Audit actions; everyone else appears in "All members".

- **Approve** calls `Members.transition_status(member, :approved, actor, nil)`.
- **Reject** opens a reason modal and then submits `do_transition` with a reason. Reasons are required for transitions into `rejected` or `inactive`.
- **Reactivate** (`inactive → approved`) and **Reopen** (`rejected → pending`) use the same function. Reactivate is not offered for the retired profile of a merged account.

`transition_status/4` enforces the legal transition map: `pending → approved|rejected`, `approved → inactive`, `inactive → approved`, `rejected → pending`. It starts from the status in the database, read under a lock on the member's row, not from the one the page shows, because another admin may have decided meanwhile. Anything else returns `{:error, :illegal_transition}`, as does any transition of a merged account's profile; the LiveView flashes "That status change isn't allowed." and reloads the list. A successful transition runs one transaction that updates `members.status` and inserts a `membership_audit` row (from/to status, acting admin, reason). Moving to any status other than `approved` also deletes all of the member's position assignments in the same transaction, which removes any position-derived admin access, clears the admin flag, and vacates net control of any net on the air.

Only after the transaction commits does the code, for transitions to `approved`, load the `User` and start `MemberNotifier.deliver_membership_approved/2` under `McEmcomm.TaskSupervisor`. The email is sent on first approval and on reactivation, never on rejection, and a mail failure cannot undo the already committed transition. It greets the member by name and links to `/users/log-in` (not a one-time token).

### Correcting a mistyped email or call sign

`Members.correct_account/3` lets an admin fix the primary email address or call sign of a member who mistyped them, while the membership is not `approved` or the address was never confirmed (`account_correctable?/1`; a merged account is never correctable). It is reached from the member list (`#correct-account-<id>`) and the `correct_member_account` MCP tool. A new address ends every session and token tied to the old one and has to be confirmed through a login link, an already approved member is sent the invitation there, and one `membership_audit` row records the old and new values.

## 5. Invitation shortcut

The "Invite member" modal on the same page calls `Members.invite_member/2`. It skips the pending stage:

- **New address:** one transaction inserts the `User` (no password, unconfirmed), an `approved` `Member`, and a `membership_audit` row (`pending → approved`, actor = the inviting admin, reason "Invited by an administrator"). Then `MemberNotifier.deliver_invitation/2` is sent in a supervised task. The invitation carries no token, because login links expire quickly; the invitee enters their address on `/users/log-in` and goes through the same magic-link confirmation as above. No leadership notice and no approval email are sent.
- **Address with a `pending` profile:** the existing member is approved through `transition_status/4`, keeping the name and call sign they registered with, and gets the normal approval email.
- **Any other existing account:** refused with "has already been taken"; errors are copied onto the invitation changeset so the form shows them against the field.

## 6. First access to /app

`/app` is a `live_session :member` behind `pipe_through [:browser, :require_authenticated_user]` and the `MemberAuth :require_member` hook.

- An anonymous visit to `/app` is stopped by the plug, which stores the requested path as `:user_return_to` (GET only) and redirects to `/users/log-in`; after login the user lands back on it.
- A pending member's profile has its own `:profile` live session (`MemberAuth :require_profile`); the layout's "My Profile" link shows for pending and approved members.
- For socket navigation the hook repeats the authentication check and then requires `Scope.approved_member?/1` or `Scope.admin?/1`. A confirmed user whose member status is not `approved` is redirected to `/` with "You must be an approved member to access this page."
- Once approved, `/app` shows the dashboard. The layout's user menu shows a "Member Portal" link for any signed-in user.

The gate checks the member status carried on the current scope (`Scope.approved_member?/1` matches `%Member{status: :approved}`), so it is evaluated from the loaded membership rather than from anything stored in the session cookie.

## 7. After onboarding: account merge and leaving

A membership can later change through an account merge, or end when an admin deactivates it.

### Account merge

`McEmcomm.AccountMerge` (driven by `UserLive.EmailClaim`) handles one person who ended up with two accounts. It starts when a logged-in user claims an email address that belongs to another account and follows the link mailed to that address, which proves they can read the mailbox. The logged-in account is the **survivor**; the account that held the address is the **other** one.

- `plan/2` describes the merge for the review page: profile and training items that differ (with a default of "bring over what fills a gap, keep what the survivor already has"), a `blocked: :two_factor` flag, and `gains` (inherited approval, positions, admin flag). Items are only offered when both accounts have a member profile; if the survivor has none, the other profile is adopted wholesale (its `user_id` is moved and an audit row records "Moved from account …").
- `merge/3` runs in one transaction. It validates the add-email token, locks the member profiles and then both user rows, each in id order (so concurrent merges and status changes serialize), re-plans, and refuses with `:invalid` (bad, expired, someone else's token, or the address no longer belongs to another active account) or `:two_factor` (the other account has TOTP on).
- Activity moves to the survivor's profile: attendance, RSVPs, and tactical call signs (only where the survivor has no row for that operation), plus sightings, net check-ins, and nets started or controlled by the other profile.
- The survivor inherits standing: if the other profile is `approved` and the survivor's is not, the survivor becomes `approved` with a `membership_audit` row ("Merged with …"); the other profile's positions move across only if the surviving profile ends up approved, otherwise they are vacated. The admin flag is inherited too.
- Everything the other user authored is re-pointed to the survivor: `membership_audit.actor_user_id`, `Operation.created_by_id`, attachment uploader, `Sighting.user_id`, and the email addresses. Because sightings now record the scanning **user** as well as the member, a merge must update both the member link (activity move) and `sightings.user_id`.
- The other account is deactivated: sessions, login tokens, recovery codes, and OAuth tokens and codes are deleted, and its member profile is set `inactive` with an audit row ("Merged into …") unless already inactive. Files for training records the survivor replaces, and the training files left on the retired profile, are deleted from storage only after the transaction commits.

The other account's row is kept so audit rows keep resolving; a deactivated account cannot use a held session or login link.

### Leaving

A member record is never deleted. An admin moves the member from `approved` to `inactive` with `Members.transition_status/4` (a reason is required), which writes the audit row, vacates positions and net control, and clears the admin flag. If they have a member or admin page open, their next click there redirects them away (see [Permissions and Tiers](../concepts/permissions-and-tiers.md)). The profile, its records and its uploaded files are kept, and `inactive` to `approved` reverses it. While the member is inactive, other members no longer see their email or call sign on sightings; the admin sighting log still does.

See [Privacy and Retention](../operations/privacy-and-retention.md) for retention implications.

## Operational notes and gotchas

- All three membership emails and the confirmation mail are plain text, sent via `McEmcomm.Mailer` from the `:mail_from` config value. In dev the Swoosh local mailbox is mounted at `/dev/mailbox`.
- Membership mail is delivered in supervised tasks. A returned delivery error is logged by user id (`Members.log_delivery_failure/3`) and is not retried; it neither crashes the task nor reaches the request.
- A pending member who never confirms still shows in the admin queue; there is no automatic expiry in this flow.
- Who hears about signups is data, not code: it follows the `notify_on_new_member` flag on positions, so change the flag rather than the notifier.

## Tests

- `test/mc_emcomm/members_test.exs`: transition legality, reasons, audit rows, approval email on first approval and reactivation but not rejection, position vacating on leaving approved, invitation cases (new, pending, duplicate, rollback on duplicate call sign), and recipient resolution for the new-member notice (each holder once, excludes non-approved holders, no-ops).
- `state_invariants_test.exs` (core and web) and `state_race_test.exs`: approval from a stale struct, a merged profile that stays inactive, an admin deactivated with the page open, and an assignment racing a deactivation.
- `test/mc_emcomm/account_merge_test.exs`: plan items and defaults, adoption of a lone profile, two-factor blocking, token refusal, chosen-item copying, training replacement with file purge, activity moves, standing and position inheritance with audit, and re-pointing of authored records including `sightings.user_id`.
- `test/mc_emcomm/member_foreign_keys_test.exs`: what the schema does if a member row is deleted directly: de-linked sightings and check-ins, vacated net control, and refusal for a member who started a net.
- `test/mc_emcomm_web/live/user_live/registration_test.exs`: registration creates an account without logging in, emails flagged position holders, answers an already registered address exactly like a new one (its holder only gets a login link), and drops a call sign another member holds instead of reporting it.
