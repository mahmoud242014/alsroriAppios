# Site ↔ app parity sweep — 24 Dec 2026

Goal (Main, 24/12 13:05): every screen and function that exists on alsrori.com and is missing or
partial in the app, ordered by how often a member uses it; then ship the first 4–6 items in one
release for Android and iOS together.

## Method

1. The site's own navigation, read live on 24/12 (signed in): آخر الأخبار · خاصتي · محفوظ · مجدول ·
   ذكريات · مدير الإعلانات · المحفظة · اكتشف الأشخاص · الصفحات · المجموعات · المناسبات · ريلز ·
   شاهد · المدونات · السوق · التمويل · العروض · وظائف · الدورات · المنتديات · الأفلام · الألعاب ·
   المطوريين — plus the profile page tabs, the live section (`/live`), messages and settings.
2. Each site page is opened signed in and its action buttons listed; each action is then looked for
   in the app's code (screen + the API route it calls). An entry is a gap only when the site can do
   it and the app cannot, or when the app does it with something visibly missing.
3. Anything that needs money or a decision from the owner is listed separately at the end and not
   implemented. Anything that can only be judged on a phone goes on its own device-test list.

## Confirmed covered (checked, no gap)

- Section-level navigation: the drawer carries every section the site's menu carries (saved, reels,
  groups, pages, friends, ads, events, market, blogs, wallet, memories, funding, offers, jobs,
  courses, forums, movies, games, watch, packages, verification, points, developer portal), plus
  scheduled posts and memories through `feed_sections_screen.dart` (`kFeedSections`).
- Profile page: the site's ten tabs, its stats line and the handle under the name — shipped in
  2.2.103 (`f385064`).
- Settings: privacy and notification switches are editable and saved through the write seam in
  `settings_edit_screens.dart`; no "view only, edit on the site" banner remains anywhere in `lib/`.
- Stories: composer, editor and viewer exist (`story_composer_screen.dart`, `story_editor_screen.dart`,
  `story_viewer_screen.dart`).
- Live: the closed room flow — create with the closed flag, request entry, host queue with
  "viewer only / guest on screen / refuse", refusal message, approval that persists — proven on the
  site with two accounts on 24/12.

## Deliberately absent from the Play build (not a gap, policy)

- Peer-to-peer transfer, bank withdrawal and bank top-up are compiled out of the Android build
  (`kWalletTransferEnabled`, `kBankTopupEnabled` in `lib/utilities/pay_route.dart`): Google Play
  treats money movement and payouts as a licensed financial service. The site keeps them.

## Done in this sweep

- **Your addresses (عناوينك).** The site keeps the address book at `/settings/addresses`; the app had
  the same screen only inside the cart. It is now a row in settings, on the existing
  `AddressesScreen` and the market address routes (`addresses`, `address/insert|update|delete`).
  Commit `5c922a2`.

## Confirmed site settings pages with no app screen and no discoverable API

Read live on 24/12. The site renders them server-side (no `/apis/` call on the page), and the app's
own route list has nothing for them, so building them means inventing endpoints — left for a
decision, not guessed:

- `/settings/membership` — membership plan + history ("ترقية الحساب", "السجل").
- `/settings/market` — market/store settings.
- `/settings/funding` — funding settings.
- `/settings/apps` — connected apps.
- `/settings/information` — your information / data.
- `family-verification.php` — the family verification page (the app has `FamilyScreen`, needs a check).

## Found on 24/12, afternoon pass

- **/scheduled** ("المنشورات المجدولة"): the site's page carries its own filters — «الكل» and «ريلز».
  The app's section screen (`feed_sections_screen.dart`) renders the list with no filter at all —
  that part is a real, cheap gap. Per-item actions come from `PostCard`, which already calls
  `feed/post/edit` and `feed/post/delete` for the member's own posts, so those are covered.
- **/saved** and **/memories**: pages exist and the app has the same sections; their per-item
  actions still need the same check.
- The address book is done (settings row on `AddressesScreen`).

## Real gaps that need a site endpoint (checked live, 24/12 evening)

- **Create a group.** The site's `/groups` has a «مجموعاتي» tab with a full create form: group name,
  group username (posted under `https://alsrori.com/groups/<username>`), privacy (public / closed /
  secret) and a category. The app has only `groups/get|join|leave|list|post/approve|post/decline` —
  no create, no edit, no member management. The form's action is a JS handler in an external script;
  no `/apis/` route is visible on the page, so the endpoint has to come from the site side.
- **Create an event.** Same shape: the site's `/events` has a «إنشاء مناسبة» button; the app has only
  `events/list`.
- **Settings pages with no app API**: `/settings/membership`, `/settings/market`, `/settings/funding`,
  `/settings/apps`, `/settings/information` (server-rendered PHP, no `/apis/` call on the page).

## Open — to verify page by page

- Settings sub-pages: account details, security (2FA, sessions), blocking, languages, theme, delete
  account — which site fields exist there and which the app does not expose.
- Saved / Scheduled / Memories: what the site lets a member do on each (edit, reschedule, remove).
- Market: cart, orders, product edit, offers, funding — what the site's product page allows that the
  app does not.
- Groups and pages: admin actions (members, requests, roles) on the site vs the app.
- Events: create/edit, invitations, attendance.
- Forums, courses, jobs, movies, games: the member's own-content actions.
- Messages: attachments, voice, calls, group threads.
- Ads manager: fields and numbers (already known partial: real numbers need a live campaign, which is
  the owner's decision).

## Owner decisions / money (out of scope for this release)

- A live ad campaign with real spend, to compare ads numbers end to end.
