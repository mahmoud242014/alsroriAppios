# Feature coverage: what the app does, and what it does not (honest list)

Read from the source and the site API routes. "Wired" means the screen calls a real site API route. Nothing below was run on a phone.

## Wired to the site API (code present, partly tested on web with a fake server)
- Sign in, sign up, 2-step code, account activation and resend, password reset (3 steps), first-run Getting Started, contact-us form, static pages, countries / genders / custom fields.
- Feed: post list with images, reactions (add, change, remove), comments (read, write), share. Error and retry states.
- Posts: create a post (text and up to 10 photos, audience fixed to Public), edit text, delete, for the viewer's own posts (menu on the post). Server routes feed/post/publish, edit, delete are live and registered (return 401 when logged out). Tested on web against a fake server only. The photo upload path and the live routes have not been run with a real session.
- Profile page (cover, avatar, bio, friends count, the user's posts) opened by tapping a post author. Friend actions: add, cancel request, confirm, delete request, unfriend (with confirm), follow, unfollow. Friends list (own, or another user's if their privacy allows) and a Requests tab. Server routes feed/connect, feed/friends, feed/friend_requests are deployed; the profile response now carries the relation state. Tested on web against a fake server only (success, 500 error with Retry). Not run against the live site.
- Discover (compass icon in the feed bar): Pages, Groups, Events lists (Suggested / Mine) with Like/Unlike, Join/Leave, Go/Interested actions. Server routes feed/directory (read only) and the page-like, group-join, event-go family through feed/connect are deployed. Live read-only lists were fetched once (1 page, no groups or events exist on the site). List-only: there are no page timelines, group feeds, event detail pages, or create/manage screens. Fixture tested on web (page-like, group-join, event-go sent correctly); not run against the live site.
- Reels: full-screen vertical pager (swipe up/down), one video plays at a time and the outgoing video is disposed, loops, mute toggle, like (unlike), comments sheet, share, author tap opens profile, caption, scrub bar, error + Retry, pagination. Videos: browsable list, native player page (play/pause, scrub, mute), like / comment / share. Reel and video posts in the feed show a play tile that opens them. All from feed/posts?filter=reel|video (already live). Tested on the web build with local generated test clips and a fake server: swipe changed the playing clip, mute, like request, comments sheet. Explicit Play/Pause button on reels and the player page; playback pauses when a profile is opened over it and resumes on return, stops when the screen is left, pauses when the app goes to background (background pause is code only, not exercised). Tapping the video itself to pause is unverified in the browser (the video layer swallows the tap). NOT tested: touch swipe on a phone, real audio output, real site clips (4 live reels, 0 live videos; one live reel is a .mov that some Android devices may not play), uploading reels/videos (not built), reel audio/music tracks, view counting.
- Comments (shared sheet used by feed, reels and videos): author name and avatar, HTML entities decoded, like, reply (one level, as on the site) with View replies, edit and delete own comments (delete asks to confirm), Retry on failure. Server routes feed/replies, feed/comment (now with reply_to), feed/comment/delete, edit, react are deployed (401 logged out; one live read-only replies call returned 200). Tested on web with a fake server (like, reply, edit, delete OK and delete 500). Fixed a bug found on the way: the old sheet read non-existent comment_author_name fields, so real comment authors would have shown blank. Not built: comment photos and voice notes, reply-to-reply threading, comment pagination.
- Stories: tray, viewer, own-story viewer list, composer and editor (publish route exists).
- Notifications list.
- Chat: conversation list and conversation screen, messages, send, delete, reactions, typing, seen, leave, photos, video, voice notes, conversation info, contacts, call history list.
- Search (searches the chat contacts only).
- Settings: language, theme, blocked users, delete account, report, OneSignal push registration.
- Floating dock navigation, Arabic / RTL, night mode.

## Server routes that exist, but the app has no screen for them
- `feed/search` (site-wide search), `feed/post` (single post), `feed/story/react`, `feed/modules` (read-only list of which site modules are switched on).

## NOT in the app at all (no screen and no server route yet)
- Creating reels/videos, poll, feeling, location, scheduled and link posts; posting on pages, groups or events.
- Comment photos / voice notes.
- Profile editing, cover and avatar change, poke, block, top friends, followers/following lists.
- Blogs, marketplace, reels, watch / videos, jobs, courses, funding, offers, forums, movies, games.
- Wallet, packages and payments, monetization, ads.
- Live streaming, audio and video calls (the site has these switched off).
- Social login (switched off on the site).

