# RealtorIQ — data model

The product ships as **RealtorIQ**. The design source carries an earlier
"BHOOMI" wordmark; that name is not used anywhere in this codebase.

Two phases. **Phase 1 is built and migrated.** Phase 2 is the agreed target for
the broker CRM, documented here so the React team can build against the shape we
settled on, and so each feature lands against a plan rather than being invented
at the keyboard.

---

## Conventions that apply everywhere

**Primary keys** — UUIDv7 on every table, generated in Ruby (`lib/uuid_v7.rb`).
Time-ordered, so ids sort by creation and index inserts stay at the right-hand
edge of the B-tree. Postgres 14 has no native `uuidv7()`; migrations still set
`gen_random_uuid()` as the column default so a row inserted outside Rails gets a
valid key.

**Tenancy** — every firm-owned table carries `firm_id uuid NOT NULL`, and its
model includes `FirmScoped`. The default scope is fail-closed: with no
`Current.firm` set it becomes `firm_id IS NULL`, which matches nothing. A
request that forgets to establish a tenant sees an empty result, never another
firm's rows. `spec/models/tenancy_isolation_spec.rb` fails the build if a model
with a `firm_id` is missing the concern. `projects` is the exception: `firm_id`
may be null only when `source` is `catalog`, enforced by
`projects_firm_required_unless_catalog`.

> **Associations are not uniform about this, and getting it wrong produces
> silent empty results rather than errors.** Three cases, all pinned by spec:
> - `firm.users` — fine. The association's own key *is* `firm_id`, so Rails
>   replaces the default scope's condition with it.
> - `user.auth_sessions` — needs `-> { unscope(where: :firm_id) }`. The key is
>   `user_id`, so `firm_id IS NULL` survives from the default scope.
> - `one_time_code.user` — needs unscoping too. A `belongs_to` gets no
>   foreign-key substitution at all, so a scoped target resolves to `nil`.
>
> Anything read before a tenant is established (the whole sign-in path) must be
> unscoped, and say why in a comment.
>
> The working rule that fell out of this: **unscope associations reached through
> an already firm-scoped parent.** Getting to a lead at all means the tenant
> check has happened, so its owner, timeline and history are necessarily in the
> same firm — while leaving them scoped makes them silently resolve to nil or
> empty whenever `Current.firm` isn't set.

**Money** — `bigint`, **whole rupees**, plainly named (`agreement_value`, not
`agreement_value_paise`). Percentages are `decimal(5,2)`. Where a percentage
meets an amount, compute in `BigDecimal` and round half-up to the nearest rupee
**once**, at the point the result is stored; never chain off an already-rounded
intermediate. Parse input with `.to_d`, never `.to_f`.

The accepted cost: a brokerage figure can differ by up to ₹1 from a broker's own
hand calculation, and GST on invoices rounds the same way.

**Enums** — string columns with a Rails `enum` and a database `CHECK`
constraint. The constraint is what stops a bad value arriving from psql or a
console session.

---

## Phase 1 — built

### Tenancy and identity

