---
type: concept
title: Catalogs, Documents and Public Pages
description: How admin-managed catalogs (capabilities, courses, certifications, positions, default locations), member-recorded records with verified flags, Resources documents, fixed public page copy, and robots/sitemap SEO behavior fit together in McEmcomm.
tags: [catalogs, capabilities, courses, certifications, documents, public-pages, seo, sitemap, profile]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-62c3dcd4dcfe2b963d8527b2
    resource: repo://lib/mc_emcomm_web/components/layouts.ex
  - id: openwiki-source-489db8c9861c2ae8b22d0c19
    resource: repo://lib/mc_emcomm_web/controllers/seo_controller.ex
  - id: openwiki-source-725d61bf3e3a7d594e3623e1
    resource: repo://lib/mc_emcomm_web/live/admin_live/default_location_index.ex
  - id: openwiki-source-3d5a5fba6134e5308e6ffc52
    resource: repo://lib/mc_emcomm_web/live/admin_live/document_index.ex
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-c0c5346a7af12713e3043fc7
    resource: repo://lib/mc_emcomm_web/live/public_live/about.ex
  - id: openwiki-source-dfc5517edb8a43fb8729406d
    resource: repo://lib/mc_emcomm_web/live/public_live/resources.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-912648e465aeb834bac3e6f1
    resource: repo://lib/mc_emcomm/capabilities.ex
  - id: openwiki-source-9dd8013106e03f2465876fd7
    resource: repo://lib/mc_emcomm/certifications.ex
  - id: openwiki-source-cab2bbe0699ef5e475b1898a
    resource: repo://lib/mc_emcomm/certifications/certification.ex
  - id: openwiki-source-7a59f85b1fadcda118da9a82
    resource: repo://lib/mc_emcomm/certifications/member_certification.ex
  - id: openwiki-source-a2c8c487583ee3f974acb7c6
    resource: repo://lib/mc_emcomm/content.ex
  - id: openwiki-source-7e04372d9a7d567caa3d425b
    resource: repo://lib/mc_emcomm/content/document.ex
  - id: openwiki-source-685d9941724cc95f5046d34a
    resource: repo://lib/mc_emcomm/courses.ex
  - id: openwiki-source-3bd17ce142c12f1739acb528
    resource: repo://lib/mc_emcomm/courses/member_course.ex
  - id: openwiki-source-14d03e67138046fd18cee031
    resource: repo://lib/mc_emcomm/locations.ex
  - id: openwiki-source-823fa2b2aea704623f686fe4
    resource: repo://lib/mc_emcomm/mcp/tools/create_location.ex
  - id: openwiki-source-75cf31cf8ca0ff4e1ac1fafb
    resource: repo://lib/mc_emcomm/mcp/tools/list_locations.ex
  - id: openwiki-source-ea740fc230b09dc20bbe9500
    resource: repo://lib/mc_emcomm/mcp/tools/positions.ex
  - id: openwiki-source-e91249d89a3dabfbb92a9f48
    resource: repo://lib/mc_emcomm/mcp/tools/update_location.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-95d72e87c03f686e31dfe910
    resource: repo://test/mc_emcomm_web/controllers/seo_controller_test.exs
  - id: openwiki-source-fd5d37a12ba03703477dfab1
    resource: repo://test/mc_emcomm_web/live/admin_live/document_index_test.exs
  - id: openwiki-source-2c50f4bff262bb220910afb3
    resource: repo://test/mc_emcomm_web/live/public_live/about_test.exs
  - id: openwiki-source-f607d4dab537f35b839ce504
    resource: repo://test/mc_emcomm_web/live/public_live/resources_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Catalogs, Documents and Public Pages

This area covers the **reference data administrators curate** and the **content visitors see**. It has three layers:

1. **Admin catalogs**: capabilities, courses, certifications, leadership positions and default locations. Admins manage them under the `/admin` live session.
2. **Member records** that point at catalog entries: a member's capabilities, course completions and certifications, edited on the member profile.
3. **Public content**: Resources documents stored in object storage, hard-coded page copy, and the crawler files `robots.txt` and `sitemap.xml`.

Related pages: [Storage and Uploads](../architecture/storage-and-uploads.md) (presigned upload/download), [Membership and Accounts](./membership-and-accounts.md) (who counts as an approved member or admin), and [Operations and RSVPs](./operations-and-rsvps.md) (the operations that feed the sitemap).

## Catalog contexts

