---
type: concept
title: Membership, Accounts, Two-Factor and Account Merge
description: How McEmcomm models users versus members, the audited membership state machine, leadership positions, registration and invitation, magic-link/password/TOTP login, sudo mode, multiple emails with account merge, the member directory, and why members are deactivated rather than deleted.
tags: [membership, accounts, authentication, two-factor, account-merge, directory, positions]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-c61de00df69b9aecaee7714e
    resource: repo://lib/mc_emcomm_web/controllers/user_session_controller.ex
  - id: openwiki-source-c17e2f61ed4db0e55e6e1c89
    resource: repo://lib/mc_emcomm_web/live/app_live/directory.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-b4635cd465bacd2a35224d8d
    resource: repo://lib/mc_emcomm_web/live/user_live/email_claim.ex
  - id: openwiki-source-01224e938b97f40f4529497b
    resource: repo://lib/mc_emcomm_web/live/user_live/login.ex
  - id: openwiki-source-1a58fc5a326fbcdb86ff6727
    resource: repo://lib/mc_emcomm_web/live/user_live/registration.ex
  - id: openwiki-source-7c1502762784f74478b88d46
    resource: repo://lib/mc_emcomm_web/live/user_live/settings.ex
  - id: openwiki-source-f38f5d25decc651f6f196222
    resource: repo://lib/mc_emcomm_web/live/user_live/two_factor_challenge.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-c29de7890a9b5fbf025b0ac4
    resource: repo://lib/mc_emcomm_web/user_auth.ex
  - id: openwiki-source-4f255826505d5fae0dd240c4
    resource: repo://lib/mc_emcomm/account_merge.ex
  - id: openwiki-source-2eace9aea7c1cbc13e165d8f
    resource: repo://lib/mc_emcomm/accounts.ex
  - id: openwiki-source-d4540d564faa5548676b6803
    resource: repo://lib/mc_emcomm/accounts/email_claim.ex
  - id: openwiki-source-3d4edb0007f3e249db343d3e
    resource: repo://lib/mc_emcomm/accounts/recovery_code.ex
  - id: openwiki-source-96fbceb5bf2216a96b872a24
    resource: repo://lib/mc_emcomm/accounts/scope.ex
  - id: openwiki-source-fb5a211c908f2ebf90f34035
    resource: repo://lib/mc_emcomm/accounts/two_factor_throttle.ex
  - id: openwiki-source-22d9619dbd9ffbc1d1e28f1a
    resource: repo://lib/mc_emcomm/accounts/user_email.ex
  - id: openwiki-source-4550d620752485f245caab64
    resource: repo://lib/mc_emcomm/accounts/user_token.ex
  - id: openwiki-source-416a374992ad94204d3db054
    resource: repo://lib/mc_emcomm/accounts/user.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-796369250c8bc504dea5e782
    resource: repo://lib/mc_emcomm/members/membership_audit.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-8526813f2b1e26f7dcab1d68
    resource: repo://test/mc_emcomm_web/controllers/user_session_controller_test.exs
  - id: openwiki-source-a181d4cb6e2d594e0edc387f
    resource: repo://test/mc_emcomm/account_merge_test.exs
  - id: openwiki-source-8552b20f6d4a78456ea108f5
    resource: repo://test/mc_emcomm/member_foreign_keys_test.exs
  - id: openwiki-source-20e5af8cbe5e70d17cb54a6e
    resource: repo://test/mc_emcomm/state_race_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Membership, Accounts, Two-Factor and Account Merge

McEmcomm keeps two separate records per person. A **user** (`users`, `McEmcomm.Accounts`) is the login identity: email, optional password, TOTP state, admin flag. A **member** (`members`, `McEmcomm.Members`) is the ARES/RACES profile: name, call sign, status, positions. A member points at its user through `user_id`; the schema allows a user without a member, so code must handle a missing profile, but registration and invitation always create both, and `Release.promote_admin/1` refuses an account that has no profile (`{:error, :no_profile}`). Authorization tiers built on these records are covered in [Permissions and Tiers](permissions-and-tiers.md); table-level details are in [Data Model and Persistence](../architecture/data-model-and-persistence.md); the human-facing approval flow is in [Member Onboarding and Approval](../workflows/member-onboarding-and-approval.md).

## Membership state machine

`Members` owns the status field (`pending`, `approved`, `rejected`, `inactive`) and the only legal transitions, held in `@legal_transitions` and exposed via `Members.legal_transitions/0`.