| Table | Notes |
| --- | --- |
| `firms` | The tenant. `code` is the human-facing `CP-MH-04218`; `slug` addresses it in admin URLs. `status`: pending / active / suspended / churned. `suspension_kind` is `manual` or `moderation`, null when the firm is not suspended. `suspended_until` is set only for a moderation suspension, which lifts itself. `warnings_reset_at` is when that count last reset. `discarded_at` soft-deletes a registration that was rejected or left unactivated; there is no default scope, and `kept` is what the firm list and dashboard use. `review_demo` flags the one Meta review firm (partial unique index). `field_demo` flags Aarav Realty and Deshmukh Properties, whose OTPs are fixed and never sent. Logo via Active Storage. `city_id` and `locality_id` are the primary pin; both are optional on the row and required on the ops form. |
| `firm_localities` | Localities the firm works in besides that primary pin. Unique on `(firm_id, locality_id)`. Ops replaces the set from the firm form. Marketplace `sort=relevant` reads them. |
| `firm_blocks` | One firm hiding another. Unique on `(firm_id, blocked_firm_id)`, and `firm_id <> blocked_firm_id`. Indexed on `blocked_firm_id`. Visibility is two-way from a single row. |
| `hidden_listings` | One listing this firm has hidden from its own marketplace. Unique on `(firm_id, property_id)`. The other firm is unaffected. |
| `broker_reports` | A super admin's report about another firm, optionally one listing. `reason`: `spam_listings`, `fake_or_wrong_details`, `duplicate_listings`, `abusive_behaviour`, `other`. `status`: `new`, `in_review`, `warned`, `dismissed`. `broker_warning_id` points at the warning that closed it, and is nullified if that warning row goes. Indexed on `(reported_firm_id, status)` and `(firm_id, created_at)`. |
| `broker_warnings` | Ops warning to a firm. `sequence` is 1–3, the counting total when it was sent. `suspends` is true for the 3rd. `withdrawn_at` keeps the row but drops it from the count. `emailed_at` is set when the warning email is queued, and stays null when there was no address. FirmScoped on the warned firm. |
| `firm_bank_accounts` | Printed on invoices the broker raises. `account_number` is encrypted (deterministic, so duplicates are still detectable). Partial unique index enforces one primary per firm. |
| `users` | Broker users. **No password** — sign-in is a code to the mobile. `mobile` is globally unique, because the sign-in screen has no subdomain or firm code to scope the lookup by. `role`: super_admin / manager / agent, with a partial unique index enforcing one super_admin per firm. Disabled users still count toward `plans.max_users`. |
| `user_managers` | Reporting graph, not a tree: `(user_id, manager_id)` with no cap on how many managers a person has. Superadmins are not stored here — they see the whole firm by default. Agents may be `manager_id`. Cycle-checked in the model; `User#manageables` walks the graph with a recursive CTE that carries a path array so a bad row cannot loop. |
| `contact_channels` | The **firm's** email / mobile / WhatsApp, one of each. Users have no channels: the login code proves possession at sign-in, which is authentication, not channel verification. WhatsApp is its own row because a firm's WhatsApp Business number is often not its stated contact number. |
| `one_time_codes` | Login and channel-verification codes, stored as bcrypt digests only. Deliberately **not** firm-scoped — a login code is created before we know who is signing in. Registration codes use the same table; they are not tied to an application row. |
| `onboarding_applications` | One submitted registration. Status is only `submitted`, `rejected` or `lapsed` — activation is the firm's, not a status here. Created in the same transaction as the pending firm. Partial unique indexes keep one submitted mobile and one submitted email. Visiting card and RERA certificate are attachments. |
| `legal_acceptances` | The terms and privacy version the broker accepted, plus the PDF. `firm_id` and `onboarding_application_id` are nullable (`ON DELETE NULLIFY`) so an activated firm's acceptance can be kept for three years after the firm is destroyed (`retain_until`). The model stays FirmScoped; a retained row has a null firm and is read with `across_firms`. |
| `auth_sessions` | One row per signed-in device. Refresh token stored as a SHA-256 digest. This is what makes a JWT revokable. |
| `admin_users`, `admin_sessions` | Platform staff, cookie sessions. Separate from `users` so there is no credential path between broker and admin. |
| `audit_events` | Append-only (`readonly?` once persisted). Polymorphic actor and subject. Written from day one; no viewer UI yet. |

### Billing

| Table | Notes |
| --- | --- |
| `plans` | `price` in whole rupees, `interval` month/year, `max_users`, `max_devices`. |
| `subscriptions` | Partial unique index allows one live (`trialing`/`active`) subscription per firm; superseded ones stay as history. `amount` is a snapshot, so changing a plan's price never rewrites the past. `entitled?` checks the **date** as well as the status, so a firm nobody remembered to mark lapsed still loses access. |

### Global masters

`cities` (with `state_code` — `MH`, not a truncation of "Maharashtra"),
`localities` (`lat` / `lng` decimal(10,7), both or neither, and only inside
India — the center used for nearby matching; blank until geocoded or
edited in Admin → Masters), `builders`, `typologies` (decimal `bedrooms` for 2.5 BHK),
`lead_sources`, `lead_statuses` (`is_dead` / `is_booked` are what make the
reports writable without hardcoding names in SQL), `property_types`
(possession: under construction or ready). `typologies.category` is
`residential`, `commercial`, or `land`. `needs_review` and `merged_into_id`
mark a configuration that import could not place, or one that was folded into
a canonical row. `category_confirmed_at` is set when seeds, the backfill, or
the admin form chooses the category. Until then an in-use row may still be
recategorised once. `configuration_aliases` remembers a merged or reviewed
name (`key` unique, `source` merge / review / seed).