## Not verified
- No Android or iOS build of this exact source has finished (the build box ran out of memory). iOS has never been built.
- Nothing was tested on a real device. Share (success path), story publish, uploads and push are untested end to end.
- Public write actions (react, comment, share, publish) have never been exercised against the live site with approved test content, except one accidental reaction removal during a test (reported to the owner).

## Site modules (from feed/modules on the live site, flags only)
ON: friends, pages, groups, events, blogs, market, forums, movies, games, jobs, courses, offers, funding, reels, videos, watch, photos, polls, memories, directory, ads, wallet, packages, points, gifts, pokes, support_center, stories, chat, two_factor, discover/popular posts, trending hashtags, wall posts, voice-note posts, colored posts, activity posts, scheduled posts, tips, monetization, AI posts, rich text posts, comment photos.
OFF: live, audio/video calls, social logins, post approval, geolocation, gif, affiliates, merits, captcha, invitations, paid modules and payment gateways.
The app covers only the items listed under "Wired". Everything else ON above still has no native screen.

## Core parity gaps that stay open (not forgotten)
- Post audience selection (composer is fixed to Public).
- Profile editing, cover and avatar change.
- Comment photos / voice notes.
- Native photo upload path is untested.
- Comments: own-comment menu moved beside the bubble (was clipped at right edge for nested replies). Keyboard inset untested.

## Explore (read-only): blogs, market, jobs, courses, funding, offers, polls
- Uses existing `GET /feed/posts?filter=` (no new write routes). Controller now also turns `cover_image` into absolute upload URLs.
- Fixture-tested on web: Blogs, Market, Jobs, Courses, Offers, Polls lists and blog/poll detail. Funding not screenshotted.
- Live site currently has 0 items of these types, so real-data rendering is untested.
- NOT in the app: applying, buying, donating, claiming, voting, creating any of these, pagination.

