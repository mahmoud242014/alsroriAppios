/* Isolated fixture test: NO live token, NO live backend.
   - fake token 'FIXTURE'
   - Chrome resolver blocks alsrori.com at the network layer
   - every alsrori.com request is answered from an in-memory fake backend; anything not whitelisted is DENIED+logged */
const puppeteer = require('puppeteer-core');
const fs = require('fs');
const BASE = 'http://localhost:8092';
const SHOTS = '/home/sandbox/alsrori/webshots';
const settings = JSON.parse(fs.readFileSync(SHOTS + '/fixture_settings.json'));
const mk = (id, text, reaction) => ({ post_id: String(id), post_author_name: 'Fixture Author', user_name: 'fxfriend', user_type: 'user', post_author_picture: '', post_author_verified: '0',
  text_plain: text, time: '2026-10-01 10:00:00', privacy: 'public', photos: [], comments: 0, shares: 0,
  manage_post: true, i_react: !!reaction, i_reaction: reaction || null, reactions_total_count: reaction ? 1 : 0 });
let posts = { '101': mk(101, 'fixture post A (no reaction)', null), '102': mk(102, 'fixture post B (viewer Love)', 'love') };
const log = [];
let rel = { friendship: 'add', following: 'follow' };
const prof = () => ({ profile: { user_id: '55', user_name: 'fxfriend', user_fullname: 'Fixture Author', user_picture: '', user_cover: '', user_biography: 'Bio of the fixture user', user_verified: '0', friends_count: '3', is_me: !!process.env.OWN, editable: process.env.OWN ? { bio: { biography: 'Bio of the fixture user' }, work: { work_title: 'Engineer', work_place: 'Alsrori', work_url: '' }, location: { city: 'Cairo', hometown: '' }, education: { edu_major: '', edu_school: 'Cairo University', edu_class: '' }, social: { facebook: '', twitter: '', youtube: '', instagram: '', twitch: '', linkedin: '', vkontakte: '' } } : undefined, i_follow: false, is_friend: rel.friendship === 'remove', friendship: process.env.OWN ? 'me' : rel.friendship, following: rel.following }, posts: Object.values(posts) });
const frs = [{ user_id: '55', user_name: 'fxfriend', user_firstname: 'Fixture', user_lastname: 'Author', user_picture: '' }];
let cms = [{ comment_id: '1', author_name: 'Sara Fixture', author_picture: '', text_plain: 'First comment &hearts; hello', replies: '1', i_react: false, reactions_total_count: 0, edit_comment: false, delete_comment: false },
  { comment_id: '2', author_name: 'Me Fixture', author_picture: '', text_plain: 'My own comment', replies: '0', i_react: false, reactions_total_count: 0, edit_comment: true, delete_comment: true }];