`properties.carpet_area_sqft` is the area in whole square feet, carpet or
plot. `area_value` / `area_unit` are what the broker typed (`sqft`, `sqyd`,
`sqm`, `guntha`, `acre`, `hectare`). `details` is jsonb. `pre_leased` is
commercial sale only. Leads store `category`, the same area columns
(`area_min_value`, `area_max_value`, `area_unit`, `area_min_sqft`,
`area_max_sqft`) and `prefers_pre_leased`. The open-lead unique index is
`(firm_id, transaction_type, category, open_identity)`. A `duplicate_lead`
error names that category in `details.category`.
`project_typologies.label` lets one configuration appear twice.
`area_value` / `area_unit` / `needs_review` / `review_note` sit on that row.
`review_note` says why a flagged row was sent to review. The unique index
is `(project_id, typology_id, lower(coalesce(label, '')))`.
`facebook_lead_forms.category` is null until a mixed project needs one.
The category check runs only when the form is saved through `PATCH /facebook/forms/:id`.
A sync or an import can save a mixed project's form that still has no category.
Remapping to a project that does not offer the stored category clears it.
The importer uses that category only while the project still offers it, and
otherwise uses the project's primary category.

`locality_neighbors` stores both directions of a pair whose centers are within
6 km (`distance_m`). While anchor matching is off the pair stays inside one
city. `matches:anchor_enable` rebuilds pairs across cities, still one hop and
still 6 km. It is rebuilt when a center is saved. Matching reads it instead of
measuring the city on each request. `nearby_matchings` has no `firm_id`. One
row means nearby matching is on for every firm. The table stays empty until
`bin/rails matches:nearby_enable`, which rebuilds pairs, rewrites digests, and
sets the notified fingerprint so that switch does not ping anyone.
`anchor_matchings` is the same shape plus `radius_m` (integer, 1000–6000,
default 6000). One row means anchor matching is on. It stays empty until
`bin/rails matches:anchor_enable`. Leads store an optional place:
`near_label`, `near_address`, `near_lat`, `near_lng` (`decimal(10,7)`) and
`near_place_id`. Pin indexes, each partial on both coordinates present:
`index_projects_on_pin`, `index_properties_on_pin`, `index_leads_on_near_pin`.
The older `(city_id, lat, lng)` pin indexes stay. Neither switch table is
firm-scoped.

### Facebook Lead Ads

Statuses are strings with check constraints, like the rest of this app.
`form_id`, `leadgen_id`, and `page_id` are unique across every firm. A firm
holds a Page only while that row has a page token or `subscribed` is true.
A stale row is deleted when another firm connects the Page, or when ops
release it. Disconnect clears the token and the subscription, so the row
is no longer a hold. At most one connection per firm has `status = 'active'`.

| Table | Notes |
| --- | --- |
| `facebook_connections` | One Facebook login. `access_token` is encrypted. `token_kind`: user_access / system_access. `status`: active / invalid / disconnected. Disconnect keeps the row and clears the token. |
| `facebook_pages` | A Page granted to this firm. `page_id` is unique across firms. Held only with a page token or `subscribed`. `page_access_token` is encrypted. `status`: active / unsubscribed / error. New pages start unsubscribed. |
| `facebook_lead_forms` | One Meta form, owned by one firm. A project or a property, not both. The project may be a marketplace catalog row. `field_mappings` and `questions` are jsonb. `category` is null, or one of the mapped project's categories. The mixed-project requirement is enforced on the API save, not on sync or import. |
| `facebook_lead_imports` | One `leadgen_id` in the whole database. `status`: pending / processing / created / failed / dead / duplicate. `raw_payload` and `fetched_payload` are jsonb. |
| `facebook_oauth_attempts` | The login one browser started. `nonce_digest` is SHA-256. `result` is encrypted and cleared once the attempt is consumed or voided. A handoff also stores `handoff_ticket_digest` (SHA-256 of a one-time ticket), `handoff_expires_at` and `handoff_used_at`. The raw ticket is not stored. |
| `facebook_import_alert_states` | One row per firm. Clocks for the failure digest and the duplicate notice. |

Deleting a firm deletes these rows before its users. Deleting the user who
connected Facebook cascades to the connection, its pages, forms and imports.
A lead, project, property, assignee or lead source that is removed nullifies
the foreign key. Disconnect does not delete the connection, so the page setup
stays.

### Ops