```mermaid
stateDiagram-v2
    [*] --> pending: self registration
    [*] --> approved: admin invitation
    pending --> approved: approve
    pending --> rejected: reject, reason required
    rejected --> pending: reopen
    approved --> inactive: deactivate, reason required
    inactive --> approved: reactivate
```

Caption: legal membership transitions; every edge is admin-only and writes a `membership_audit` row. The two entry arrows are creation paths, not transitions.

Key properties of `Members.transition_status/4`:

- **Admin-only, audited, atomic.** The status update, the `MembershipAudit` insert (`from_status`, `to_status`, `actor_user_id`, `reason`, `inserted_at`) and everything that ends with approval run in one `Repo.transact`, holding a lock on the member's row. The transition starts from the status in the database, not from the one in the caller's struct, because another admin may have decided since the page was loaded. Callers are the admin members page (`AdminLive.MemberIndex`) and the MCP tools `approve_member` and `transition_member`; the function trusts its caller to have checked admin rights.
- **Illegal edges** return `{:error, :illegal_transition}`. The admin LiveView passes the target as a string so it is validated against the transition map before it is ever turned into an atom.
- **A merged account's profile stays `inactive`.** `transition_status/4` answers `{:error, :illegal_transition}` for the profile of a deactivated user, since nobody can log in to it, and the members page offers no Reactivate button there.
- **Reason required** when moving to `rejected` or `inactive`: enforced by `MembershipAudit.changeset/2` (the failure surfaces as a changeset error). There is no separate up-front predicate (the former `Members.reason_required?/1` was removed as unused); the audit changeset is the single place the rule lives.
- **Leaving `approved` clears `users.is_admin`** in the same transaction (`end_approval/1`), because administrators are approved members. Position-derived admin access lapses on the same edge.
- **Leaving `approved` vacates every position** the member holds, in the same transaction, which also removes any position-derived admin access.
- **Leaving `approved` vacates net control** of any net on the air (`Net.release_net_control/1`); the open net pages are told after the commit.
- **Approval email.** Reaching `approved` (first approval and reactivation alike) sends `MemberNotifier.deliver_membership_approved/2` from a task under `McEmcomm.TaskSupervisor` after commit, so a mail outage never fails the transition.
- `list_audit_for_member/1` returns the audit trail newest first.

Account correction and account merge also write audit rows (see below), using the same table but bypassing `transition_status/4`.

## Positions

Positions (`positions`: `name`, unique `sort_order`, `grants_admin`, `notify_on_new_member`) are single-holder leadership roles; a member can hold several, and a member with none is ordinary.

- **Only approved members may gain positions**: `update_member_positions/2` and `assign_position/2` return `{:error, :not_approved}` otherwise. Both work from the member's locked row, so an assignment racing a deactivation leaves the member with no position. Removal is always allowed.
- **Single holder**: assigning a position deletes other members' `member_positions` rows for it in the same `Multi` (a takeover).
- `holds_admin_position?/1` is true when a held position has `grants_admin`. `Accounts.Scope.for_user/1` consults it only for approved members, so admin access follows the position: it appears on assignment and disappears on vacate, reassign, or leaving `approved`. `Scope.admin?/1` is true for the `users.is_admin` flag **or** a position-derived grant.
- `delete_position/1` refuses a held position with `{:error, :position_held}`; `reorder_positions/1` renumbers to 1..n in a transaction, first shifting rows by 1,000,000 to avoid transient unique-index violations, and returns `{:error, :stale}` if the id list is not exactly the current set.
- `list_positions/1` powers the public About page (vacant positions still listed; only approved holders by default, `holders: :all` for the admin page). `search_members_by_call_sign/1` (approved only, max 10, `ILIKE` with escaped wildcards) feeds position assignment.
- `notify_on_new_member` flags the positions whose approved holders get the signup notice (see registration).

## Registration and invitation

**Self-registration** (`UserLive.Registration`): a schemaless form (email, name, optional call sign). Every field is validated before the email is looked up, so the answer is the same whether or not the address already has an account. A new address inserts the `users` row and a `pending` `members` row in one `Multi` (`Member.registration_changeset/2`; call signs are trimmed, uppercased, max 16). A call sign another member already holds is dropped rather than reported, for the same reason. While the form is filled in, a hint says whether the call sign is in license records; it never blocks registration (see [Call-Sign License Lookup](../integrations/call-sign-lookup.md)). An address that already has an account gets no new rows: its holder is only sent a login link. After a new account commits:

1. `Members.notify_new_member_registered/1` emails each approved holder of a `notify_on_new_member` position, once each even with several flagged positions, with separate messages so addresses are not exposed to each other. Recipients are resolved synchronously, delivery runs under `McEmcomm.TaskSupervisor`, and an empty recipient list is a no-op. Leadership hears about every signup, including ones that never confirm their email.
2. `Accounts.deliver_login_instructions/3` sends the confirmation magic link. For an unconfirmed user `UserNotifier` sends the confirmation variant. If delivery fails the account still exists and the flash tells the user to request a login link later (the LiveView must not crash on a mail outage).

**Invitation** (`Members.invite_member/2`, admin-only; used by the admin UI and the `invite_member` MCP tool): validates through `change_invitation/1`, then:

- If the email already has a **pending** profile, it is approved through `transition_status/4` (member keeps the name and call sign on their profile and gets the normal approval email).
- If the email already has any other account, the error is "has already been taken" on the invitation changeset.
- Otherwise, one `Multi` creates a password-less, unconfirmed user, an `approved` member, and a `membership_audit` row (`pending -> approved`, reason "Invited by an administrator", actor = the admin). `MemberNotifier.deliver_invitation/2` is sent after commit, with no token in the mail (login links expire in minutes; the invitee requests one from the login page). Leadership is not notified for invitations.

The invitee still has to prove mailbox ownership via a login link before a session exists.

## Account correction

`Members.correct_account/3` lets an administrator fix a mistyped primary email address or call sign without the emailed proof the member would give (`SPEC.md` §4). The members page and the `correct_member_account` MCP tool call it.

- **Who is correctable** (`account_correctable?/1`): any member who is not `approved`, or an approved member who never confirmed their address. An approved member with a confirmed address is refused with `{:error, :not_correctable}`, so an administrator cannot take over an account in use, and so is the retired profile of a merged account. The check is made on rows locked in the transaction (profile first, then user, the order a merge uses).
- **A new address** goes through `Accounts.replace_unproven_email/2`, which ends every way in through the old one: password, sessions, emailed links, and connector tokens and authorization codes. Two-factor stays, and the old address is not kept. The new address must be confirmed by a login link.
- **A blank call sign** clears it, freeing it for another profile.
- Each correction writes one `membership_audit` row with equal from and to status naming the old and new values; a correction that changes nothing writes nothing. An approved member whose address changed is sent the invitation email at the new one.

## Login, sessions and sudo mode

Both login methods post to `UserSessionController.create/2` and converge on `complete_login/6`, which also carries how the login began (`:password` or `:magic_link`):

- **Magic link**: `Accounts.deliver_login_instructions/3` stores a hashed `login` token (SHA-256 of 32 random bytes; the raw token is only in the email) valid 15 minutes. `UserLive.Login` always answers with the same neutral flash and only sends mail if `Accounts.get_user_by_email/1` finds a user; delivery errors are only logged. The link opens `UserLive.Confirmation`, which posts the token back to the controller. `login_user_by_magic_link/1` covers three cases: confirmed user (token deleted, logged in); unconfirmed user without password (confirmed, **all** tokens deleted including sessions); unconfirmed user *with* a password raises, to prevent session fixation. The token must be sent to the user's current primary or an additional address (`sent_to` check), and deactivated users never match.
- **Email + password**: `get_user_by_email_and_password/2` (Argon2, with `no_user_verify` timing equalisation). Failure gives the same "Invalid email or password" flash for unknown and wrong-password alike. Passwords are 12-72 characters.
- **Lookup**: `Accounts.get_user_by_email/1` is the single way to resolve an email to a user. It matches the primary address or any `users_emails` row and excludes deactivated accounts; login, password login, add-email flow, merge locking, and release tooling all use it, so an additional address behaves exactly like the primary one for authentication.
- **Sessions**: `UserAuth.log_in_user/3` renews the session (fixation protection), inserts a `session` token (valid 14 days, reissued after 7), and optionally writes a signed, `Secure`-in-HTTPS remember-me cookie. Changing the password deletes every token for the user, disconnects their LiveViews, and clears the count of wrong two-factor codes that followed the old password. On the settings page a magic-link-only account sees "Set Password" with no current-password field; once a password exists the form asks for the current one and only verifies it on submit (per-keystroke validation checks shape only, to avoid Argon2 work).