## Functional milestone 7: profile edit + poll voting
- `POST /feed/profile/edit` (sections work, location, education, social; fixed field whitelist; calls the site's own settings()). Own profile now returns `editable` values. Edit Profile screen with per-section Save, Saved state and error snackbar with Retry.
- `POST /feed/poll/vote` (vote, unvote, change) using the site's add_vote/delete_vote/change_vote. Poll detail has tappable options with local count update after a 200.
- Fixture-tested on web only. Never run against the live site. Live server-side behavior of both routes is untested (only 401 logged-out checked).
- NOT editable in the app: name, birthday, biography, email, phone, password, avatar, cover.

## Milestone 8: page / group / event detail screens
- `GET /feed/space?type=page|group|event&id=` (read only). Pages public. Groups/events return posts only when public or the viewer is a member/going/interested/invited; secret ones look missing to others. Small field whitelist. Tapping an item in Discover opens it, with Like/Join/Go/Interest actions (same /feed/connect whitelist).
- Fixture-tested on web: page with posts, closed group locked, Join to Cancel request. Event screen not screenshotted. Not run live (401 logged out only). Cover/picture URLs untested with real data.
- NOT in the app: posting inside a page/group/event, admin tools, members list, pagination.

### /feed/space access rules (verified against the site's own group.php / event.php / page.php)
Rules were copied from those files, not approximated: secret hides unless approved member, invited, node admin or site admin/moderator; closed shows posts only to approved members (groups) / any membership row (events), node admin or site staff; monetized pages/groups lock unless subscribed/admin/staff. `server_tests/` runs the real feedSpace() under PHP (WASM) against 33 mock-user cases (stranger, pending, invited, approved, admin, site admin/moderator, paid): all pass. This is a mock of the core class, not a live multi-account test; post-level visibility is whatever get_posts() already enforces.

## Wallet and points (read-only) tab in Explore
- `GET /feed/wallet`: balance, recent wallet transactions, points and points log. No transfer, withdraw, top-up, tip or purchase route exists in the app or the module. Not run live (401 logged out only); no PHP harness case yet.
- Layout: an earlier fixture screenshot looked clipped because it was taken while the tab pager was still settling. A widget test at 390px (`test/wallet_layout_test.dart`: card and footnote right edges <= 390) passes, and a settled 728px fixture screenshot fits fully. Still not checked on a device.

## Forums (read-only)
GET /feed/forums (tree), ?forum_id= (threads, offset paging), ?thread_id= (thread + replies). Mirrors site forums.php read views (module switch only). Plain SQL with int casts, no pager/template globals, no view counter update. Tested: PHP-WASM mock harness (server_tests/forums_h.php) and Flutter web fixture only. Live behaviour untested beyond 401. Posting threads/replies, edit, delete, search, my-threads are NOT in the app.

## Pagination (client side)
Explore lists: Load more using feed/posts offset + has_more, de-duplicated by post_id. Comments sheet: Load more via feed/comments offset (page index), appended and de-duplicated by comment_id, the button hides after an empty page (the server returns no has_more for comments). Tested on web fixture only. Discover (pages/groups/events), profile posts and friends lists are still single-page in the app.

## Discover pagination, bio edit, wallet harness
- Discover (pages/groups/events): Load more via feed/directory offset (page index), de-duplicated, button hides after an empty page. Web fixture only.
- Bio edit: POST /feed/profile/edit section=bio updates ONLY user_biography of the signed-in user (max 1000 chars, tags stripped). The site's own 'profile' settings section was deliberately not reused: it rewrites name, gender, country, birthdate, relationship, website and custom fields in one UPDATE. Tested with a PHP-WASM mock (server_tests/bio_h.php, which uses a mock secure()); not run against the real database. Name, birthdate, avatar, cover, email, phone, password remain not editable in the app.
- Wallet route whitelist and disabled-module output covered by the same mock harness. No financial action exists in the app.

## Bio route hardening
Bio save is allowed only when the site setting biography_info_enabled is on (same gate as the site's settings template; the editable.bio block is returned only then and the app hides the Bio section otherwise). Storage uses the site's own secure() (htmlentities + real_escape_string, quoted) exactly like the site's profile section does for user_biography, bound to the signed-in user's id; strip_tags removed to match the site. The site itself sets no length limit; the app route caps at 1000 characters (a deliberate difference). The mock harness secure() now mirrors the real function's code, but it is still a mock: real-DB behaviour is untested.

## Profile posts and friends pagination
Profile posts: Load more via feed/profile offset using has_more, de-duplicated. Friends list: Load more via feed/friends offset, hides after an empty page. Friend requests list is still single-page. Web fixture only; profile append verified by a third card appearing under the first two (its text was below the fold and not pixel-verified), friends append not screenshotted.

## Audience selection (own timeline posts)
Composer offers Public / Friends / Only me. The publish route already validated privacy in (me, friends, public) and forces public when the site's newsfeed_source is all_posts (same rule as the site's post.php). To avoid a silent downgrade, GET /feed/modules now returns audience_choice (0 when all_posts) and the app shows the picker only when it is 1; the publish response also returns the effective privacy. Fixture-verified request body {message, privacy: friends} (fake backend, no live post). The audience_choice=0 path (plain Public label) was not screenshotted. Not covered: audience for group/page/event posts, editing a post's audience, custom audiences.

## Audience: no silent downgrade (supersedes the previous audience note)
feed/post/publish now REJECTS (before publisher(), nothing written) any me/friends audience when the site is in all_posts mode, with message audience_not_available. The app, on that response, hides the picker, resets to Public, re-reads feed/modules and shows "Nothing was posted. Review the audience and tap Post again." Picker is shown only when feed/modules reports audience_choice=1; if that read fails the app shows a fixed Public label and sends privacy=public explicitly. Tests: server_tests/pub_h.php (PHP-WASM mock: all_posts + friends/me rejected with publisher calls=0; default mode passes friends/me/public; no field or bogus value handled) and web fixture (stale picker rejected, module read failure, audience_choice=0). Mock/fixture only; live newsfeed_source value not read.

## Composer module-read failure
Unknown audience capability blocks Post, keeps selection, shows Retry. Fixture-tested (MODFAIL_AFTER+STALE): 1 rejected publish, 0 after failure. Initial-failure and Friends-label display not re-shot. Untested on live/device.

## Reel/video publish (M14)
feed/post/publish accepts reel|video (source from data/upload type video|reel, handle publisher-*), checks can_add_reels/can_upload_videos, ownership via users_uploads_pending, video_category, runs ffmpeg_convert after response when ffmpeg_enabled. Mock harness pub_m.php: 13 cases + modules caps. Controller deployed (401 logged out). App: Video/Reel tiles gated by caps, category picker, 2MB chunked upload. UNTESTED: real picker, real upload, live route, ffmpeg path on host, .mov. Thumbnails not sent.

Chunk upload loop extracted to lib/utilities/chunk_upload.dart; flutter test test/chunk_upload_test.dart: 4/4 pass with local fixture files (byte-exact reassembly, ordering, no empty trailing chunk, error on middle chunk, cleanup). The real multipart request and host reassembly remain untested. ffmpeg_enabled on the host is unknown (public app/settings does not expose it); with ffmpeg off the site creates no thumbnail, the app shows its placeholder.

## M16 thumbnails, Movies, Games
feed/post/publish takes optional thumbnail (photos/ source owned via users_uploads_pending); app extracts a JPEG poster with video_thumbnail (native only, failure never blocks posting) and uploads it as a photo. Mock: 5 thumbnail cases. NEW read-only routes feed/movies and feed/games (deployed, logged-out 401, mock harness mov_h.php, no write SQL, locked paid movies return no source). Live read-only: movies 0 items/18 genres, games 1 item. App: Movies and Games tabs in Explore (genre chips, search, load more, detail). Movie playback: uploaded/link via chewie, youtube/vimeo and games open externally. Paying for movies not in app. Game detail does not log "played". UNTESTED: native poster extraction, real video playback, external launch, live movie detail (0 movies).

## M17 poll creation + movie/game access alignment
feed/post/publish accepts poll_options (site post.php rules: <=255 chars, no duplicates, blank skipped, >=2, question required; can_add_polls_posts; no mixing with photos/media). 12 mock cases. App composer Poll tile, 2-10 option fields. Movies/games access now match movies.php/games.php: module switch gates all, watch/play permission gates the page only; search includes stars. Not covered: live poll publish, device.

## Forum writes
POST /feed/forums/thread and /feed/forums/reply deployed (mock harness 12 cases). App: New thread / Reply sheets. Fixture-verified thread post only (reply UI not driven; live untested).

## Avatar/cover
Edit profile has Change profile photo / Change cover photo using the existing data/upload handler (handle picture-user / cover-user; the site handler sets the picture and records the post itself). Unverified: picker/upload on device, live.

## Crop
crop_your_image (pure Dart) added; avatar (circle, 1:1) and cover (1296:360) are cropped before upload. flutter test test/crop_screen_test.dart passes (800x600 -> square). Device picker/upload unverified.

Crop update: interactive mode zoomed the image so a 2000x1200 cover cropped to 645x179; switched to non-interactive with a full-size initial rect (2000x555). Test asserts cover >= 1296x360 and avatar >= 150px. Avatar below 150px is blocked in-app; a cover below 1296x360 shows a warning and is sent (site enforces only when limit_cover_photo is on).

Friend requests: Load more pages (offset 0,1,2 in fixture), resets to page 1 after confirm/delete.

## M23: job apply / course enroll
- Server: POST /feed/job/apply, /feed/course/apply (mirrors site do=apply rules plus stricter validation). Deployed; mock harness 22 cases (server_tests/run8.mjs). Not run against the live host with a real application.
- App: ApplyScreen (form, questions, year dropdowns). Fixture-driven only. CV upload not in app (gap). Offer claim, blog/product/job/course creation still open. Purchase/donation unsupported gaps.

- M23b: serializer verified from source (feed uses the site get_posts/get_post, which adds question_N_options for multiple choice); app now blocks submit with a message if a titled question is unrenderable. Course action is "Apply" (site wording: applied for this course). test/apply_screen_test.dart 5/5.

## M24: blog creation (timeline only, free blogs only)
- Server POST /feed/blog/publish (deployed 18:00, controller+router md5 verified) calls the site post_blog(); refuses when paid_blogs_enabled (never charges wallet). feed/modules now also returns can_write_blogs and blog_categories. Mock server_tests/bl_h.php 9 cases pass.
- App: Write article button on Explore > Blogs (only if site allows and blogs are free), BlogWriteScreen (title, category, text). No cover, tags, references, tips, paid, page/group targets. Fixture-tested only.

- Workflow ios job moved macos-14 -> macos-15 (macos-14 image retired). Never executed.