**`ops_alert_marks`** — **built**, one row per alert name (not firm-scoped).
`last_reported_at` is the newest Solid Queue failure already emailed.
`last_emailed_at` is when that email went out, so a burst of failures sends
at most one email an hour. See `docs/operations.md`.

---

## Phase 2 — designed, not yet migrated

### Leads — **built**

`leads`, `lead_followups`, `lead_typologies`, `lead_localities`, `lead_activities`, `lead_status_changes`, as
designed. Columns are in the migrations; the rules that aren't obvious from them:

- **`name` is nullable.** Brokers capture a number off a portal before anything
  else, and requiring a name means "Unknown" typed into a thousand records. The
  design's form marks phone, transaction type, property type and budget as
  required — not the name.
- **`property_type_id` is required for `sale` and forbidden for `rent`**, because
  the design's form drops the question entirely for rentals. Enforced in the
  model against the *association*, not the foreign key — an unsaved property type
  is present as an object while its id is still nil.
- **`code` is sequential per firm** (`L-0001`), unique on `(firm_id, code)`, with
  a retry on collision. Brokers read these numbers to each other, so they are not
  random. The max is computed on the digits, not the string, or `L-9999` would
  outrank `L-10000` and start reissuing.
- **`unqualified`** is a boolean, default false. Matching skips a lead when it
  is true, whether the lead is live or dead. Dead status does not. Reviving a
  lead does not clear it. A dead lead does not hold the mobile, so a newer live
  lead on the same number can match beside it.
- **One lead per `(firm_id, mobile, transaction_type)`.** Same number may exist
  once as sale and once as rent. `notes` is the free-text requirements box
  (labelled “Detailed Client Requirements” in the app). Follow-up comments live
  only on `lead_followups.comment`.
- **NCD (`leads.next_action_at`) is a copy** written by `Leads::RecordFollowup`.
  There is no `leads.next_action_note`. A followup without a datetime leaves the
  current NCD. Dead and booked clear it. `last_followup_comment` on the API is
  the latest followup comment, not an activity body.
- **Quick EMI is one calculation.** `emi_loan_amount` (whole rupees), `emi_annual_rate`
  (`decimal(5,2)`), `emi_tenure_years`, and `emi_saved_at` are all null or all
  set. The monthly figure is not a column. Bounds match the sliders: 5 lakh to
  5 crore, 6–14%, 1–30 years.
- **Budget is a single amount.** Writes store `budget` in `budget_max` and clear
  `budget_min`. The `budget_min` column stays for leftover rows; it is not
  written anymore. `GET /leads` `budget_min` / `budget_max` are a **filter
  window** on `COALESCE(budget_max, budget_min)`, not a range overlap.
  A value that is not a whole number of rupees is `422`, and the scope casts
  before it binds so a raw string never reaches SQL.
- **`index_leads_on_firm_id_and_booked_at`** is
  `(firm_id, booked_at DESC NULLS LAST, created_at DESC)`, the booked sort.
- **Mappings** live in `lead_projects` and `lead_properties` (many, kept after a
  booking). There is no `leads.project_id`.

Two behaviours worth knowing before writing a query:

- **"Missed f/u" is not a status.** The design's tab strip carries it but
  `LEAD_STATUSES` does not. It means `next_action_at <= now` on a
  non-terminal lead, and is reachable as `missed_followup=true`.
  `hot_negotiation` is the hot + negotiation codes together.
- **Default GET /leads sort is NCD** (`next_action_at ASC NULLS FIRST`). Home
  dashboard `recent` is missed followups only (most overdue first).

**Visibility**: agents see only leads assigned to them; managers and the super
admin see the firm's whole pipeline (`Lead.visible_to`). A lead an agent may not
see returns 404, not 403. Because unassigned leads are invisible to agents, a
lead an agent creates is auto-assigned to them.

### Prospects — **built**

`prospects` and `prospect_followups`. A calling list, separate from `leads`.
This is the hard-delete exception in PROJECT_THEORY invariant 13. A manager may
delete a row, or clear a status. The lead created when a caller is interested
is a normal lead. `Prospects::MoveToFollowing` deletes that lead only while it
has no follow-up, visit, visit pass, booking, inbound enquiry, marketplace
enquiry, or Facebook import. `Lead#destroy` cascades bookings, and a booking
destroys invoices and collections, so that check is what keeps money records.

- **Firm-wide.** No assignee. Every user of the firm sees every row. Cap
  5,000 per firm, counted under a firm row lock on import.