let reps = { '1': [{ comment_id: '11', author_name: 'Omar Fixture', author_picture: '', text_plain: 'A reply here', replies: '0', i_react: false, reactions_total_count: 0, edit_comment: false, delete_comment: false }] };
let nextc = 50;
let reqs = [{ user_id: '77', user_name: 'fxasker', user_firstname: 'Request', user_lastname: 'Sender', user_picture: '' }];
let mode = 'ok'; const spState = {};
let forcedNow = false, modCalls = 0;
const ok = (data) => ({ status: 200, contentType: 'application/json', body: JSON.stringify({ status: 'success', data: data || [], timestamp: 'fx' }) });
const wait = (ms) => new Promise(r => setTimeout(r, ms));
(async () => {
  const probe = process.argv[2] === 'probe';
  const browser = await puppeteer.launch({ executablePath: '/usr/bin/google-chrome', headless: 'new',
    args: ['--no-sandbox', '--disable-gpu', '--autoplay-policy=no-user-gesture-required', '--lang=' + (process.env.CLANG || 'en-US'), '--disable-dev-shm-usage', '--user-data-dir=/tmp/chrome-fx3',
      '--disable-web-security', '--host-resolver-rules=MAP alsrori.com ~NOTFOUND, MAP *.alsrori.com ~NOTFOUND'] });
  const page = await browser.newPage();
page.on('console', m => console.log('CON', m.text().slice(0,200))); page.on('pageerror', e => console.log('ERR', String(e).slice(0,300)));
  await page.setViewport({ width: 390, height: 844, deviceScaleFactor: 2 });
  if (probe) { /* control: interception OFF, prove the live host is unreachable from this browser */
    await page.goto(BASE, { waitUntil: 'domcontentloaded' });
    const r = await page.evaluate(() => fetch('https://alsrori.com/apis/php/feed/post/unreact', { method: 'POST', body: '{}' }).then(x => 'REACHED ' + x.status).catch(e => 'BLOCKED ' + e.message));
    console.log('PROBE live host POST:', r); await browser.close(); return;
  }
  await page.setRequestInterception(true);
  page.on('request', (req) => {
    const u = req.url();
    if (!/alsrori\.com\/apis\/php\//.test(u)) return req.continue();   /* local app assets (+ non-API) */
    const path = u.replace(/^.*\/apis\/php/, '').split('?')[0]; const m = req.method();
    let body = {}; try { body = JSON.parse(req.postData() || '{}'); } catch (e) {}
    if (m === 'GET' && path === '/app/settings') return req.respond({ status: 200, contentType: 'application/json', body: JSON.stringify(settings) });
    if (m === 'GET' && path === '/feed/posts' && /filter=(reel|video)/.test(u)) {
      const f = u.match(/filter=(\w+)/)[1];
      const mkm = (id, n, kind) => ({ post_id: String(id), post_type: kind, post_author_name: 'Creator ' + n, post_author_picture: '', user_name: 'fxfriend', user_type: 'user', text_plain: kind === 'reel' ? 'Reel number ' + n + ' caption #fixture' : 'Fixture video title ' + n,
        time: '2026-10-01 10:00:00', privacy: 'public', photos: [], comments: n, shares: 0, views: 100 * n, manage_post: false, i_react: n === 2, reactions_total_count: n === 2 ? 5 : n,
        [kind]: { source: 'http://localhost:8092/' + (kind === 'reel' ? 'fx_r' + n : 'fx_v1') + '.mp4', thumbnail: '' } });
      const list = f === 'reel' ? [mkm(301, 1, 'reel'), mkm(302, 2, 'reel'), mkm(303, 3, 'reel')] : [mkm(311, 1, 'video'), mkm(312, 2, 'video')];
      return req.respond({ status: 200, contentType: 'application/json', body: JSON.stringify({ status: 'success', data: list, has_more: false }) });
    }
    if (m === 'GET' && path === '/feed/posts' && /filter=(article|product|job|course|funding|offer|poll)/.test(u)) {
      const f = u.match(/filter=(\w+)/)[1];
      const base = (id, t) => ({ post_id: String(id), post_type: t, post_author_name: 'Fixture Seller', user_type: 'user', text_plain: '' });
      const D = {
        article: [{ ...base(401, 'article'), blog: { title: 'How we built the app &amp; why', text: '<p>First paragraph of the article.</p><p>Second paragraph with more words.</p>', cover: '', category_name: 'Tech' } }],
        product: [{ ...base(402, 'product'), photos: [], product: { name: 'Used bicycle', text: 'Good condition', location: 'Cairo', price_formatted: 'EGP 1,500', category_name: 'Sports' } }],
        job: [{ ...base(403, 'job'), job: { question_1_title: 'Why do you want this job?', question_1_type: 'free_text', question_2_title: 'Can you work remotely?', question_2_type: 'yes_no_question', question_3_title: '', title: 'Flutter developer', location: 'Remote', type_meta: 'Full Time', salary_minimum: '1000', salary_maximum: '2000', salary_minimum_currency: { code: 'USD' }, pay_salary_per_meta: 'Month', cover_image: '' } }],
        course: [{ ...base(404, 'course'), course: { title: 'Arabic calligraphy', location: 'Online', fees: '50', candidates_count: 7, cover_image: '' } }],
        funding: [{ ...base(405, 'funding'), funding: { title: 'Help build a library', amount: '1000', raised_amount: '250', funding_completion: 25, cover_image: '' } }],
        offer: [{ ...base(406, 'offer'), offer: { title: 'Shoes', meta_title: '20% Off Shoes', description: 'Valid this week' } }],
        poll: [{ ...base(407, 'poll'), text_plain: 'Which feature next?', poll: { options: [{ option_id: '1', text: 'Dark mode', votes: 6 }, { option_id: '2', text: 'Stickers', votes: 2 }] } }],
      }[f];
      const pg = +(new URL(u).searchParams.get('offset') || 0);
      if (f === 'article') { const D2 = pg ? [{ ...base(409, 'article'), blog: { title: 'Page two article', text: '<p>Loaded by Load more.</p>', cover: '', category_name: 'News' } }] : D; return req.respond({ status: 200, contentType: 'application/json', body: JSON.stringify({ status: 'success', data: D2, has_more: !pg }) }); }
      return req.respond({ status: 200, contentType: 'application/json', body: JSON.stringify({ status: 'success', data: D, has_more: false }) });
    }
    if (m === 'GET' && path === '/feed/posts') return req.respond(ok(Object.values(posts)));
    if (m === 'GET' && ['/feed/stories', '/feed/notifications'].includes(path)) return req.respond(ok([]));
    if (m === 'GET' && path === '/feed/profile') { const pg = +(new URL(u).searchParams.get('offset') || 0); const d = prof(); if (pg) { d.posts = [mk(990, 'older profile post (page 2)')]; d.has_more = false; } else d.has_more = true; return req.respond(ok(d)); }
    if (m === 'GET' && path === '/feed/comments') { const pg = +(new URL(u).searchParams.get('offset') || 0); return req.respond(ok(pg === 1 ? [{ comment_id: '900', author_name: 'Older Commenter', author_picture: '', text_plain: 'Older comment from page two', replies: '0', i_react: false, reactions_total_count: 0, edit_comment: false, delete_comment: false }] : pg > 1 ? [] : cms)); }
    if (m === 'GET' && path === '/feed/replies') return req.respond(ok(reps[new URL(u).searchParams.get('id')] || []));
    if (m === 'POST' && ['/feed/comment', '/feed/comment/delete', '/feed/comment/edit', '/feed/comment/react'].includes(path)) {
      log.push({ mode, path, body });
      if (mode === 'error500') return req.respond({ status: 500, contentType: 'application/json', body: '{"status":"error"}' });
      if (path === '/feed/comment') {
        const c = { comment_id: String(nextc++), author_name: 'Me Fixture', author_picture: '', text_plain: body.message, replies: '0', i_react: false, reactions_total_count: 0, edit_comment: true, delete_comment: true };
        if (body.reply_to) { (reps[body.reply_to] = reps[body.reply_to] || []).push(c); cms.forEach(x => { if (x.comment_id === body.reply_to) x.replies = String((+x.replies) + 1); }); } else cms.push(c);
      }
      if (path === '/feed/comment/delete') { cms = cms.filter(x => x.comment_id !== body.id); }
      if (path === '/feed/comment/edit') { cms.forEach(x => { if (x.comment_id === body.id) x.text_plain = body.message; }); }
      return req.respond(ok({}));
    }
    if (m === 'GET' && path === '/feed/space') {
      const q = new URL(u).searchParams; const t = q.get('type');
      const info = { page: { id: 1, title: 'Fixture Page', picture: '', cover: '', description: 'A page about fixtures', count: 12, privacy: 'public', i_am_in: spState.page || 'off' },
        group: { id: 3, title: 'Fixture Group', picture: '', cover: '', description: 'Closed group', count: 40, privacy: 'closed', i_am_in: spState.group || 'off' },
        event: { id: 4, title: 'Fixture Event', picture: '', cover: '', description: 'Come along', count: 5, interested: 9, location: 'Cairo', start: '2026-12-01 18:00:00', privacy: 'public', i_am_in: spState.event || 'off' } }[t];
      const locked = t === 'group' && info.i_am_in !== 'approved';
      return req.respond(ok({ info, locked, posts: locked ? [] : Object.values(posts), has_more: false }));
    }
    if (m === 'GET' && path === '/feed/movies') {
      const mid = new URL(u).searchParams.get('movie_id');
      if (mid) return req.respond(ok(mid === '2' ? { movie_id: 2, title: 'Paid Film', description_plain: 'A paid film.', poster: '', release_year: '2021', duration: '100', stars: '', views: 3, is_paid: true, genres_list: [{ genre_id: 1, genre_name: 'Drama' }], can_watch: false } : { movie_id: 1, title: 'Free Film', description_plain: 'A free film about nothing.', poster: '', release_year: '2020', duration: '90', stars: 'A, B', views: 5, is_paid: false, genres_list: [{ genre_id: 1, genre_name: 'Drama' }], can_watch: true, source_type: 'youtube', source: 'https://youtu.be/abc' }));
      return req.respond(ok({ movies: [{ movie_id: 1, title: 'Free Film', poster: '', release_year: '2020', is_paid: false, genres_list: [{ genre_id: 1, genre_name: 'Drama' }] }, { movie_id: 2, title: 'Paid Film', poster: '', release_year: '2021', is_paid: true, genres_list: [{ genre_id: 1, genre_name: 'Drama' }] }], genres: [{ genre_id: 1, genre_name: 'Drama' }, { genre_id: 2, genre_name: 'Comedy' }], has_more: false }));
    }
    if (m === 'GET' && path === '/feed/games') {
      if (new URL(u).searchParams.get('game_id')) return req.respond(ok({ game_id: 1, title: 'Pool', description_plain: 'Play pool online.', thumbnail: '', source: 'https://example.invalid/pool', genres_list: [{ genre_id: 3, genre_name: 'Arcade' }] }));
      return req.respond(ok({ games: [{ game_id: 1, title: 'Pool', thumbnail: '', genres_list: [{ genre_id: 3, genre_name: 'Arcade' }] }], genres: [{ genre_id: 3, genre_name: 'Arcade' }], has_more: false }));
    }
    if (m === 'POST' && path === '/feed/blog/publish') { log.push({ mode, path, body }); return req.respond(ok({ post_id: 700 })); }
    if (m === 'POST' && (path === '/feed/job/apply' || path === '/feed/course/apply')) { log.push({ mode, path, body }); if (process.env.APFAIL) return req.respond({ status: 400, contentType: 'application/json', body: JSON.stringify({ status: 'error', message: 'You already applied for this job before' }) }); return req.respond(ok({ done: true })); }
    if (m === 'POST' && (path === '/feed/forums/thread' || path === '/feed/forums/reply')) { log.push({ mode, path, body }); if (process.env.FWFAIL) return req.respond({ status: 400, contentType: 'application/json', body: JSON.stringify({ status: 'error', message: "You can't add a thread to a main section" }) }); return req.respond(ok(path.endsWith('thread') ? { thread_id: 77 } : { reply_id: 88, thread_id: 5 })); }
    if (m === 'GET' && path === '/feed/forums') {
      const q = new URL(u).searchParams;
      if (q.get('thread_id')) return req.respond(ok({ thread: { thread_id: 5, title: 'مرحبا بالجميع', text_plain: 'أول موضوع في المنتدى', author_name: 'Sara Ali' }, replies: [{ reply_id: 1, text_plain: 'Welcome & thanks for the tips', author_name: 'Omar K', author_picture: '' }, { reply_id: 2, text_plain: 'رد ثاني', author_name: 'Lina M', author_picture: '' }], has_more: false, next_offset: 2 }));
      if (q.get('forum_id')) { const off = +(q.get('offset') || 0); return req.respond(ok({ forum: { forum_id: 1, forum_name: 'General' }, threads: off ? [{ thread_id: 7, title: 'Second page thread', snippet: 'page two', replies: 0, views: 1, author_name: 'Omar K' }] : [{ thread_id: 5, title: 'Welcome everyone', snippet: 'First thread in the forum', replies: 2, views: 40, author_name: 'Sara Ali' }, { thread_id: 6, title: 'Rules', snippet: 'Please read', replies: 0, views: 9, author_name: 'Admin' }], has_more: !off, next_offset: off ? 3 : 2 })); }
      return req.respond(ok({ forums: [{ forum_id: 1, forum_name: 'General', total_threads: 3, total_replies: 5, childs: [{ forum_id: 2, forum_name: 'Introductions', total_threads: 1, total_replies: 0 }] }, { forum_id: 3, forum_name: 'Support', total_threads: 0, total_replies: 0 }] }));
    }
    if (m === 'GET' && path === '/feed/modules') { if (process.env.MODFAIL || (process.env.MODFAIL_AFTER && modCalls >= 1)) return req.respond({ status: 500, contentType: 'application/json', body: '{}' }); const c = (process.env.AUD === '0' || forcedNow) ? 0 : 1; modCalls++; return req.respond(ok({ wallet_enabled: 1, blogs_enabled: 1, paid_blogs_enabled: process.env.PAIDBLOG ? 1 : 0, can_write_blogs: process.env.BLOG ? 1 : 0, blog_categories: process.env.BLOG ? [{ id: 4, name: 'Tech' }, { id: 5, name: 'Life' }] : [], audience_choice: c, can_add_reels: process.env.VID ? 1 : 0, can_upload_videos: process.env.VID ? 1 : 0, can_add_polls_posts: process.env.VID ? 1 : 0, video_categories: process.env.VID ? [{ id: 2, name: 'Fun' }, { id: 3, name: 'News' }] : [] })); }
    if (m === 'GET' && path === '/feed/wallet') return req.respond(ok({ wallet_enabled: true, points_enabled: true, balance: 12.5, balance_formatted: '$12.50', transactions: [{ transaction_id: '1', node_type: 'recharge', amount: '10.00', type: 'in', date: '2026-10-01 10:00:00' }, { transaction_id: '2', node_type: 'package', amount: '5.00', type: 'out', date: '2026-10-02 10:00:00' }], points: 120, points_log: [{ points: '5', node_type: 'post_create', time: '2026-10-03 09:00:00' }] }));
    if (m === 'GET' && path === '/feed/directory') {
      const t = new URL(u).searchParams.get('type');
      const d = { pages: [{ page_id: '1', page_title: 'Fixture Page', page_picture: '', page_likes: '12', i_like: false }, { page_id: '2', page_title: 'Liked Page', page_picture: '', page_likes: '5', i_like: true }],
        groups: [{ group_id: '3', group_title: 'Fixture Group', group_picture: '', group_members: '40', group_privacy: 'closed', i_joined: false }],
        events: [{ event_id: '4', event_title: 'Fixture Event', event_picture: '', event_start_date: '2026-12-01 18:00:00', event_location: 'Cairo', i_joined: false }] }[t];
      const pgd = +(new URL(u).searchParams.get('offset') || 0);
      if (pgd) return req.respond(ok(pgd === 1 && t === 'pages' ? [{ page_id: '9', page_title: 'Page Three (page 2)', page_picture: '', page_likes: '1', i_like: false }] : []));
      return req.respond(ok(d));
    }
    if (m === 'GET' && path === '/feed/friends') { const pg = +(new URL(u).searchParams.get('offset') || 0); return req.respond(ok(pg === 1 ? [{ user_id: '77', user_name: 'olderfriend', user_firstname: 'Older', user_lastname: 'Friend', user_picture: '' }] : pg > 1 ? [] : frs)); }
    if (m === 'GET' && path === '/feed/friend_requests') { const pg = +(new URL(u).searchParams.get('offset') || 0); log.push({ path, offset: pg }); return req.respond(ok(pg === 1 ? [{ user_id: '91', user_name: 'laterreq', user_firstname: 'Later', user_lastname: 'Requester', user_picture: '' }] : pg > 1 ? [] : reqs)); }
    if (m === 'POST' && (path === '/feed/profile/edit' || path === '/feed/poll/vote')) {
      log.push({ mode, path, body });
      if (mode === 'error500') return req.respond({ status: 500, contentType: 'application/json', body: '{"status":"error","message":"Please enter a valid Facebook Profile URL"}' });
      return req.respond(ok({ done: true }));
    }
    if (m === 'POST' && path === '/feed/connect') {
      log.push({ mode, path, body });
      if (mode === 'error500') return req.respond({ status: 500, contentType: 'application/json', body: '{"status":"error"}' });
      const t = { 'friend-add': 'cancel', 'friend-cancel': 'add', 'friend-remove': 'add', 'follow': null, 'unfollow': null }[body.do];
      if (body.do === 'friend-add') rel.friendship = 'cancel'; else if (body.do === 'friend-cancel' || body.do === 'friend-remove') rel.friendship = 'add';
      if (body.do === 'follow') rel.following = 'unfollow'; if (body.do === 'unfollow') rel.following = 'follow';
      if (body.do === 'page-like') spState.page = 'on'; if (body.do === 'page-unlike') spState.page = 'off'; if (body.do === 'group-join') spState.group = 'pending'; if (body.do === 'event-go') spState.event = 'going';
      if (body.do === 'friend-accept' || body.do === 'friend-decline') reqs = reqs.filter(r => r.user_id !== body.id);
      return req.respond(ok({ friendship: rel.friendship, following: rel.following }));
    }
    if (m === 'POST' && ['/feed/post/react', '/feed/post/unreact', '/feed/comment', '/feed/post/share', '/feed/post/publish', '/feed/post/edit', '/feed/post/delete'].includes(path)) {
      log.push({ mode, path, body });
      if (mode === 'abort') return req.abort('failed');
      if (mode === 'error500') return req.respond({ status: 500, contentType: 'application/json', body: JSON.stringify({ status: 'error', message: 'boom' }) });
      const send = () => {
        const p = posts[body.id];
        if (path === '/feed/post/publish' && process.env.STALE && body.privacy !== 'public') { forcedNow = true; log.push({ rejected: true, privacy: body.privacy }); return req.respond({ status: 400, contentType: 'application/json', body: JSON.stringify({ status: 'error', message: 'audience_not_available' }) }); }
        if (path === '/feed/post/publish') { const id = String(200 + Object.keys(posts).length); const np = mk(id, body.message || '(photo)', null); np.time = '2026-11-28 11:00:00'; posts = Object.assign({ [id]: np }, posts); return req.respond(ok({ post_id: id, pending_approval: false })); }
        if (path === '/feed/post/edit' && p) { p.text_plain = body.message; return req.respond(ok()); }
        if (path === '/feed/post/delete') { delete posts[body.id]; return req.respond(ok()); }
        if (p && path === '/feed/post/react') { /* faithful to server: switch/insert, never toggle off */
          if (!p.i_react) p.reactions_total_count += 1; p.i_react = true; p.i_reaction = body.reaction; }
        if (p && path === '/feed/post/unreact' && p.i_react) { p.i_react = false; p.i_reaction = null; p.reactions_total_count -= 1; }
        req.respond(ok());
      };
      return mode === 'delay' ? setTimeout(send, 2500) : send();
    }
    log.push({ DENIED: m + ' ' + path }); return req.abort('failed');    /* default deny */
  });
  await page.goto(BASE, { waitUntil: 'domcontentloaded' });
  await page.evaluate((LOC) => { localStorage.setItem('flutter.x-auth-token', JSON.stringify('FIXTURE')); if (LOC) localStorage.setItem('flutter.locale', JSON.stringify(LOC)); }, process.env.LOC || '');
  await page.goto(BASE, { waitUntil: 'domcontentloaded' });
  await wait(14000);
  await page.screenshot({ path: `${SHOTS}/fx_0_initial.png` });
  fs.writeFileSync('/tmp/fx_log_pre.json', JSON.stringify(log));
  console.log('INITIAL LOG:', JSON.stringify(log));
  /* Layout: post A action row y~?; discover by screenshot first run */
  const Y = 1;
  const rowA = Y, rowB = Y + parseInt(process.env.FX_DY || '166');
  const shot = (n) => page.screenshot({ path: `${SHOTS}/fx_${n}.png` });
  const acts = JSON.parse(process.env.ACTS || '[]');
  for (const a of acts) {
    if (a[0] === 'click') await page.mouse.click(a[1], a[2]);
    else if (a[0] === 'type') await page.keyboard.type(a[1], { delay: 15 });
    else if (a[0] === 'mode') mode = a[1];
    else if (a[0] === 'videos') {
      const v = await page.evaluate(() => { const out = []; const walk = (root) => { root.querySelectorAll('*').forEach(e => { if (e.tagName === 'VIDEO') out.push({ src: e.currentSrc.split('/').pop(), paused: e.paused, muted: e.muted, vol: e.volume, t: +e.currentTime.toFixed(1) }); if (e.shadowRoot) walk(e.shadowRoot); }); }; walk(document); return out; });
      console.log('VIDEOS', a[1] || '', JSON.stringify(v));
    }
    else if (a[0] === 'drag') { await page.mouse.move(a[1], a[2]); await page.mouse.down(); await page.mouse.move(a[3], a[4], { steps: 12 }); await page.mouse.up(); }
    else if (a[0] === 'wheel') { await page.mouse.move(195, 400); await page.mouse.wheel({ deltaY: a[1] }); }
    else if (a[0] === 'key') await page.keyboard.press(a[1]);
    else if (a[0] === 'wait') await wait(a[1]);
    else if (a[0] === 'shot') await shot(a[1]);
  }
  console.log('LOG:', JSON.stringify(log)); await browser.close(); return;
  console.log('FAKE SERVER FINAL:', JSON.stringify(Object.values(posts).map(p => [p.post_id, p.text_plain])));
  await browser.close();
})().catch((e) => { console.error(e.message); process.exit(1); });