**Sudo mode.** `Accounts.sudo_mode?/2` is true when `authenticated_at` (carried on the session token) is within a window; default 20 minutes. The `:require_sudo_mode` hook on `UserLive.Settings` and `UserLive.TwoFactor` uses 10 minutes to mount the page, and each sensitive event handler (email change, add/remove/make-primary email, password, TOTP enroll/disable/regenerate) re-asserts `true = Accounts.sudo_mode?(user)` with the 20-minute default. Re-authentication goes through the normal login page, which is read-only for the current email while logged in. `UserLive.EmailClaim` is deliberately not behind sudo mode, because the link only works from the account that requested it and asking for the link was already sudo-gated; it lands on settings only if the user is still within 10 minutes, else on `/`.

## Two-factor authentication (TOTP)

Enrollment (`UserLive.TwoFactor`, sudo-gated): `generate_totp_secret/0` (NimbleTOTP) is held only in the LiveView until the user confirms a code with `enable_totp/3`. That call persists the secret, sets `totp_confirmed_at`, sets `totp_last_used_at` to now so the enrollment code cannot be replayed at login, and replaces the recovery codes with a new batch of eight. Only SHA-256 hashes are stored (`RecoveryCode`); plaintext is shown once, format `xxxx-xxxx-xxxx-xxxx`. `disable_totp/1` clears the secret and deletes all recovery codes; turning TOTP on or off also clears both throttle counts; `regenerate_recovery_codes/1` requires TOTP to be on. There is deliberately no `cast` path for any TOTP field.

Login challenge flow:

```mermaid
sequenceDiagram
    participant B as Browser
    participant SC as UserSessionController
    participant UA as UserAuth
    participant CH as TwoFactorChallenge LV
    participant AC as Accounts
    B->>SC: POST /users/log-in (password or magic link)
    SC->>AC: totp_enabled? for user
    SC->>UA: challenge_two_factor parks pending map in session
    UA-->>B: redirect /users/two-factor
    B->>CH: enter code, phx-trigger-action
    CH->>SC: POST /users/two-factor
    SC->>UA: fetch_pending_two_factor
    SC->>AC: verify_two_factor with the primary factor
    alt valid
        SC->>UA: clear pending, log_in_user
    else login method locked
        SC-->>B: back to the challenge, login still parked
    else invalid
        SC->>UA: fail_pending_two_factor, retry or discard
    end
```

Caption: a TOTP user's primary factor only parks the login; the session is minted solely by `verify_two_factor/2`.

Invariants:

- **TOTP is verified in exactly one place**: `UserSessionController.verify_two_factor/2` (route `POST /users/two-factor`). The challenge LiveView only collects the code and posts it, because a LiveView cannot set cookies. Nothing else should call `Accounts.verify_two_factor/3` or mint a session for a TOTP user.
- The parked login (`:pending_two_factor` in the signed, not encrypted, session cookie) holds only user id, remember-me, flash text, how the login began, a timestamp, and an attempt counter. It expires after 10 minutes and is discarded after 5 failures (`{:locked, conn}` bounces to the login page). That counter bounds one parked login; the limit that holds across cookies is the per-account lock below.
- `Accounts.verify_two_factor/3` treats exactly six digits as TOTP and anything else as a recovery code. A TOTP code is accepted at most once: `NimbleTOTP.valid?` is called with `since: totp_last_used_at`, which is then updated, with the user's row locked in between so two requests cannot both spend it. A recovery code is spent with a single `update_all ... where used_at is nil`, so concurrent requests cannot both succeed; input is case- and dash-insensitive. A recovery-code login reports the remaining count.
- The password-change re-login uses `:skip_two_factor` (user is already authenticated and in sudo mode); every other `create/2` path uses `:require_two_factor`.
- **Per-account lock** (`Accounts.verify_totp/3`, `Accounts.TwoFactorThrottle`, SPEC.md §9.3). Wrong authenticator codes are counted in `users_two_factor_throttles`, one row per account and primary factor.
  - The fifth wrong code in a row locks that login method for 15 minutes. Each wrong code after a lock expires doubles the next one, up to 24 hours.
  - During a lock every authenticator code is refused unchecked, and refusals do not extend it. The login stays parked, so a recovery code still finishes it: recovery codes are 80-bit random values, and neither count nor wait.
  - Password and magic-link logins are counted apart, so somebody who knows only the password cannot keep the member out of the magic link.
  - The count is made under the lock on the user's row, so parallel guesses are each counted. A wrong code must *commit*: `verify_totp/3` returns the outcome as a value from its transaction, because an error would roll the count back.
  - A right code clears the count of its own login method only.
  - The code that starts a streak emails the account once (`UserNotifier.deliver_two_factor_locked/3`), under `McEmcomm.TaskSupervisor`. Wrong passwords are neither counted nor mailed about.