- **`status`** is `new`, `following`, `interested`, `not_interested`. String
  column, Rails enum with `prefix: :status` (a value named `new` would
  override Active Record's `new`), plus a CHECK.
- **`mobile`** is `+91` and a 10-digit Indian mobile starting 6–9. Unique on
  `(firm_id, mobile)`. Extraction accepts broker formatting and rejects
  landlines, two mobiles in one cell, and Excel scientific notation. Lead
  normalisation is a different, looser method. Name search uses a GIN trigram
  index on `name`. A phone fragment uses a GIN trigram index on
  `regexp_replace(mobile, '\D', '', 'g')`, the same expression as
  `Prospect.mobile_like`. `(firm_id, created_at)` supports the created-date list.
- **One inventory link.** `project_id` or `property_id`, not both (CHECK).
  The project association is unscoped and may be a marketplace project.
  A property must belong to this firm.
- **`lead_id`** is unique (many NULLs) and `ON DELETE NULLIFY`.
  `prospect_followups.prospect_id` is `ON DELETE CASCADE`. `created_by` is
  `ON DELETE NULLIFY`.
- **`next_action_at`** is the next dial time, Asia/Kolkata, same meaning as a
  lead NCD. Interested and not interested clear it. A connected "not sure"
  call leaves an existing value alone.
- **Follow-up outcomes** are `retry`, `not_sure`, `interested`,
  `not_interested`. Notes are required. Interested writes the prospect
  follow-up and the lead in one transaction, with no opening lead follow-up,
  so an untouched lead can still be deleted by move-back.

### Inventory — **built**

`builders` (extended), `projects`, `project_typologies`,
`properties`, `lead_projects`, `lead_properties`. Columns are in the migrations; the rules that aren't obvious:

- **`builders` now carries a nullable `firm_id`.** NULL is the platform's
  curated list; a value is one a broker added inline from the project form,
  visible to that firm alone. `Builder` is therefore **not** `FirmScoped` — a
  fail-closed scope would hide exactly the global rows everyone should see — and
  the guard spec records the exemption. Uniqueness is two partial indexes,
  because Postgres treats NULLs as distinct and a plain `(firm_id, name)` index
  would let the global list hold a name twice. A firm may not create a name that
  already sits on the master list.
- **My Projects names** are unique case-insensitively per firm among `source =
  own`. Catalog names are unique the same way among `source = catalog`. The same
  name may exist once in each list. `GET /projects` lists own only. A marketplace
  row is the one project with no firm (`source` catalog). An own project with no
  firm is refused by `projects_firm_required_unless_catalog`.
- **`projects.code` and `properties.code`** are `P-` or `H-` plus 6 characters
  from an alphabet that skips I, O, 0 and 1. They are random, globally unique,
  and assigned on create, including catalog rows with no firm. Existing rows
  were backfilled. A firm's copy of a catalog project gets its own code.
- **Portal listing codes** (`portal_99acres_code`, `portal_magicbricks_code`,
  `portal_housing_code`) sit on both `projects` and `properties`. Blank is
  stored as NULL. Unique per firm, case-insensitively, and only when a code is
  present. Catalog projects are excluded. Written by `PATCH …/portal_codes`,
  never by the main project or property form.
- **`projects.rera_registrations`** is a jsonb list of `{ number, label, maharera_url }`, default `[]`. LaunchIQ replaces the list only when the key is present. An empty list on the API falls back to splitting `rera_number`.
- **`project_creatives`** belong to the catalog project, not to a firm. `external_id` is unique per project. `kind` is `image`, `pdf` or `video`. `registration_numbers` is a text array. `valid_until` is a date, null when the creative does not expire. It stays available through that India date. An image or PDF has an Active Storage file and no `video_url`. A video has `video_url` and `video_provider` (`youtube`, `instagram`, `facebook`, `google_drive`) and no file. A firm's personalised copy is `personalised_creatives` (`firm_id`, `project_creative_id`, `fingerprint`, file). One fingerprint per firm and creative. Copies of a creative whose `valid_until` is more than 7 days ago are deleted by the daily kit purge.
- **`microsite_kits`** is one firm's zip for one catalog project (`firm_id`, `project_id`, `fingerprint`, `status` of `preparing`, `ready` or `failed`, `error_message`, `prepared_on`, file).
- **`leads.web_enquiry`** is jsonb, default `{}`. Website enquiries store click ids, UTM fields and `consent_at` here. A later enquiry replaces the keys it sends.
- **`inbound_credentials`** is one row per firm. `token` is encrypted.
  `token_digest` is the SHA256 used to look the firm up. Rotating replaces
  both and writes `inbound_credential.rotate` on `audit_events` without the
  token.
- **`inbound_enquiries`** stores a portal's `enquiry_id` only after the lead
  is saved: `firm_id`, `channel` (`99acres`, `magicbricks`, `housing`,
  `general`), `external_id`, `lead_id`. Unique on firm, channel and external
  id. A failed call leaves no row, so the same id can be retried.
- **`properties.created_by_user_id`** is stamped on create (nullable on older
  rows) and nullified if that user is deleted.
- **`properties` own their location.** `building_name` (required, 160),
  `city_id`, `locality_id`, `address`, `lat`, `lng` (`decimal(10,7)`),
  `google_place_id`, `has_pool`, and `has_gym`.
  `pin_approximate` (boolean, not null, default false) is on `properties` and
  `projects`. It marks a pin that `locations:approximate_pins` copied from the
  locality centre. A save that changes `lat` or `lng` clears it. Matching and
  map links treat it as no pin. Indexes:
  `(firm_id, locality_id)`, `(locality_id)`, and
  `(city_id, lat, lng)` where both coordinates are present.
- **`properties.status`** is `available` · `booked` · `sold_out`. Any status may
  be patched to any other. Default list is `available`; `status=all` returns
  every row.
- **`properties.confidential_note`** never appears in a list payload and never
  in the `shareable` subset. It is returned only by the property detail, where
  the design puts it behind a reveal.
- **`projects.slug` / `properties.slug`** are the first public addresses, unique
  per firm, assigned once from the name or title. An underscore in that text
  becomes a hyphen, so the row can be saved and the public link can open.
  Renaming does not change them.
  The address in use is `/projects/{code}/{name}` and `/properties/{code}/{title}`.
  The code identifies the listing. Missing or wrong words redirect to the current
  name. An older slug-only link redirects there too, including a slug that
  happens to look like a listing code. Catalog rows have no slug.
  **`on_website`** defaults true. A public page also
  requires an active own project or an available property, and a firm whose
  **`website_enabled`** is true, status is active, and subscription is entitled.
- **`firms.about`**, **`website_phone`**, **`lat` / `lng` / `google_place_id`**
  are the Brand Website profile. The phone is not a contact channel. The pin
  is both coordinates or neither.
- Amenities (`has_pool`, `has_gym`) live on the **property**.

**Derived, never stored**: a project's price and area bands (min/max across its
typologies), per-config rate per sqft, and **`avg_psf`** on the project (unweighted
mean of those rates). A stored band can end up disagreeing with the rows it came
from. Note that on a rental, `price` is monthly rent, so `rate_per_sqft` is rent
per sqft per month.