`McEmcomm.Capabilities`, `McEmcomm.Courses` and `McEmcomm.Certifications` follow one shape. Each is a plain Ecto context with a catalog table (`Capability`, `Course`, `Certification`) and a per-member join table (`MemberCapability`, `MemberCourse`, `MemberCertification`).

- Catalog entries have a required unique `name`, an optional `code` and `description`, and an `active` flag that defaults to true. List functions take `active_only: true` and order by name.
- Deactivating hides an entry from members without deleting it or the records that reference it. The profile page only lists `active_only: true` entries.
- A `Certification` additionally has `requires_task_book` and an optional `prerequisite_course` (a `Courses.Course`). The certification list functions preload the prerequisite.
- Catalog CRUD is exposed through admin LiveViews routed at `/admin/capabilities`, `/admin/courses`, `/admin/certifications`, `/admin/locations`, `/admin/positions` and `/admin/documents`. These sit in the `:admin` live session guarded by `MemberAuth :require_admin`.

### Positions

`McEmcomm.Members.Position` is the leadership catalog: `name`, a unique positive `sort_order`, and the flags `grants_admin` and `notify_on_new_member`. Members are linked through `MemberPosition`. `Members.list_positions/0` returns every position in `sort_order` and preloads only **approved** holders. A position with no approved holder still appears, so the public page can show it as vacant. Passing `holders: :all` includes non-approved holders for the admin page. Because `grants_admin` lives on a position, editing positions also changes who is an admin; see [Membership and Accounts](./membership-and-accounts.md). The MCP connector can list, create, update, reorder, assign, vacate and delete positions, except that it never changes `grants_admin`, or changes the holder of or deletes a position that has it. Like the web, `delete_position` refuses a held position, and `reorder_positions` requires every position id and refuses a list that does not match.

### Default locations

`McEmcomm.Locations` manages `DefaultLocation` rows: named map points, such as county rally points, ordered by `position` then `name`. They are chosen at net check-in as a location snapshot. `Net.aprs_filter_inputs/0` also includes every default location's point in the APRS-IS filter, but only while a net is active. Admins edit them in `AdminLive.DefaultLocationIndex` with a map picker. The MCP connector can also list, create and update them (`list_locations`, `create_location`, `update_location`).

**Default locations versus operation locations.** The two are separate tables. A default location is a global catalog row. An operation location belongs to one operation. On `NetLive.Show`, the check-in and edit-check-in selects offer the member's QTH, then every default location (value `default:<id>`), then the locations of the operation the net is assigned to (value `op:<id>`, labelled `<operation title>: <name>`). The APRS filter likewise adds the points of each active net's operation on top of the default points.

**GPX waypoints.** Waypoints found in a `.gpx` operation attachment are *offered* as locations and are never imported automatically. `Operations.import_gpx/1` returns them with usable names, and `Operations.import_waypoints/3` adds the admin's chosen ones as **operation locations**, not default locations. An administrator can do the same through the connector with `list_op_waypoints` and `import_op_waypoints`. Names are unique per operation, so a waypoint whose name is already in use is skipped and re-importing the same file adds nothing. Once imported, they appear in the net check-in selects through the operation. See [GPX Routes](./gpx-routes.md) for the parsing and import flow.

## Member records and verified flags

Members record their own data on `AppLive.Profile` (`/app/profile`). The profile is open to pending and approved members (and admins with a profile); a pending member sees a `#profile-pending` notice and everything except license sync. A scope without a `member` is redirected to `/app` with an error flash.