- The pending-login challenge does not renew the session, so a sudo re-authentication keeps the user logged in and preserves `:user_return_to`.

## Multiple emails and account merge

A user has one primary `users.email` and any number of verified `users_emails` rows. Account mail goes to the primary; any address can log in. A pending address lives only as an `add_email` token (24-hour validity, shorter than the 7-day email-change token because following it can merge accounts) until it is confirmed.

Adding an address:

1. `change_user_additional_email/2` rejects only an address the user already has (case-insensitive). An address belonging to someone else is **not** a validation error.
2. `deliver_additional_email_instructions/3` inserts the token and mails the target address. If `get_user_by_email/1` finds an owner it sends the merge-warning variant; otherwise the plain confirmation. The caller cannot tell which, and `UserLive.Settings` shows the identical flash ("A confirmation link has been sent to ...") either way, so the form cannot be used to discover which addresses have accounts (**add-email response parity**). `UserEmail.changeset/2` keeps this property by validating only the address shape and deliberately not reporting ownership by another account; only the insert itself refuses an address held by another account (`Accounts.EmailClaim`).
   If delivery fails, `UserLive.Settings` logs the failure by user id and shows a generic error ("The confirmation email could not be sent. Please try again later."), which also reveals nothing about ownership.
3. The link lands on `UserLive.EmailClaim`. `fetch_email_claim/2` requires the token to belong to the **logged-in** user. `confirm_additional_email/2` adds an unowned address and spends the token; for an address held by another account it returns `{:merge, other_user}` and leaves the token for the merge.
4. `make_email_primary/2` swaps addresses (old primary becomes additional); `remove_user_email/2` cannot remove the primary.

Changing the primary address through the settings form is a separate, token-based flow: `deliver_user_update_email_instructions/3` mails a link to the new address, opening it makes `UserLive.Settings` call `Accounts.update_user_email/2` on mount and redirect to `/users/settings`, and a delivery failure leaves the email unchanged with an error flash.

### Merge mechanics (`McEmcomm.AccountMerge`)