**Deviation from the original design of this table**: `project_typologies`
carries only `starting_price` and `starting_carpet_sqft`. The `price_to` /
`area_to_sqft` pair was dropped — the design has one price and one area per
typology, and the bands come from the set.

**Photos.** A detail carries both `photos` — `[{ id, url, thumb_url, large_url, width, height }]` — and `photo_urls`.
The id is the Active Storage **attachment** id, and it exists because
`DELETE /projects/:id/photos/:photo_id` takes one: with only `photo_urls` the
endpoint was uncallable, since the signed blob URL encodes the *blob* id, a
different record. `thumb_url` and `large_url` are WebP variants of the original.
`width` and `height` come from the blob metadata and are null before analysis.
List rows add `cover_thumb_url`. `shareable` keeps the bare original urls only.

**Share payloads.** The client composes share text, so every project and
property detail carries a **`shareable`** object holding exactly the fields that
may go to a client. Building a message from `shareable` cannot reach the
confidential note, and `shareable` on a project omits `brokerage_percent` and
`brokerage_ladder_url` — what the broker earns is not the client's business.

### Still to build

**`lead_visits`** — built. A completed outing: `firm_id`, `lead_id`, `user_id`
(the logger), `visited_at` (IST start of the calendar day), optional `notes`.
Sites are optional joins in `lead_visit_projects` / `lead_visit_properties`
and must already be mapped when **added** to a visit (create, or new ids on
PATCH). Ids already on a visit stay after the lead unmaps them until the
outing is edited. A lead is visited when it has at least one row.
`leads.first_visit_at` is gone. Scheduling, status, and outcome are not in
this table.

