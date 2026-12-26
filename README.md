# mc_emcomm

The website and member portal for **Monroe County EmComm**, the volunteer
amateur-radio emergency communications group (ARES/RACES) serving Monroe
County, New York. It runs on a stage instance at
[stage.monroecountyemcomm.org](https://stage.monroecountyemcomm.org) and is
meant to replace the group's static site at monroecountyemcomm.org.

When phones, internet, and power fail, licensed radio operators keep
hospitals, shelters, and emergency managers talking. This application is how
the group organizes that work: who is trained for what, what equipment is
where, and who showed up when it counted. It is built to replace a static website
and a handful of spreadsheets with one Phoenix LiveView app.

## What it does

- **For the public** — who the group is, how to get trained, resources,
  the calendar, donations, and the schedule of upcoming operations.
- **For members** — a private portal with a profile (location, emergency contact,
  capabilities, courses, certifications), operation details with locations,
  attachments, and attendance, the equipment inventory, and a live net
  logger for running on-air check-ins.
- **For admins** — membership approval and audit, the training and
  capability catalogs, operations and equipment management, and document
  uploads.
- **For Claude** — an MCP connector (protocol revision 2026-07-28) that lets
  Claude.ai, Claude Desktop, mobile, and Claude Code run nets, read
  operations and equipment, and, for administrators, manage membership,
  leadership positions, and catalogs — as the signed-in member, with the member's own permissions,
  behind the site's OAuth sign-in and consent.

### Equipment sightings by QR code

Every tracked asset, from a go-kit radio to the repeater trailer, carries a
QR code. Scanning it opens the sighting page, which is behind login: an anonymous
scan is sent to sign in first and comes back to the page. Once signed in, the
page records the sighting, then asks the member for permission to share their
location and offers a short form for a note. The sighting is tied to the
signed-in account. A sighting from a member inside an active operation's geofence
counts as attendance automatically, so nobody has to keep a paper sign-in
sheet in the field.

## Privacy

Member personal information (call signs, addresses, home locations) is never
shown on public pages. Raw sighting telemetry (IP address, browser details,
geolocation) is visible to admins only and is scrubbed automatically after a
retention period.

## Built with

- Elixir and Phoenix LiveView on PostgreSQL with PostGIS for geofencing
- Leaflet and OpenStreetMap tiles for maps
- Resend for email, S3-compatible object storage for files
- Deployed manually to a DigitalOcean droplet (managed PostgreSQL, Spaces) behind Cloudflare Tunnel (see DEPLOY.md)

## Documentation

- [`SPEC.md`](SPEC.md) — the technical specification this
  application implements.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — local setup, testing, database
  changes, configuration, and everything else a contributor needs.
- [`DEPLOY.md`](DEPLOY.md) — the operator reference: the stage resources on
  DigitalOcean and Cloudflare, and how they are configured.
- [`.claude/skills/`](.claude/skills) — procedures coding agents carry out,
  such as running the app, writing a migration, and deploying stage (manual
  deploys only).
- [`AGENTS.md`](AGENTS.md) — the decisions a coding agent must not undo; the
  conventions themselves are checks (CONTRIBUTING.md § Project checks).

## License

Copyright (c) 2026 Monroe County EmComm. Licensed under the
[GNU General Public License, version 3](LICENSE).
