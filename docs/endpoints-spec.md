# Endpoints the app needs from the site

Written 24 Dec 2026 for the site agent. Everything below follows the shape the app already speaks.

## Envelope (same as every existing route)

- Base: `https://alsrori.com/apis/php/` with the app key and HMAC headers the app already sends.
- GET: parameters in the query string. POST: a form-encoded body map (exactly like `groups/join`).
- The app reads the transport status and then `body.data`. Every route answers:

```json
{"status": 200, "data": { ... }}
```

- Errors: the same envelope with a non-200 `status` and a `message` string the app shows as-is.
- Paging (any list): `data.paging = {"page": 1, "has_more": false}`. `page` is one-based.

## 1. Groups

Row shape reused everywhere (this is what `groups/list` already returns, unchanged):
`group_id, group_name, group_title, group_picture, group_members, group_privacy, i_joined,
group_admin, category_id, category_name, monetization` (null or `{price, period, period_num, plan_id}`).

| Route | Method | Parameters | `data` |
|---|---|---|---|
| `groups/create` | POST | `name` string, `username` string (the slug under `/groups/<username>`, letters/digits/dots), `privacy` string `public\|closed\|secret`, `category_id` int, `description` string optional, `cover` int optional (media id) | `{group: <row>}` |
| `groups/update` | POST | `group_id` int, plus any of `name`, `username`, `privacy`, `category_id`, `description`, `cover` | `{group: <row>}` |
| `groups/members` | GET | `group_id` int, `page` int | `{members: [{user_id int, user_name string, user_fullname string, user_picture string, role "member\|moderator\|admin", joined_at ISO8601}], paging}` |
| `groups/member/remove` | POST | `group_id` int, `user_id` int | `{members_count: int}` |
| `groups/member/role` | POST | `group_id` int, `user_id` int, `role` string `member\|moderator\|admin` | `{role: string}` |
| `groups/requests` | GET | `group_id` int, `page` int | `{requests: [{user_id, user_name, user_fullname, user_picture, requested_at ISO8601}], paging}` |
| `groups/request/approve` | POST | `group_id` int, `user_id` int | `{members_count: int}` |
| `groups/request/decline` | POST | `group_id` int, `user_id` int | `{members_count: int}` |

Rules the app will mirror and the site must enforce: only an admin may call update / remove / role /
approve / decline; a member cannot remove or demote the owner; a secret group never appears in
`groups/list` for a non-member.

## 2. Events

Event row the app will read: `event_id, event_title, event_description, event_cover, event_start,
event_end (ISO8601 with offset), event_location, event_privacy ("public"|"private"), category_id,
category_name, host_id, host_name, i_going (bool), i_interested (bool), going_count, interested_count`.

| Route | Method | Parameters | `data` |
|---|---|---|---|
| `events/create` | POST | `title` string, `description` string, `start_at` ISO8601 with offset, `end_at` ISO8601 with offset, `location` string, `privacy` string, `category_id` int optional, `cover` int optional | `{event: <row>}` |
| `events/update` | POST | `event_id` int + any of the create fields | `{event: <row>}` |
| `events/delete` | POST | `event_id` int | `{deleted: true}` |
| `events/invite` | POST | `event_id` int, `user_ids` int[] | `{invited: int}` |
| `events/rsvp` | POST | `event_id` int, `answer` string `going\|interested\|declined` | `{answer: string, going_count: int}` |

`end_at` must be after `start_at`; the app validates this before calling and will show the site's
`message` if it still refuses.

## 3. Settings pages

| Route | Method | Parameters | `data` |
|---|---|---|---|
| `feed/settings/apps` | GET | — | `{apps: [{app_id int, app_name string, app_picture string, connected_at ISO8601, scopes: [string]}]}` |
| `feed/settings/apps/revoke` | POST | `app_id` int | `{apps: [...]}` (the list after the revoke) |
| `feed/settings/information` | GET | — | `{options: {information: bool, friends: bool, followings: bool, followers: bool, pages: bool, groups: bool, events: bool, posts: bool}}` — which sections this member actually has |
| `feed/settings/information` | POST | the same eight keys as booleans | `{request_id: int, message: string}` |

## 4. The scheduled filter

`GET feed/posts?section=scheduled&type=all|reel&page=N` — `type` optional, default `all`.
`data` keeps the shape the app already reads for a section (`posts` + `paging`).

## Not needed by the app (and why)

`/settings/market` and `/settings/funding` on the site are withdrawal-request pages (amount, method
PayPal / Skrill / bank / instaPay, minimum 50.00 EGP, and the withdrawal history). Moving money out
of the wallet is compiled out of the Play build on purpose (`kWalletTransferEnabled` in
`lib/utilities/pay_route.dart`): Google Play treats payouts as a licensed financial service. The site
keeps the feature; the app must not offer it.

## Where the app keeps these

One constant per route, so wiring an endpoint is a one-line change: `lib/utilities/groups_api.dart`
(`GroupsApi`), `lib/utilities/events_api.dart`, `lib/utilities/settings_apps_api.dart`,
`lib/utilities/settings_information_api.dart`, and `feedSectionRequest` in
`lib/screens/feed/feed_sections_screen.dart`.