**Matching** — the live call is scored on each `POST` and is not stored.
`match_digests` is the firm's current curated copy of that same scoring: one
row per firm (`firm_id` unique), overwritten about every 12 hours.
`lead_items` and `listing_items` are JSON. `notification_pending` means a
night scan found something new and the morning ping has not been sent.
`fingerprint` is the hash of the ids actually stored, so a change that never
reaches the capped list does not notify. Adding `category`, `area`, and
`prefers_pre_leased` on a lead row, or `categories` on a listing row, does
not change that hash. A lead lists inventory, and a
project or property lists leads, only when a preferred locality overlaps and
the score is above 30 for the firm's own stock, or above 50 for a catalog
project or another firm's shared property. Once nearby matching is on, a
neighbor locality within 6 km, or a listing within 6 km of a tagged pin, can
also match. The named locality or the pin circle fills the 50 first. An unqualified lead is left out in
both directions, including another firm's marketplace lead code. Dead leads
stay in that list. Booked leads are left out of the live match call and of
this list. A firm whose subscription has
lapsed is not scanned. The row is deleted with the firm. `properties.listed_on_marketplace`
(default true) is that share switch. `GET /properties/marketplace` lists
every other active firm's shared available properties as that safe card
(`category` and `pre_leased`, still no area, photo, or building). The other
firm's detail adds `area` and `lease`. A lead
maps one of those listings only while that firm is still active. `lead_localities` holds the lead's
preferred localities (no `firm_id`; the lead is the tenant). Price is one of
50 / 30 / 20 / 0 against the lead's budget. A home scores a smart configuration
match at 20. Commercial and Plot & Land score the chosen configuration only,
and score area at 20 or 10 instead. A pre-leased commercial sale listing scores
10 more, capped at 100, and sorts first when the scores tie. A project with
more than one category is priced from that category. `bin/rails matches:rebaseline`
rewrites every eligible firm's digest without notifying and without turning
nearby matching on. See `docs/api.md`.

### Bookings and money — **built**

`bookings`, `booking_documents`, `invoices`, `collections`.

**Net income is computed and stored** on every save:

```
net_income = round(agreement_value × commission_percent / 100) + kicker − passback
```

BigDecimal, rounded half-up **once**, where the percentage meets the value — never off an
already-rounded figure. The design's worked example is the fixture: ₹1,56,00,000 at 4.5% is
₹7,02,000, plus a ₹50,000 kicker, minus a ₹66,000 passback = **₹6,86,000**, the "₹6.86 L" on its
booking screen. Stored rather than derived so a booking's displayed revenue can never drift from
what the reports sum.

**Two hard blocks**, enforced in `app/services/bookings/`:

- an invoice may not take the booking past its net income (`over_invoiced`)
- a collection may not take the booking past what is invoiced (`over_collected`), and one naming
  a specific invoice may not take that invoice past its own amount
  (`over_collected_for_invoice`) — which is what catches a payment filed against the wrong invoice

Every refusal carries the arithmetic in `error.details`, so the app can say how much is left
rather than only that it said no.

**Behaviours worth knowing before writing a query:**

- **Cancelling a booking does not touch the lead.** Creating one changes lead status only
  when `mark_lead_booked` is true, via `Leads::TransitionStatus`. This departs from the
  design's cancel copy ("reopens the lead") deliberately.
- **Cancelling sets status and nothing else.** Invoices already raised stay on record, and the
  booking leaves `Booking.live`, which is where every money query starts.
- **`customer_name` / `customer_mobile` are snapshots** taken at booking time — correcting a lead
  a year later must not rewrite what was booked.
- **Managers and super admins only.** Agents get `forbidden_role` on every booking endpoint.
- **`unit_no` is required when `project_id` is set**, and unique among live rows
  on `(project_id, unit_no)`. Cancel frees the unit.
- **`property_id` is optional**, and nulls if the listing is deleted. A booking
  has a project or a listing, not both. `(firm_id, property_id)` is unique
  among live rows with a listing, so two firms can each record a co-broke and
  one firm cannot book the same listing twice while both are live. The booking
  snapshots the listing's typology. The title is read from the listing. Nothing
  is backfilled.