- **Capabilities** are toggled with a switch. `toggle_capability` adds or removes a `MemberCapability` row immediately.
- **Courses**: a member sets `completed_on` and may upload evidence. `MemberCourse` is unique per `(member_id, course_id)`. Saving creates the row or updates the existing one. Once a course has evidence on file, its row shows the completion date and the file name as a link (a presigned URL, looked up only among the member's own records) in place of the form; Update reopens the form and Cancel discards anything typed or chosen.
- **Certifications**: a member sets `issued_on` and may upload a task book and a certificate. `MemberCertification` is unique per `(member_id, certification_id)` and also has `expires_on` and `notes`.
- **Prerequisite display**: a certification with a prerequisite course shows "met" or "not yet". It is met when the member has that course with a non-nil `completed_on`. `Certifications.prerequisite_met?/2` implements this, and the profile LiveView repeats the check over its already-loaded rows. It is a display aid only; nothing in these contexts blocks saving a certification when the prerequisite is unmet.
- **Verified flag**: `MemberCourse` and `MemberCertification` each have `verified`, default `false`. `member_changeset/2` does **not** cast `verified`, so members cannot self-verify, and no other application code writes it. The profile shows a "Verified" badge when the flag is set, but today nothing sets it. Admin verification is future work (`SPEC.md` §22) and would need its own changeset and context function.
- **Empty catalogs**: if a catalog has no active entries, the section shows a friendly note. Admins also get a link to the matching admin page.

### Evidence uploads

Evidence files go straight from the browser to object storage using presigned uploads (see [Storage and Uploads](../architecture/storage-and-uploads.md)). `presign_entry/2` builds a key under `member-uploads` with `Storage.build_key/2` and presigns it. On save, `consume_uploaded_entries` turns the finished entry into `*_key`, `*_filename` and `*_content_type` attributes merged into the record. When a save replaces a file, the superseded object is deleted through `Storage.delete_unreferenced/3` once the update commits.

Two details matter when changing the profile:

- Each course row has its own upload config (`course_evidence_<id>`), and each certification row has two (`task_book_<id>`, `certificate_<id>`). One shared config rendered in several rows would mirror a single pending entry across all of them.
- Row events first run the submitted id through `ParamHelpers.known_id/2` against the rows the socket rendered. The upload name is interpolated into an atom, so an unchecked id could create atoms without bound or crash on an unknown upload.
- Dates typed but not yet saved are held in `course_drafts` and `certification_drafts`. The rows re-render on every file pick, and an unfocused input would otherwise take the server value and lose the typed date.

## Resources documents

`McEmcomm.Content` owns `Document` records: `title`, an object-storage `key`, `filename`, `content_type`, `members_only` (default **true**), `active` and `position`. Title, key, filename and content type are required. `list_documents/1` orders by `position` then `title` and honors two options:

- `active_only: true` filters out inactive documents.
- `members_only_allowed: true` includes members-only documents. **Omitting it excludes them**, so the safe default for callers is to hide gated documents.

```mermaid
sequenceDiagram
  participant Admin as Admin (/admin/documents)
  participant Store as Object storage
  participant DB as documents table
  participant V as Visitor (/resources)
  Admin->>Store: presigned upload (key under "documents")
  Admin->>DB: Content.create_document (members_only checkbox)
  V->>DB: list_documents(active_only, members_only_allowed: can_download?)
  V->>V: click Download
  V->>DB: get_document!(id)
  alt not active
    V-->>V: flash "That file is no longer available."
  else members_only and not can_download?
    V-->>V: flash "Log in as an approved member"
  else allowed
    V->>Store: presign_download_url(key), redirect
  end
```

**Admin side.** `AdminLive.DocumentIndex` takes one file per upload, with the key under `documents`. It creates the record using the client filename and content type. The "Members only" checkbox is checked by default. A `validate` handler runs on every form change, including picking a file, and stores the submitted title and checkbox state. This keeps a re-render from turning a deliberately public document members-only, and from leaving a stale title in the browser. After a successful save the form resets to an empty title and the members-only default. Saving without a chosen file only flashes "Choose a file first." The admin list uses `members_only_allowed: true` and shows inactive documents too. Admins can toggle `active` or delete a record. Neither action visibly touches the stored object.

**Public side.** `PublicLive.Resources` computes `can_download?` once in `mount/3` as approved member or admin, and lists documents with `active_only: true` and `members_only_allowed: can_download?`. Visitors without that right do not receive members-only documents in the list at all, because titles and filenames are treated as operational detail. They see `#members-only-note` pointing to login instead; the note disappears for approved members and admins. Members-only documents carry a "Members only" badge for those who can see them.

The `download` event **re-checks the gate server-side** after loading the document with `Content.get_document!/1`. The checks run in order: a deactivated document gets the error flash "That file is no longer available."; a members-only document when `can_download?` is false gets "Log in as an approved member to download this file."; otherwise the LiveView redirects externally to a presigned URL from `Storage.presign_download_url/1`. A forged event for an unlisted members-only or deactivated document therefore gets an error flash rather than a link. The page also carries a fixed link to the shared Google Drive folder (`#drive-folder-link`), which holds most operational material outside the app.

Tests in `test/mc_emcomm_web/live/public_live/resources_test.exs` cover the Drive link, hidden titles for anonymous visitors, the member view without the note, the refused anonymous forged download, an approved member's presigned redirect (with a mocked `StorageMock.presign_download_url/1`) and the deactivated-document refusal. `document_index_test.exs` covers the admin side with a mocked `StorageMock.presign_upload/2`: upload, deactivate and delete; the members-only box staying unchecked after a file is chosen and returning to checked for the next document; and the title being kept until a document is uploaded, then emptied.

## Fixed public page copy

Home, About, Training, Calendar and Donations are not CMS-backed. As `McEmcomm.Content`'s moduledoc says, they render fixed copy in the LiveView or controller templates, plus leadership from `McEmcomm.Members`. Changing that text means a code change and deploy, not an admin action.

`PublicLive.About` is the dynamic exception. It renders `#leadership-list` from `Members.list_positions/0` (name and call sign per approved holder, or "Vacant"). It also hard-codes the meeting cadence (fourth Thursday except July, August and December), the Thursday 7:00 PM local weekly net, contact addresses and social links.

> **Leadership-confirmed details.** The repeater and net facts in `#weekly-net` and `#repeaters` are leadership-confirmed. They are the primary 2 m repeater W2ARM at 146.610 MHz (-0.6 MHz offset, PL 110.9 Hz, Cobbs Hill, FM and P-25), the 70 cm W2ARM at 444.450 MHz (+5 MHz offset, PL 110.9 Hz), the callsign change from N2MPE to W2ARM, and the meeting and net schedule. Per the Public pages section of `SPEC.md` (leadership confirmed them on 2026-09-04) they must change **only on instruction from leadership**. Do not "fix" them from third-party listings, which may still show N2MPE. `about_test.exs` asserts that `#weekly-net` mentions Thursday and that `#repeaters` shows W2ARM, 146.610 and 444.450. It also covers the leadership list (every position vacant when unheld, holders' name and call sign otherwise) and the Facebook, X and groups.io links in `#social-links`.

The public pages are routed in the `:public` live session at `/about`, `/training`, `/resources`, `/calendar`, `/donations` and `/operations`. `/` is a controller (`PageController`).

## SEO metadata and crawler files

Each public page assigns `meta_description` in `mount/3`, or in the controller for the home page. The layout's `meta_description/1` falls back to an organization-wide default. Pages can also set `noindex`. The layout builds the canonical URL from the configured public origin plus the request path with no query string, social title and image tags, and Schema.org `Organization` JSON-LD.

`SeoController` serves `robots.txt` and `sitemap.xml` dynamically. They cannot be static files in `priv/static` because they embed absolute URLs from the endpoint's runtime `:url` config.

- **robots.txt** disallows `/a/` (QR-code sighting pages), `/app`, `/admin`, `/dev/` and `/users/`. It re-allows `/users/register` and ends with a `Sitemap:` line.
- **sitemap.xml** lists the fixed `@public_paths` list (`/`, `/about`, `/training`, `/resources`, `/operations`, `/calendar`, `/donations`, `/users/register`) with no `lastmod`. It then lists `/operations/:id` for each operation from `Operations.list_operations(visibility: :public)`, with `lastmod` taken from `updated_at`. Members-only operations are never listed.
- Both responses carry `Cache-Control: public, max-age=3600`. They contain no session, nonce or user data, and an hour bounds how stale the operations list can get.
- The sighting route additionally sends an `x-robots-tag: noindex, nofollow` header from the router, including on the redirect to the login page. The route requires login, so a crawler can never record a sighting; the header only keeps the scan target out of indexes.

When adding a public page, add its route and also add its path to `@public_paths`, or the sitemap will omit it. `seo_controller_test.exs` iterates `SeoController.public_paths/0`, so it checks listed paths but not that a new route was added to the list.

## Extension points and gotchas

- A new catalog follows the context plus changeset plus admin LiveView pattern. Add an `active` flag and `active_only` filtering if members pick from it.
- A new member-submitted field must be cast in `member_changeset/2`. Never add `verified` to that cast: if admin verification is built, give it its own admin-only changeset, since none exists today.
- Deleting a course or certification also deletes every member's record of it and the files those records hold (`Courses.delete_course/1`, `Certifications.delete_certification/1`, via `Storage.delete_unreferenced/3`). Prefer deactivating an entry that members already hold records against; deletion is destructive for member-held evidence.
- Any new document-serving path must repeat the `members_only` check at action time, as `Resources` does, not rely on what the list rendered.