The logged-in account is the **survivor**; the account that held the address is the **other**. `plan/2` computes what the review page shows: per-item choices (profile fields, capabilities, courses, certifications, each with `mine`/`theirs`/default where default fills gaps and keeps the survivor's data), whether the survivor would adopt the other's profile, and what standing it gains (approval, positions, admin). `merge/3` then runs everything in one `Repo.transact`:

1. Verify the token via `Accounts.fetch_email_claim/2` and resolve the other account with `get_user_by_email/1`.
2. Lock the member profiles, then both user rows `FOR UPDATE`, each in id order, so concurrent merges and status changes serialize; either row missing or deactivated yields `:invalid`.
3. **Refuse if the other account has TOTP** (`blocked: :two_factor`, result `{:error, :two_factor}`). An account protected by two-factor is never absorbed: reading its mail is not enough to log in to it, so it is not enough to merge it.
4. Profiles: if the survivor has no member profile the other's is re-pointed to the survivor (with an audit row noting the move). Otherwise ticked profile fields are copied (the other profile releases a unique call sign first), ticked training records replace the survivor's own for the same item, activity moves (attendance, RSVPs and planned tactical call signs, the per-operation rows in `operation_tactical_call_signs`, keep the survivor's row where both profiles have one and the other's stays behind on the retired profile; sightings' `member_id`, net check-ins, started/controlled net sessions always move), an approved status and positions are inherited (positions are vacated if the survivor ends non-approved), and the other profile is set `inactive` with audit rows (`Merged with` / `Merged into`).
5. Account: authored records (audit `actor_user_id`, operation creator, attachment uploader, and `sightings.user_id`, the visitor account that recorded each sighting) and email rows are re-pointed; the other's session/login tokens, recovery codes and OAuth tokens/authorization codes are deleted; `User.deactivate_changeset/2` drops its password and admin flag, sets `deactivated_at` and `merged_into_id`, and replaces its primary address with a `merged-user-<id>@deactivated.invalid` placeholder, then the old primary address is inserted as a survivor additional address. The survivor inherits the admin flag, and `Members.ensure_approved/2` makes its profile approved too, since administrators are approved members.
6. After commit, files of replaced training records, and the training files of the retired profile, are purged from storage. The retired profile keeps its name for history but loses its home location (address and point), emergency contact fields and files (`erase_retired/1`); `EmailClaim` disconnects the other account's LiveViews using the returned expired tokens and does a full redirect to rebuild the scope.

The row is kept so audit rows keep resolving. Deactivated users are filtered out of `get_user_by_email/1`, session lookup, and magic-link lookup, so a merged account cannot log in with leftover credentials. Merging cannot be undone.

## Member directory

`AppLive.Directory` (`/app/directory`, inside the `:member` live session, so approved members and admins only) shows approved members on a map and in a paged list. The search (`q`), order, and page live in the URL, and defaults are omitted from it.

`Members.list_directory/1` is deliberately narrow:

- Approved members only by default; other statuses are for admins and the caller must have checked that. The select returns only `id`, `user_id`, `name`, `call_sign`, `license_class`, `qth_point`, `status`, plus positions and a `user` carrying only `id` and `email`.
- Search (trimmed, capped at 100 characters, escaped `ILIKE`) matches name, call sign, or **primary** email. Additional emails are not searched, because a match would reveal one.
- Sort by name or call sign, either direction; call signs sort nulls last; `id` breaks ties so ordering is stable and can use the partial `members_directory_name_index`. Unknown sort or direction falls back to defaults. 25 per page; a page past the end returns the last page.
- `list_directory_locations/1` returns every approved matching member with a `qth_point`, unpaged, for the map.
- `nearest_members/2` reuses the same approved-only query to rank members by `ST_Distance` (geography, meters) from a point, ties broken by name then id, default limit 10. Each result carries only `id`, `name`, `call_sign` and `qth_point`, and the answer includes `unlocated_count`, the approved members with no home location who could not be ranked. `Net.nearest_for_operation/3` falls back to it when no net on the air is assigned to the operation, for both the operation page and the `nearest_stations` MCP tool.

## Leaving: deactivation, not deletion

The application has no way to delete a member record. A member who leaves is moved from `approved` to `inactive` through `Members.transition_status/4`, which vacates their positions and net control, clears the admin flag and keeps the profile, its records and its uploaded files, so it can be reversed. Account merge is the one path that erases personal details, from the retired profile.

The schema still defines what a direct row delete would do, and `test/mc_emcomm/member_foreign_keys_test.exs` pins it: sightings and net check-ins are de-linked (a check-in keeps its call sign text), net control is vacated, and the database refuses to delete a member who started a net (`net_sessions.started_by_member_id` is `on_delete: :nothing`).

## Operations and extension points

- Admin flag: `User.admin_changeset/1` has no cast path; it is set via `Accounts.promote_to_admin/1` (used by `McEmcomm.Release` tooling and by merge inheritance).
- To add a membership state or edge, change `@legal_transitions`, the status enum on `Member`, reason rules in `MembershipAudit`, and the admin UI/MCP tools together; transition bypasses (like merge) must write audit rows themselves.
- Mail goes through `McEmcomm.Mailer` with `:mail_from`; membership mail is in `MemberNotifier`, account mail in `UserNotifier`. Both resolve links via verified routes.
- Token lifetimes live in `UserToken` (login 15 min, session 14 days, email change 7 days, add-email 24 hours); limits of one parked 2FA login are constants in `UserAuth`, and those of the per-account lock in `TwoFactorThrottle`.

## Tests worth reading

`test/mc_emcomm/members_test.exs` and `members/directory_test.exs` (transitions, positions, directory), `state_invariants_test.exs` and `state_race_test.exs` (stale structs and simultaneous requests, parallel wrong codes included), `accounts_test.exs` ("two-factor lock"), `member_foreign_keys_test.exs`, `account_merge_test.exs` (plan, 2FA refusal, re-pointing, deactivation), `accounts_emails_test.exs`, `mc_emcomm_web/controllers/user_session_controller_test.exs` (parked login, lockout within and across sessions, recovery codes), `user_live/email_claim_test.exs`, `two_factor_test.exs`, and `two_factor_challenge_test.exs`.