- Booking a **catalog** project copies required fields to an `own` row and stores
  that id. A lead mapping does not. A global marketplace row is copied by project
  code, never linked to a same-named project the firm added itself. A firm-owned
  catalog row still returns `project_name_clash` when the name is taken.
- `invoiced_amount` and `collected_amount` store the raised-invoice and collection sums.
  `Booking#refresh_money!` rewrites them from `RaiseInvoice` and `RecordCollection`. The
  over-invoice and over-collect locks read the live sums, not these columns. The list's
  `invoiced` / `collected` / `outstanding` / `stage` read the columns.
- `typology_id` and `configuration_label` are the configuration that was booked.
  `project_typology_id` points at the project's row and nulls when that row is
  deleted, which a configuration-editor save does. The snapshot stays, so Form 6
  keeps the unit type and the label. Nothing is backfilled.
- Never sum totals over a scope carrying `includes(:invoices, :collections)` — it becomes a LEFT
  JOIN and counts a booking once per associated row, inflating revenue.
  `Booking.money_totals` re-selects by id for exactly that reason.
- `firms.form6` is the MahaRERA Form 6 answers (jsonb). Unknown keys are dropped on write.
  The return is only for a firm whose city is in Maharashtra.

Invoice numbers are entered by the broker (`INV-2026-041`) so they match what was raised outside
the system, and are unique per firm. Cancelling an invoice is not built — the design shows no
control for it.


### Ancillary

**`notifications`** — firm-scoped inbox: `user_id`, `kind` (`followup_due`, `test`, `training_published`, `marketplace_enquiry`, `inbound_enquiry`, `facebook`, `match_digest`, `website_enquiry`, `broker_report_received`, or `broker_report_reviewed`), `title`, `body`, `read_at`, `data`, `dedupe_key` unique per user. A website enquiry mints that key when the form is accepted, so a retry of the mail job does not add a second row. A broker report opens `/brokers/<firm id>` (`data.page` `brokers`).

**`marketplace_enquiries`** — one row per microsite form submission (`enquiry_id` unique). A repeat of that id does not create another lead.

**`lead_projects.withdrawn_at`** — set when LaunchIQ withdraws the marketplace project. The catalog row and the firm's copies are archived. A later upsert clears it.

**`push_subscriptions`** — one browser per row: `user_id`, `auth_session_id`, encrypted `endpoint` / `p256dh` / `auth_key`. Deleted when the session is revoked.

**`notification_dispatch_states`** — global watermark (`key`, `last_dispatched_at`). Not firm-scoped. The follow-up scanner's first run only plants the cursor.
**`news_articles`** — global, platform-published: `category`, `title`, `body`,
`read_minutes`, `published_at`, image.

**`trainings`** — **built**, global (no `firm_id`, like `cities`): `title`,
`description`, `intro_text` (plain text), `instructions_text` (blank = the app's
default steps), `language` (`hinglish` / `en` / `mr`), `status` (`draft` /
`active` / `archived`), `valid_upto` (null = never), `podcast_url`,
`podcast_duration_seconds`, `created_by_admin_user_id`, `published_at`, plus
`banner`, `document` and `podcast` attachments. Caps live on the model, not in
`UploadPurpose`: ops upload straight from the admin form. `generating` joins the
status list when podcast generation is wired. Activation needs the title,
description, intro text, banner and PDF; **a podcast is not required** — the
guide is the training, and audio can be attached later without republishing.

**`training_notes`** — **built**, firm-scoped: `user_id`, `training_id`, `body`,
unique on `(user_id, training_id)`. One running note per broker per training.

### Reports

No tables. All four report shapes are grouped queries over the above:

| Report | Reads |
| --- | --- |
| Source × status matrix | `leads` grouped by `lead_source_id` × `lead_status_id` (one row per source, not per category), date-filtered on `created_at` |
| Dead leads by month | `lead_status_changes` into a status where `is_dead`, plus `leads.created_at` for the generated column. Months come from the selected range |
| Bookings by month | `bookings` counts on `booked_on`, `invoices` / `collections` for the followup columns. Ignores a lead status filter |
| Revenue by month | Same bookings, amounts instead of counts. Ignores a lead status filter |

Materialised views are a later optimisation, and only if measurement asks for
them.

---

## Out of scope in this build

- **Payment gateway** — subscriptions are ops-managed by hand.
- **Broker user CRUD in the admin panel** — the super admin is created with the
  firm; the detail page lists users read-only.
- **Audit log viewer** — the table is written, the screen is not built.
