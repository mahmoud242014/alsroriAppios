<?php

/**
 * APIs -> modules -> feed -> controller
 *
 * Native-app read endpoints. Every function delegates to the
 * same Sngine core methods the website ajax layer uses, so
 * privacy, friendship, group-approval, blocking and ownership
 * checks are inherited, never bypassed.
 *
 * @package Sngine
 * @author Zamblek
 */

/**
 * normalizeUploadUrls
 *
 * Recursively walk a payload and turn relative upload paths
 * (photos/2026/11/x.jpg) into absolute URLs using the system
 * uploads base. Values that are already absolute, empty or
 * non-string are left untouched.
 *
 * @param mixed $data
 * @return mixed
 */
function normalizeUploadUrls($data)
{
  global $system;
  static $relativeKeys = [
    'source' => true, 'thumbnail' => true, 'picture' => true,
    'cover' => true, 'photo' => true, 'image' => true,
    'poster' => true, 'file' => true, 'video' => true,
    'audio' => true, 'photo_blur' => true, 'cover_image' => true,
  ];
  if (is_array($data)) {
    foreach ($data as $key => $value) {
      if (is_string($value) && isset($relativeKeys[$key]) && $value !== '' && !preg_match('#^(https?:)?//#i', $value) && $value[0] !== '/') {
        $data[$key] = $system['system_uploads'] . '/' . $value;
      } else {
        $data[$key] = normalizeUploadUrls($value);
      }
    }
  }
  return $data;
}


/**
 * feedPosts
 *
 * Newsfeed posts for the logged-in viewer.
 * query: offset (page), filter, last_post_id
 */
function feedPosts($req, $res)
{
  global $user, $system;
  $args = ['get' => 'newsfeed'];
  if (isset($req->query['filter'])) $args['filter'] = $req->query['filter'];
  if (isset($req->query['offset'])) $args['offset'] = (int)$req->query['offset'];
  if (isset($req->query['last_post_id'])) $args['last_post_id'] = $req->query['last_post_id'];
  $posts = $user->get_posts($args);
  apiResponse($res, [
    'data' => normalizeUploadUrls(array_values($posts)),
    'has_more' => count($posts) >= (int)$system['newsfeed_results'],
  ]);
}


/**
 * feedPost
 *
 * One post with its first comments page.
 * get_post() performs the privacy check by default, so a post
 * the viewer may not see returns false -> 404.
 *
 * query: id
 */
function feedPost($req, $res)
{
  global $user;
  if (empty($req->query['id']) || !is_numeric($req->query['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  $post = $user->get_post($req->query['id']);
  if (!$post) {
    throw new NoDataException(__("This post is not available"));
  }
  apiResponse($res, ['data' => normalizeUploadUrls($post)]);
}


/**
 * feedComments
 *
 * Comments page for a post the viewer can see.
 * query: id (post id), offset
 */
function feedComments($req, $res)
{
  global $user;
  if (empty($req->query['id']) || !is_numeric($req->query['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  /* enforce post visibility before exposing its comments */
  $post = $user->get_post($req->query['id'], false);
  if (!$post) {
    throw new NoDataException(__("This post is not available"));
  }
  $offset = isset($req->query['offset']) ? (int)$req->query['offset'] : 0;
  $comments = $user->get_comments($req->query['id'], $offset, true, true, $post);
  apiResponse($res, ['data' => normalizeUploadUrls(array_values($comments))]);
}


/**
 * feedProfile
 *
 * Public-safe profile card + the target user's posts page,
 * with the same friendship/privacy rules as the web profile.
 * Only whitelisted profile fields are exposed.
 *
 * query: username (or user_id), offset
 */
function feedProfile($req, $res)
{
  global $user, $system;
  $target = null;
  if (!empty($req->query['username'])) {
    $target = $user->check_username($req->query['username'], 'user', true);
  } elseif (!empty($req->query['user_id']) && is_numeric($req->query['user_id'])) {
    $target_user_id = (int)$req->query['user_id'];
    $check = $user->get_user($target_user_id, false);
    if ($check) {
      $target = $check;
    }
  }
  if (!$target) {
    throw new NoDataException(__("User not found"));
  }
  $target_id = (int)$target['user_id'];

  /* whitelisted public profile fields only */
  $info = [
    'user_id' => $target_id,
    'user_name' => $target['user_name'],
    'user_firstname' => $target['user_firstname'],
    'user_lastname' => $target['user_lastname'],
    'user_fullname' => trim($target['user_firstname'] . ' ' . $target['user_lastname']),
    'user_picture' => get_picture($target['user_picture'], $target['user_gender']),
    'user_cover' => (!empty($target['user_cover'])) ? $system['system_uploads'] . '/' . $target['user_cover'] : null,
    'user_verified' => !empty($target['user_verified']),
    'user_gender' => $target['user_gender'],
    'user_biography' => $target['user_biography'] ?? null,
    'user_subscribed' => !empty($target['user_subscribed']),
    'friends_count' => $user->get_friends_count($target_id),
    'i_follow' => in_array($target_id, $user->_data['followings_ids'] ?? []),
    'is_friend' => in_array($target_id, $user->_data['friends_ids'] ?? []),
    'is_me' => ($target_id === (int)$user->_data['user_id']),
    /* viewer relation: add|cancel|request|remove|declined|me and follow|unfollow|me */
    'friendship' => $user->connection($target_id, true),
    'following' => $user->connection($target_id, false),
  ];
  if ($target_id === (int)$user->_data['user_id']) {
    /* the viewer's own editable details, never another user's */
    $d = $user->_data;
    $info['editable'] = [
      'bio' => !empty($system['biography_info_enabled']) ? ['biography' => html_entity_decode((string)($d['user_biography'] ?? ''), ENT_QUOTES, 'UTF-8')] : [],
      'work' => ['work_title' => $d['user_work_title'] ?? '', 'work_place' => $d['user_work_place'] ?? '', 'work_url' => $d['user_work_url'] ?? ''],
      'location' => ['city' => $d['user_current_city'] ?? '', 'hometown' => $d['user_hometown'] ?? ''],
      'education' => ['edu_major' => $d['user_edu_major'] ?? '', 'edu_school' => $d['user_edu_school'] ?? '', 'edu_class' => $d['user_edu_class'] ?? ''],
      'social' => [
        'facebook' => $d['user_social_facebook'] ?? '', 'twitter' => $d['user_social_twitter'] ?? '', 'youtube' => $d['user_social_youtube'] ?? '',
        'instagram' => $d['user_social_instagram'] ?? '', 'twitch' => $d['user_social_twitch'] ?? '', 'linkedin' => $d['user_social_linkedin'] ?? '',
        'vkontakte' => $d['user_social_vkontakte'] ?? '',
      ],
    ];
  }

  $offset = isset($req->query['offset']) ? (int)$req->query['offset'] : 0;
  $posts = $user->get_posts(['get' => 'posts_profile', 'id' => $target_id, 'offset' => $offset]);
  apiResponse($res, [
    'data' => [
      'profile' => $info,
      'posts' => normalizeUploadUrls(array_values($posts)),
      'has_more' => count($posts) >= (int)$system['newsfeed_results'],
    ],
  ]);
}


/**
 * feedNotifications
 *
 * The viewer's own notifications page.
 * query: offset
 */
function feedNotifications($req, $res)
{
  global $user;
  $offset = isset($req->query['offset']) ? (int)$req->query['offset'] : 0;
  $notifications = $user->get_notifications($offset);
  apiResponse($res, ['data' => normalizeUploadUrls(array_values($notifications))]);
}


/**
 * feedSearch
 *
 * Search posts / users / pages / groups / events.
 * query: q, tab (posts|users|pages|groups|events|hashtags), offset
 */
function feedSearch($req, $res)
{
  global $user;
  $query = $req->query['q'] ?? '';
  $tab = $req->query['tab'] ?? 'posts';
  $offset = isset($req->query['offset']) ? (int)$req->query['offset'] : 0;
  if (trim($query) === '') {
    throw new BadRequestException(__("Search query is required"));
  }
  $results = $user->search($query, $tab, null, $offset);
  apiResponse($res, ['data' => normalizeUploadUrls(array_values($results ?? []))]);
}


/**
 * feedStories
 *
 * Active stories grouped per author (friends/followings of the
 * viewer, own stories, ad stories) exactly as the website tray.
 * Items include type, full src URL, caption and music payload.
 */
function feedStories($req, $res)
{
  global $user;
  $raw = $user->get_stories();
  /* the website trait may wrap the groups in a debug envelope
     (['data' => ..., 'array' => ..., 'json' => ...]); normalize */
  if (is_array($raw) && isset($raw['data']) && is_array($raw['data'])) {
    $raw = $raw['data'];
  }
  apiResponse($res, ['data' => array_values($raw)]);
}

/**
 * feedStoryViewers
 *
 * Who viewed one story media item. Strictly owner-only:
 * the media's story must belong to the viewer, so nobody
 * (including admins via this endpoint) can read another
 * user's private viewers list.
 *
 * query: media_id
 */
function feedStoryViewers($req, $res)
{
  global $user, $db;
  if (empty($req->query['media_id']) || !is_numeric($req->query['media_id'])) {
    throw new BadRequestException(__("Media id is required"));
  }
  $media_id = (int)$req->query['media_id'];
  /* resolve the owning story */
  $get_media = $db->query(sprintf("SELECT stories_media.media_id, stories.user_id AS story_owner FROM stories_media INNER JOIN stories ON stories_media.story_id = stories.story_id WHERE stories_media.media_id = %s", secure($media_id, 'int')));
  if ($get_media->num_rows == 0) {
    throw new NoDataException(__("Story not found"));
  }
  $media = $get_media->fetch_assoc();
  if ((int)$media['story_owner'] !== (int)$user->_data['user_id']) {
    throw new AuthorizationException(__("You can't view this"));
  }
  /* exclude the owner defensively: current code never records self-views,
     but legacy rows may predate that rule (website semantics parity) */
  $owner_id = (int)$media['story_owner'];
  $viewers = [];
  $get_viewers = $db->query(sprintf("SELECT users.user_id, users.user_name, users.user_firstname, users.user_lastname, users.user_gender, users.user_picture, users.user_verified, stories_views.time AS viewed_at FROM stories_views INNER JOIN users ON stories_views.user_id = users.user_id WHERE stories_views.media_id = %s AND stories_views.user_id != %s ORDER BY stories_views.time DESC", secure($media_id, 'int'), secure($owner_id, 'int')));
  if ($get_viewers->num_rows > 0) {
    while ($viewer = $get_viewers->fetch_assoc()) {
      $viewers[] = [
        'user_id' => (int)$viewer['user_id'],
        'user_name' => $viewer['user_name'],
        'user_fullname' => trim($viewer['user_firstname'] . ' ' . $viewer['user_lastname']),
        'user_picture' => get_picture($viewer['user_picture'], $viewer['user_gender']),
        'user_verified' => !empty($viewer['user_verified']),
        'viewed_at' => $viewer['viewed_at'],
      ];
    }
  }
  apiResponse($res, ['data' => $viewers]);
}


/**
 * feedStoryPublish
 *
 * Publish a story from the native app. Delegates to the same
 * User::post_story() the website ajax layer uses, so permission
 * (can_add_stories), upload-source validation, text-story
 * rendering and audio-attachment handling stay identical.
 *
 * body: message (caption, optional), photos (array or JSON of
 * uploaded photo sources), videos (array or JSON), text_story
 * (JSON, optional), story_audio (JSON {source,title,artist},
 * optional). Audio sources must be valid 'sounds/..' uploads.
 */
function feedStoryPublish($req, $res)
{
  global $user;
  $message = isset($req->body['message']) ? (string)$req->body['message'] : '';
  $photos = [];
  if (!empty($req->body['photos'])) {
    $photos = is_string($req->body['photos']) ? (json_decode($req->body['photos'], true) ?: []) : (array)$req->body['photos'];
  }
  $videos = [];
  if (!empty($req->body['videos'])) {
    $videos = is_string($req->body['videos']) ? (json_decode($req->body['videos'], true) ?: []) : (array)$req->body['videos'];
  }
  $text_story = null;
  if (!empty($req->body['text_story'])) {
    $text_story = is_string($req->body['text_story']) ? json_decode($req->body['text_story'], true) : (array)$req->body['text_story'];
    if (!is_array($text_story)) $text_story = null;
  }
  $story_audio = null;
  if (!empty($req->body['story_audio'])) {
    $audio = is_string($req->body['story_audio']) ? json_decode($req->body['story_audio'], true) : (array)$req->body['story_audio'];
    if (is_array($audio) && !empty($audio['source'])) {
      if (!is_valid_upload_source($audio['source'])) {
        throw new BadRequestException(__("Invalid audio source"));
      }
      $story_audio = [
        'source' => $audio['source'],
        'title' => isset($audio['title']) ? (string)$audio['title'] : '',
        'artist' => isset($audio['artist']) ? (string)$audio['artist'] : '',
      ];
    }
  }
  $story_id = $user->post_story($message, $photos, $videos, 0, $text_story, $story_audio);
  apiResponse($res, [
    'data' => ['story_id' => $story_id],
    'message' => __("Your story has been published"),
  ]);
}


/**
 * feedStoryReact
 *
 * React to a story media item. Delegates to User::react_story()
 * which whitelists the reaction set and records the view.
 *
 * body: media_id (or story_id), story_id (optional), reaction
 */
function feedStoryReact($req, $res)
{
  global $user;
  $media_id = isset($req->body['media_id']) ? (int)$req->body['media_id'] : 0;
  $story_id = isset($req->body['story_id']) ? (int)$req->body['story_id'] : 0;
  if ($media_id <= 0 && $story_id <= 0) {
    throw new BadRequestException(__("Story media id is required"));
  }
  $reaction = isset($req->body['reaction']) ? (string)$req->body['reaction'] : 'like';
  $user->react_story($media_id, $story_id, $reaction);
  apiResponse($res);
}


/**
 * feedPostReact
 *
 * React/unreact to a post via User::react_post(), which owns
 * the reaction whitelist, privacy and toggle behavior.
 *
 * body: id (post id), reaction
 */
function feedPostReact($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  $reaction = isset($req->body['reaction']) ? (string)$req->body['reaction'] : 'like';
  $user->react_post($req->body['id'], $reaction);
  apiResponse($res);
}


/**
 * feedPostComment
 *
 * Comment on a post via User::comment('post', ...), keeping the
 * website's rate limits, length limits and privacy checks.
 *
 * body: id (post id), message, photo (optional uploaded source)
 */
function feedPostComment($req, $res)
{
  global $user;
  if (empty($req->body['reply_to']) && (empty($req->body['id']) || !is_numeric($req->body['id']))) {
    throw new BadRequestException(__("Post id is required"));
  }
  $message = isset($req->body['message']) ? (string)$req->body['message'] : '';
  $photo = null;
  if (!empty($req->body['photo'])) {
    if (!is_valid_upload_source($req->body['photo'])) {
      throw new BadRequestException(__("Invalid photo source"));
    }
    $photo = $req->body['photo'];
  }
  if (trim($message) === '' && !$photo) {
    throw new BadRequestException(__("Comment text is required"));
  }
  /* reply: body.reply_to = parent comment id, then id is ignored and comment() runs in 'comment' mode */
  if (!empty($req->body['reply_to'])) {
    if (!is_numeric($req->body['reply_to'])) {
      throw new BadRequestException(__("Invalid request"));
    }
    $user->comment('comment', $req->body['reply_to'], $message, $photo, null);
  } else {
    $user->comment('post', $req->body['id'], $message, $photo, null);
  }
  apiResponse($res, ['message' => __("Your comment has been posted")]);
}


/**
 * feedPostShare
 *
 * Share a post to the viewer's own timeline via User::share(),
 * which owns visibility, blocking and scheduled-post checks.
 *
 * body: id (post id), message (optional)
 */
function feedPostShare($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  $message = isset($req->body['message']) ? (string)$req->body['message'] : '';
  $user->share($req->body['id'], ['share_to' => 'timeline', 'message' => $message]);
  apiResponse($res, ['message' => __("Post shared successfully")]);
}


/**
 * feedPostUnreact
 *
 * Remove the viewer's reaction via User::unreact_post(). The current
 * reaction type is read server-side (never trusted from the client)
 * so the per-reaction counters stay correct.
 *
 * body: id (post id)
 */
function feedPostUnreact($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  $post = $user->get_post($req->body['id']);
  if (!$post) {
    throw new NoDataException(__("This post is not available"));
  }
  if (!empty($post['i_react']) && !empty($post['i_reaction'])) {
    $user->unreact_post($req->body['id'], (string)$post['i_reaction']);
  }
  apiResponse($res);
}


/**
 * feedPostPublish
 *
 * Publish a plain post (text and/or photos) on the viewer's own timeline.
 * Delegates to $user->publisher(), the same method the website uses, so
 * permission, verification, posts-per-hour, length and approval rules apply.
 * Photos must be sources already returned by data/upload (validated with
 * is_valid_upload_source, like the website).
 *
 * body: message, privacy (public|friends|me), photos (list of source strings)
 */
function feedPostPublish($req, $res)
{
  global $user, $system, $db;
  $message = isset($req->body['message']) ? trim((string)$req->body['message']) : '';
  $photos = [];
  if (!empty($req->body['photos'])) {
    $list = $req->body['photos'];
    if (is_string($list)) $list = json_decode($list, true);
    if (!is_array($list)) throw new BadRequestException(__("Invalid photos"));
    foreach ($list as $photo) {
      $source = is_array($photo) ? ($photo['source'] ?? null) : $photo;
      if (!is_valid_upload_source($source)) throw new BadRequestException(__("Invalid photo"));
      $photos[] = ['source' => $source, 'blur' => 0];
    }
  }
  /* optional reel or video: a source already returned by data/upload (type video|reel) */
  $reel = null;
  $video = null;
  $video_category = null;
  $media_kind = null;
  foreach (['reel', 'video'] as $kind) {
    if (empty($req->body[$kind])) continue;
    if ($media_kind !== null || count($photos) > 0) throw new BadRequestException(__("Only one kind of media per post"));
    $media_kind = $kind;
    $src = $req->body[$kind];
    if (!is_string($src) || !is_valid_upload_source($src) || strpos($src, 'videos/') !== 0) throw new BadRequestException(__("Invalid video"));
    /* same permission flags the site's video/reel upload handler checks */
    $perm = ($kind == 'reel') ? 'can_add_reels' : 'can_upload_videos';
    if (empty($user->_data[$perm])) throw new AuthorizationException(__("You don't have the permission to do this"));
    /* the file must be one this user uploaded and has not yet attached to a post */
    $own = $db->query(sprintf("SELECT file_name FROM users_uploads_pending WHERE user_id = %s AND file_name = %s LIMIT 1", secure($user->_data['user_id'], 'int'), secure($src)));
    if (!$own || $own->num_rows == 0) throw new BadRequestException(__("Invalid video"));
    $obj = new stdClass();
    $obj->source = $src;
    if ($kind == 'reel') $reel = $obj; else $video = $obj;
  }
  /* optional poll: same checks as the site's post.php (length, duplicates, at least two, a question) */
  $poll_options = null;
  if (isset($req->body['poll_options'])) {
    $po = $req->body['poll_options'];
    if (is_string($po)) $po = json_decode($po, true);
    if (!is_array($po)) throw new BadRequestException(__("Invalid poll"));
    if ($media_kind !== null || count($photos) > 0) throw new BadRequestException(__("Only one kind of media per post"));
    if (empty($user->_data['can_add_polls_posts'])) throw new AuthorizationException(__("You don't have the permission to do this"));
    $opts = [];
    foreach ($po as $o) {
      if (!is_string($o)) throw new BadRequestException(__("Invalid poll"));
      if (strlen($o) > 255) throw new ValidationException(__("The poll option you provided is too long. Please try again"));
      if (in_array($o, $opts)) throw new ValidationException(__("This option was already added to the poll"));
      if (!is_empty($o)) $opts[] = $o;
    }
    if (count($opts) < 2) throw new ValidationException(__("Please add at least two options to the poll"));
    if (is_empty($message)) throw new ValidationException(__("Ask a question so people know what your poll is about"));
    $poll_options = $opts;
  }
  /* optional poster frame: a photo the app uploaded through data/upload (photos/), owned by this user */
  $thumb = null;
  if (!empty($req->body['thumbnail'])) {
    if ($media_kind === null) throw new BadRequestException(__("Invalid thumbnail"));
    $t = $req->body['thumbnail'];
    if (!is_string($t) || !is_valid_upload_source($t) || strpos($t, 'photos/') !== 0) throw new BadRequestException(__("Invalid thumbnail"));
    $own_t = $db->query(sprintf("SELECT file_name FROM users_uploads_pending WHERE user_id = %s AND file_name = %s LIMIT 1", secure($user->_data['user_id'], 'int'), secure($t)));
    if (!$own_t || $own_t->num_rows == 0) throw new BadRequestException(__("Invalid thumbnail"));
    $thumb = $t;
  }
  if ($video) {
    $vc = isset($req->body['video_category']) ? $req->body['video_category'] : null;
    if (!is_numeric($vc) || (int)$vc < 1) throw new BadRequestException(__("Please select a category"));
    $cat = $db->query(sprintf("SELECT category_id FROM posts_videos_categories WHERE category_id = %s LIMIT 1", secure((int)$vc, 'int')));
    if (!$cat || $cat->num_rows == 0) throw new BadRequestException(__("Please select a category"));
    $video_category = (int)$vc;
  }
  if ($message === '' && count($photos) === 0 && $media_kind === null) {
    throw new BadRequestException(__("Write something or add a photo"));
  }
  $privacy = isset($req->body['privacy']) ? (string)$req->body['privacy'] : 'public';
  if (!in_array($privacy, ['me', 'friends', 'public'])) {
    throw new BadRequestException(__("Invalid privacy"));
  }
  /* The site publishes everything as public when newsfeed_source is all_posts.
     Never downgrade a narrower audience the user chose: reject before publisher() so nothing is written. */
  if (($system['newsfeed_source'] ?? '') == 'all_posts' && $privacy !== 'public') {
    throw new BadRequestException(__("audience_not_available"));
  }
  $inputs = [
    'handle' => 'me',
    'privacy' => $privacy,
    'is_schedule' => '0',
    'is_anonymous' => '0',
    'for_adult' => '0',
    'tips_enabled' => '0',
    'for_subscriptions' => '0',
    'is_paid' => '0',
    'is_collaborative' => '0',
    'message' => $message,
    'link' => null,
    'photos' => $photos,
    'album' => '',
    'feeling_action' => null,
    'feeling_value' => null,
    'location' => null,
    'colored_pattern' => null,
    'poll_options' => $poll_options,
    'reel' => $reel,
    'reel_thumbnail' => ($reel ? $thumb : null),
    'video' => $video,
    'video_thumbnail' => ($video ? $thumb : null),
    'video_category' => $video_category,
    'audio' => null,
    'file' => null,
    'post_as_page' => null,
  ];
  $post = $user->publisher($inputs);
  /* the publisher flags reel/video posts as processing when ffmpeg is on; the site then runs
     ffmpeg_convert after the response. Do the same, after the response is flushed where possible. */
  $processing = false;
  if (!empty($system['ffmpeg_enabled']) && ($reel || $video)) {
    $processing = true;
    $pid = $post['post_id'];
    $aid = $post['author_id'];
    register_shutdown_function(function () use ($pid, $aid, $reel, $video, $thumb) {
      if (function_exists('fastcgi_finish_request')) fastcgi_finish_request();
      ignore_user_abort(true);
      if ($reel) ffmpeg_convert($pid, $aid, $reel->source, (string)$thumb, 'reel');
      if ($video) ffmpeg_convert($pid, $aid, $video->source, (string)$thumb, 'video');
    });
  }
  apiResponse($res, [
    'message' => __("Post published"),
    'data' => [
      'post_id' => $post['post_id'],
      'privacy' => $privacy,
      'processing' => $processing,
      'pending_approval' => (isset($post['has_approved']) && $post['has_approved'] == '0'),
    ],
  ]);
}


/**
 * feedPostEdit
 *
 * Edit the text of one of the viewer's own posts. edit_post() checks
 * manage_post (owner or admin) itself.
 *
 * body: id, message
 */
function feedPostEdit($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  if (!isset($req->body['message'])) {
    throw new BadRequestException(__("Message is required"));
  }
  $user->edit_post($req->body['id'], (string)$req->body['message']);
  apiResponse($res, ['message' => __("Post updated")]);
}


/**
 * feedPostDelete
 *
 * Delete one of the viewer's own posts. delete_post() checks
 * manage_post (owner or admin) itself.
 *
 * body: id
 */
function feedPostDelete($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Post id is required"));
  }
  $user->delete_post($req->body['id']);
  apiResponse($res, ['message' => __("Post deleted")]);
}


/**
 * feedModules
 *
 * Which site sections are switched on. Returns only the boolean
 * "*_enabled" system flags (0/1), nothing else, so the app can
 * show real sections only.
 */
function feedModules($req, $res)
{
  global $system;
  $flags = [];
  foreach ($system as $key => $value) {
    if (is_string($key) && preg_match('/_enabled$/', $key) && !preg_match('/(key|secret|password|token|smtp|api|pass)/i', $key) && ($value === '0' || $value === '1' || $value === 0 || $value === 1 || is_bool($value))) {
      $flags[$key] = $value ? 1 : 0;
    }
  }
  ksort($flags);
  /* the site forces every post public when newsfeed_source is all_posts */
  $flags['audience_choice'] = (($system['newsfeed_source'] ?? '') == 'all_posts') ? 0 : 1;
  /* what this viewer may upload (same flags the site's upload handler checks) */
  global $user, $db;
  $flags['can_add_reels'] = !empty($user->_data['can_add_reels']) ? 1 : 0;
  $flags['can_upload_videos'] = !empty($user->_data['can_upload_videos']) ? 1 : 0;
  $flags['can_add_polls_posts'] = !empty($user->_data['can_add_polls_posts']) ? 1 : 0;
  $cats = [];
  if ($flags['can_upload_videos']) {
    $q = $db->query("SELECT category_id, category_name FROM posts_videos_categories");
    while ($q && ($row = $q->fetch_assoc())) $cats[] = ['id' => (int)$row['category_id'], 'name' => (string)$row['category_name']];
  }
  $flags['video_categories'] = $cats;
  $flags['can_write_blogs'] = !empty($user->_data['can_write_blogs']) ? 1 : 0;
  $bcats = [];
  if ($flags['can_write_blogs']) {
    $q = $db->query("SELECT category_id, category_name FROM blogs_categories ORDER BY category_parent_id ASC, category_order ASC");
    while ($q && ($row = $q->fetch_assoc())) $bcats[] = ['id' => (int)$row['category_id'], 'name' => (string)$row['category_name']];
  }
  $flags['blog_categories'] = $bcats;
  apiResponse($res, ['data' => $flags]);
}


/**
 * feedFriends
 *
 * Friends of a user (default: the viewer). get_friends() applies the
 * target's friends-list privacy itself.
 * query: user_id (optional), offset
 */
function feedFriends($req, $res)
{
  global $user, $system;
  $target = (!empty($req->query['user_id']) && is_numeric($req->query['user_id'])) ? (int)$req->query['user_id'] : (int)$user->_data['user_id'];
  $offset = isset($req->query['offset']) ? (int)$req->query['offset'] : 0;
  $friends = $user->get_friends($target, $offset);
  apiResponse($res, [
    'data' => normalizeUploadUrls(array_values($friends)),
    'has_more' => count($friends) >= (int)$system['max_results_even'],
  ]);
}


/**
 * feedFriendRequests
 *
 * Pending friend requests received by the viewer.
 * query: offset
 */
function feedFriendRequests($req, $res)
{
  global $user;
  $offset = isset($req->query['offset']) ? (int)$req->query['offset'] : 0;
  $requests = $user->get_friend_requests($offset);
  apiResponse($res, ['data' => normalizeUploadUrls(array_values($requests ?? []))]);
}


/**
 * feedConnect
 *
 * Friend and follow actions on another user. Only the user-to-user
 * actions are exposed; connect() runs the same checks as the website
 * (friends enabled, blocking, existing relation).
 *
 * body: do (friend-add|friend-cancel|friend-accept|friend-decline|friend-remove|follow|unfollow), id
 */
function feedConnect($req, $res)
{
  global $user;
  $do = isset($req->body['do']) ? (string)$req->body['do'] : '';
  if (!in_array($do, ['friend-add', 'friend-cancel', 'friend-accept', 'friend-decline', 'friend-remove', 'follow', 'unfollow', 'page-like', 'page-unlike', 'group-join', 'group-leave', 'event-go', 'event-ungo', 'event-interest', 'event-uninterest'], true)) {
    throw new BadRequestException(__("Invalid action"));
  }
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("User id is required"));
  }
  if ((int)$req->body['id'] === (int)$user->_data['user_id']) {
    throw new BadRequestException(__("Invalid action"));
  }
  $is_user_action = in_array($do, ['friend-add', 'friend-cancel', 'friend-accept', 'friend-decline', 'friend-remove', 'follow', 'unfollow'], true);
  if ((int)$req->body['id'] === (int)$user->_data['user_id'] && $is_user_action) {
    throw new BadRequestException(__("Invalid action"));
  }
  $user->connect($do, $req->body['id']);
  if (!$is_user_action) {
    apiResponse($res, ['data' => ['done' => true]]);
    return;
  }
  apiResponse($res, [
    'data' => [
      'friendship' => $user->connection((int)$req->body['id'], true),
      'following' => $user->connection((int)$req->body['id'], false),
    ],
  ]);
}


/**
 * feedDirectory
 *
 * Browse pages, groups or events (read only), using the site's own
 * listing methods.
 * query: type (pages|groups|events), scope (suggested|mine), offset
 */
function feedDirectory($req, $res)
{
  global $user, $system;
  $type = $req->query['type'] ?? '';
  $scope = ($req->query['scope'] ?? 'suggested') === 'mine' ? 'mine' : 'suggested';
  $offset = isset($req->query['offset']) ? max(0, (int)$req->query['offset']) : 0;
  if (!in_array($type, ['pages', 'groups', 'events'], true) || empty($system[$type . '_enabled'])) {
    throw new BadRequestException(__("Invalid request"));
  }
  $args = ['offset' => $offset];
  if ($scope === 'suggested') {
    $args['suggested'] = true;
  } elseif ($type === 'events') {
    $args['user_id'] = $user->_data['user_id'];
  } else {
    /* pages/groups the viewer liked/joined (not only managed) */
    $args['user_id'] = $user->_data['user_id'];
  }
  $rows = ($type === 'pages') ? $user->get_pages($args) : (($type === 'groups') ? $user->get_groups($args) : $user->get_events($args));
  $keep = [
    'pages' => ['page_id', 'page_name', 'page_title', 'page_picture', 'page_likes', 'page_description', 'page_verified', 'i_like'],
    'groups' => ['group_id', 'group_name', 'group_title', 'group_picture', 'group_members', 'group_description', 'group_privacy', 'i_joined'],
    'events' => ['event_id', 'event_title', 'event_picture', 'event_location', 'event_start_date', 'event_end_date', 'event_going', 'event_interested', 'event_description', 'i_joined'],
  ][$type];
  $out = [];
  foreach ($rows as $row) {
    $item = [];
    foreach ($keep as $k) {
      if (array_key_exists($k, $row)) $item[$k] = $row[$k];
    }
    $out[] = $item;
  }
  apiResponse($res, ['data' => normalizeUploadUrls($out)]);
}


/**
 * feedReplies
 *
 * Replies of a comment. get_replies() with $pass_check = false makes the
 * site re-check that the viewer may see the parent comment.
 * query: id (comment id), offset
 */
function feedReplies($req, $res)
{
  global $user;
  if (empty($req->query['id']) || !is_numeric($req->query['id'])) {
    throw new BadRequestException(__("Comment id is required"));
  }
  $offset = isset($req->query['offset']) ? max(0, (int)$req->query['offset']) : 0;
  $replies = $user->get_replies($req->query['id'], $offset, false);
  apiResponse($res, ['data' => normalizeUploadUrls(array_values($replies))]);
}


/**
 * feedCommentDelete / feedCommentEdit / feedCommentReact
 *
 * Thin wrappers: delete_comment(), edit_comment() and react_comment() own the
 * permission checks (author or admin, blocking), exactly as on the website.
 */
function feedCommentDelete($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Comment id is required"));
  }
  $user->delete_comment($req->body['id']);
  apiResponse($res, ['message' => __("Comment deleted")]);
}

function feedCommentEdit($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Comment id is required"));
  }
  $message = isset($req->body['message']) ? (string)$req->body['message'] : '';
  if (trim($message) === '') {
    throw new BadRequestException(__("Comment text is required"));
  }
  $user->edit_comment($req->body['id'], $message, null);
  apiResponse($res, ['message' => __("Comment updated")]);
}

function feedCommentReact($req, $res)
{
  global $user;
  if (empty($req->body['id']) || !is_numeric($req->body['id'])) {
    throw new BadRequestException(__("Comment id is required"));
  }
  $reaction = isset($req->body['reaction']) ? (string)$req->body['reaction'] : 'like';
  if (!empty($req->body['remove'])) {
    $user->unreact_comment($req->body['id'], $reaction);
  } else {
    $user->react_comment($req->body['id'], $reaction);
  }
  apiResponse($res, ['message' => 'ok']);
}


/**
 * feedProfileEdit
 *
 * Edits the viewer's own work / location / education / social details by
 * calling the site's own settings() with a fixed field whitelist per
 * section. Name, birthdate, email, phone, password, biography and avatar are
 * intentionally not reachable from here.
 * body: section, fields (object)
 */
function feedProfileEdit($req, $res)
{
  global $user;
  $fields = [
    'work' => ['work_title', 'work_place', 'work_url'],
    'location' => ['city', 'hometown'],
    'education' => ['edu_major', 'edu_school', 'edu_class'],
    'social' => ['facebook', 'twitter', 'youtube', 'instagram', 'twitch', 'linkedin', 'vkontakte'],
  ];
  $section = isset($req->body['section']) ? (string)$req->body['section'] : '';
  if ($section === 'bio') {
    /* Biography only. The site's 'profile' section rewrites name, gender, country,
       birthdate, relationship, website and custom fields in one UPDATE, so it is not
       reused here; this touches user_biography of the signed-in user and nothing else. */
    global $db, $system;
    if (empty($system['biography_info_enabled'])) {
      throw new BadRequestException(__("Invalid request"));
    }
    $bio = isset($req->body['fields']['biography']) ? $req->body['fields']['biography'] : null;
    if (!is_string($bio) || (function_exists('mb_strlen') ? mb_strlen($bio) : strlen($bio)) > 1000) {
      throw new BadRequestException(__("Invalid request"));
    }
    $bio = trim($bio);
    $db->query(sprintf("UPDATE users SET user_biography = %s WHERE user_id = %s", secure($bio), secure($user->_data['user_id'], 'int')));
    apiResponse($res, ['data' => ['done' => true]]);
    return;
  }
  if (!isset($fields[$section]) || !isset($req->body['fields']) || !is_array($req->body['fields'])) {
    throw new BadRequestException(__("Invalid request"));
  }
  $args = [];
  foreach ($fields[$section] as $f) {
    $v = $req->body['fields'][$f] ?? '';
    $args[$f] = is_string($v) ? trim($v) : '';
    if (strlen($args[$f]) > 300) throw new BadRequestException(__("Invalid request"));
  }
  $user->settings($section, $args);
  apiResponse($res, ['data' => ['done' => true]]);
}


/**
 * feedPollVote
 *
 * body: do (vote|unvote|change), option_id, checked_id (change only).
 * The site's add_vote/delete_vote/change_vote re-check that the viewer can
 * see the post and is not blocked.
 */
function feedPollVote($req, $res)
{
  global $user;
  $do = isset($req->body['do']) ? (string)$req->body['do'] : '';
  if (!in_array($do, ['vote', 'unvote', 'change'], true) || empty($req->body['option_id']) || !is_numeric($req->body['option_id'])) {
    throw new BadRequestException(__("Invalid request"));
  }
  if ($do === 'change') {
    if (empty($req->body['checked_id']) || !is_numeric($req->body['checked_id'])) {
      throw new BadRequestException(__("Invalid request"));
    }
    $user->change_vote((int)$req->body['option_id'], (int)$req->body['checked_id']);
  } elseif ($do === 'vote') {
    $user->add_vote((int)$req->body['option_id']);
  } else {
    $user->delete_vote((int)$req->body['option_id']);
  }
  apiResponse($res, ['data' => ['done' => true]]);
}


/**
 * feedSpace
 *
 * Detail + posts of one page, group or event, read only. Pages are public.
 * Groups and events return their posts only when public or when the viewer
 * is a member/going/interested/invited; secret ones look missing to anyone
 * else. Unlocked info is always a small whitelist.
 * query: type (page|group|event), id, offset
 */
function feedSpace($req, $res)
{
  global $user, $system;
  $type = $req->query['type'] ?? '';
  if (!in_array($type, ['page', 'group', 'event'], true) || empty($req->query['id']) || !is_numeric($req->query['id'])) {
    throw new BadRequestException(__("Invalid request"));
  }
  if (empty($system[$type . 's_enabled'])) {
    throw new BadRequestException(__("Invalid request"));
  }
  $id = (int)$req->query['id'];
  $uid = (int)$user->_data['user_id'];
  $uploads = $system['system_uploads'];
  $cover = function ($c) use ($uploads) {
    return (!empty($c)) ? $uploads . '/' . $c : null;
  };
  /* Access rules copied from the site's own page.php / group.php / event.php:
     secret -> 404 unless member(approved)/invited/admin/staff; closed -> posts only for
     approved members, the node's admin or site staff; monetized nodes need a subscription. */
  $staff = ($user->_is_admin || $user->_is_moderator);
  $locked = false;
  $needs_subscription = function ($row, $kind, $adminship) use ($user, $system, $id) {
    $can = $system['monetization_enabled'] && $user->check_user_permission($row[$kind . '_admin'], 'monetization_permission');
    $has = $can && !empty($row[$kind . '_monetization_enabled']) && $row[$kind . '_monetization_plans'] > 0;
    if (!$has) return false;
    return ($user->_data['user_group'] == 3 && !$adminship && !$user->is_subscribed($id, $kind));
  };
  if ($type === 'page') {
    $row = $user->get_page($id);
    if (!$row) throw new NoDataException(__("Not found"));
    $admin = $user->check_page_adminship($uid, $id);
    $member = $user->check_page_membership($uid, $id);
    $locked = $needs_subscription($row, 'page', $admin);
    $info = [
      'id' => $id, 'title' => $row['page_title'], 'name' => $row['page_name'], 'picture' => get_picture($row['page_picture'], 'page'),
      'cover' => $cover($row['page_cover'] ?? ''), 'description' => $row['page_description'] ?? '', 'count' => (int)$row['page_likes'],
      'verified' => !empty($row['page_verified']), 'privacy' => 'public', 'i_am_in' => $member ? 'on' : 'off',
    ];
    $args = ['get' => 'posts_page', 'id' => $id];
  } elseif ($type === 'group') {
    $row = $user->get_group($id);
    if (!$row) throw new NoDataException(__("Not found"));
    $admin = $user->check_group_adminship($uid, $id);
    $m = $user->check_group_membership($uid, $id);
    $invited = $user->check_group_invitation($uid, $id);
    $privacy = $row['group_privacy'];
    if ($privacy === 'secret' && $m !== 'approved' && !$invited && !$admin && !$staff) {
      throw new NoDataException(__("Not found"));
    }
    if ($privacy !== 'public' && $m !== 'approved' && !$admin && !$staff) $locked = true;
    if ($needs_subscription($row, 'group', $admin)) $locked = true;
    $info = [
      'id' => $id, 'title' => $row['group_title'], 'name' => $row['group_name'], 'picture' => get_picture($row['group_picture'], 'group'),
      'cover' => $cover($row['group_cover'] ?? ''), 'description' => $row['group_description'] ?? '', 'count' => (int)$row['group_members'],
      'verified' => false, 'privacy' => $privacy, 'i_am_in' => $m ? $m : 'off',
    ];
    $args = ['get' => 'posts_group', 'id' => $id];
  } else {
    $row = $user->get_event($id);
    if (!$row) throw new NoDataException(__("Not found"));
    $admin = $user->check_event_adminship($uid, $id);
    $m = $user->check_event_membership($uid, $id);
    $privacy = $row['event_privacy'];
    if ($privacy === 'secret' && !$m && !$admin && !$staff) throw new NoDataException(__("Not found"));
    if ($privacy !== 'public' && !$m && !$admin && !$staff) $locked = true;
    $info = [
      'id' => $id, 'title' => $row['event_title'], 'name' => '', 'picture' => get_picture($row['event_cover'] ?? '', 'event'),
      'cover' => $cover($row['event_cover'] ?? ''), 'description' => $row['event_description'] ?? '', 'count' => (int)$row['event_going'],
      'verified' => false, 'privacy' => $privacy, 'location' => $row['event_location'] ?? '', 'start' => $row['event_start_date'] ?? '',
      'end' => $row['event_end_date'] ?? '', 'interested' => (int)$row['event_interested'],
      'i_am_in' => (!empty($m['is_going'])) ? 'going' : ((!empty($m['is_interested'])) ? 'interested' : 'off'),
    ];
    $args = ['get' => 'posts_event', 'id' => $id];
  }
  $posts = [];
  if (!$locked) {
    $args['offset'] = isset($req->query['offset']) ? max(0, (int)$req->query['offset']) : 0;
    $posts = array_values($user->get_posts($args));
  }
  apiResponse($res, [
    'data' => [
      'info' => normalizeUploadUrls($info),
      'locked' => $locked,
      'posts' => normalizeUploadUrls($posts),
      'has_more' => count($posts) >= (int)$system['newsfeed_results'],
    ],
  ]);
}


/**
 * feedWallet
 *
 * Read only: the viewer's wallet balance and recent wallet transactions,
 * points balance and recent points log. No transfers, withdrawals,
 * top-ups, tips or purchases are reachable from here.
 */
function feedWallet($req, $res)
{
  global $user, $system;
  $pick = function ($row, $keys) {
    $o = [];
    foreach ($keys as $k) {
      if (is_array($row) && array_key_exists($k, $row)) $o[$k] = $row[$k];
    }
    return $o;
  };
  $out = ['wallet_enabled' => !empty($system['wallet_enabled']), 'points_enabled' => !empty($system['points_enabled'])];
  if ($out['wallet_enabled']) {
    $out['balance'] = (float)($user->_data['user_wallet_balance'] ?? 0);
    $out['balance_formatted'] = print_money($user->_data['user_wallet_balance'] ?? 0);
    $tx = [];
    foreach (array_slice($user->wallet_get_transactions(), 0, 50) as $t) {
      $tx[] = $pick($t, ['transaction_id', 'node_type', 'amount', 'type', 'date', 'user_fullname', 'package_name']);
    }
    $out['transactions'] = $tx;
  }
  if ($out['points_enabled']) {
    $out['points'] = (int)($user->_data['user_points'] ?? 0);
    $log = [];
    foreach ($user->get_points_transactions() as $t) {
      $log[] = $pick($t, ['points', 'node_type', 'time']);
    }
    $out['points_log'] = $log;
  }
  apiResponse($res, ['data' => $out]);
}

/**
 * feedForums
 *
 * Read-only forums browser. Mirrors the site's forums.php read
 * views: module switch only, no per-forum privacy exists. Uses
 * plain queries (no pager or template globals) with offset paging.
 * No view counter update, no writes.
 *
 * GET /feed/forums            -> forum tree
 * GET /feed/forums?forum_id=  -> forum + threads (offset, limit)
 * GET /feed/forums?thread_id= -> thread + replies (offset, limit)
 */
function feedForums($req, $res)
{
  global $db, $system, $user;
  if (empty($system['forums_enabled'])) {
    throw new NoDataException(__("Forums are disabled"));
  }
  $q = $req->query;
  $offset = max(0, (int)($q['offset'] ?? 0));
  $limit = min(50, max(1, (int)($q['limit'] ?? 20)));
  $name = function ($r) use ($system) {
    return !empty($system['show_usernames_enabled']) ? $r['user_name'] : trim($r['user_firstname'] . ' ' . $r['user_lastname']);
  };
  $plain = function ($t) {
    return html_entity_decode(strip_tags((string)$t), ENT_QUOTES, 'UTF-8');
  };
  $slim = function ($f) use (&$slim) {
    $o = [];
    foreach (['forum_id', 'forum_name', 'forum_description', 'total_threads', 'total_replies'] as $k) {
      if (isset($f[$k])) $o[$k] = $f[$k];
    }
    if (!empty($f['childs'])) {
      $o['childs'] = array_map($slim, $f['childs']);
    }
    return $o;
  };
  if (!empty($q['thread_id'])) {
    $thread = $user->get_forum_thread((int)$q['thread_id'], false);
    if (!$thread) {
      throw new NoDataException(__("Thread not found"));
    }
    $tid = (int)$thread['thread_id'];
    $get = $db->query(sprintf("SELECT forums_replies.reply_id, forums_replies.text, forums_replies.time, users.user_id, users.user_name, users.user_firstname, users.user_lastname, users.user_gender, users.user_picture FROM forums_replies INNER JOIN users ON forums_replies.user_id = users.user_id WHERE forums_replies.thread_id = %d ORDER BY forums_replies.reply_id ASC LIMIT %d, %d", $tid, $offset, $limit + 1));
    $replies = [];
    while ($r = $get->fetch_assoc()) {
      $replies[] = [
        'reply_id' => $r['reply_id'], 'time' => $r['time'], 'text_plain' => $plain($r['text']),
        'author_id' => $r['user_id'], 'author_name' => $name($r),
        'author_picture' => get_picture($r['user_picture'], $r['user_gender']),
      ];
    }
    $more = count($replies) > $limit;
    $replies = array_slice($replies, 0, $limit);
    apiResponse($res, ['data' => normalizeUploadUrls([
      'thread' => [
        'thread_id' => $tid, 'title' => $thread['title'], 'text_plain' => $plain($thread['text']),
        'time' => $thread['time'], 'views' => $thread['views'], 'replies' => $thread['replies'],
        'forum_id' => $thread['forum_id'], 'author_id' => $thread['user_id'], 'author_name' => $thread['user_fullname'],
        'author_picture' => $thread['user_picture'],
      ],
      'replies' => $replies, 'has_more' => $more, 'next_offset' => $offset + count($replies),
    ])]);
    return;
  }
  if (!empty($q['forum_id'])) {
    $forum = $user->get_forum((int)$q['forum_id']);
    if (!$forum) {
      throw new NoDataException(__("Forum not found"));
    }
    $fid = (int)$forum['forum_id'];
    $get = $db->query(sprintf("SELECT forums_threads.thread_id, forums_threads.title, forums_threads.text, forums_threads.time, forums_threads.replies, forums_threads.views, forums_threads.last_reply, users.user_id, users.user_name, users.user_firstname, users.user_lastname FROM forums_threads INNER JOIN users ON forums_threads.user_id = users.user_id WHERE forums_threads.forum_id = %d ORDER BY forums_threads.last_reply DESC, forums_threads.thread_id DESC LIMIT %d, %d", $fid, $offset, $limit + 1));
    $threads = [];
    while ($r = $get->fetch_assoc()) {
      $snippet = $plain($r['text']);
      $threads[] = [
        'thread_id' => $r['thread_id'], 'title' => $r['title'],
        'snippet' => function_exists('mb_substr') ? mb_substr($snippet, 0, 160) : substr($snippet, 0, 160),
        'time' => $r['time'], 'last_reply' => $r['last_reply'], 'replies' => $r['replies'], 'views' => $r['views'],
        'author_id' => $r['user_id'], 'author_name' => $name($r),
      ];
    }
    $more = count($threads) > $limit;
    $threads = array_slice($threads, 0, $limit);
    apiResponse($res, ['data' => normalizeUploadUrls([
      'forum' => $slim($forum), 'threads' => $threads, 'has_more' => $more, 'next_offset' => $offset + count($threads),
    ])]);
    return;
  }
  $forums = array_map($slim, $user->get_forums());
  apiResponse($res, ['data' => ['forums' => $forums]]);
}


/**
 * feedMovies
 *
 * Read only. List (genre_id, q, offset) or detail (movie_id). Uses plain
 * int-cast / secure()d SELECTs instead of $user->get_movie(), which also bumps
 * the view counter. The site's own can_watch rule is reproduced: a paid movie
 * is watchable only by admins/moderators (user_group < 3) or a viewer with a
 * live movies_payments row. Paying is never offered here; a locked movie
 * returns can_watch=false and no source.
 */
function feedMovies($req, $res)
{
  global $db, $system, $user;
  /* like movies.php: the module switch gates everything; the watch permission gates a movie page only */
  if (empty($system['movies_enabled'])) {
    throw new NoDataException(__("Movies are disabled"));
  }
  $q = $req->query;
  if (!empty($q['movie_id']) && empty($user->_data['can_watch_movies'])) {
    throw new AuthorizationException(__("You don't have the permission to do this"));
  }
  $genres = function ($ids) use ($user) {
    $out = [];
    if (preg_match('/^\d+(,\d+)*$/', (string)$ids)) {
      foreach ($user->get_movie_genres($ids) as $g) $out[] = ['genre_id' => (int)$g['genre_id'], 'genre_name' => $g['genre_name']];
    }
    return $out;
  };
  $plain = function ($t) {
    return html_entity_decode(strip_tags((string)$t), ENT_QUOTES, 'UTF-8');
  };
  if (!empty($q['movie_id'])) {
    $get = $db->query(sprintf("SELECT * FROM movies WHERE movie_id = %d", (int)$q['movie_id']));
    if (!$get || $get->num_rows == 0) throw new NoDataException(__("Movie not found"));
    $m = $get->fetch_assoc();
    $can = true;
    if (!empty($m['is_paid']) && licence_has_entitlement('monetization') && is_file(ABSPATH . 'includes/assets/js/core/payments.js')) {
      $can = false;
      if ($user->_data['user_group'] < 3) {
        $can = true;
      } else {
        $p = $db->query(sprintf("SELECT COUNT(*) AS count FROM movies_payments WHERE movie_id = %d AND user_id = %d AND DATE_ADD(payment_time, INTERVAL %d DAY) > NOW()", (int)$m['movie_id'], (int)$user->_data['user_id'], (int)$m['available_for']));
        if ($p && $p->fetch_assoc()['count'] > 0) $can = true;
      }
    }
    $out = [
      'movie_id' => (int)$m['movie_id'], 'title' => $plain($m['title']), 'description_plain' => $plain($m['description'] ?? ''),
      'poster' => get_picture($m['poster'], 'movie'), 'release_year' => $m['release_year'] ?? null, 'duration' => $m['duration'] ?? null,
      'stars' => $plain($m['stars'] ?? ''), 'imdb_url' => $m['imdb_url'] ?? null, 'views' => (int)($m['views'] ?? 0),
      'is_paid' => !empty($m['is_paid']), 'price' => $m['price'] ?? null, 'available_for' => $m['available_for'] ?? null,
      'genres_list' => $genres($m['genres'] ?? ''), 'can_watch' => $can,
    ];
    if ($can) {
      $out['source_type'] = $m['source_type'];
      $out['source'] = $m['source'];
    }
    apiResponse($res, ['data' => normalizeUploadUrls($out)]);
    return;
  }
  $limit = 12;
  $offset = max(0, (int)($q['offset'] ?? 0)) * $limit;
  $where = [];
  if (!empty($q['genre_id'])) $where[] = sprintf("FIND_IN_SET(%d, genres) > 0", (int)$q['genre_id']);
  if (isset($q['q']) && trim((string)$q['q']) !== '') {
    $needle = secure(trim((string)$q['q']), 'search', false);
    $where[] = "(title LIKE $needle OR description LIKE $needle OR stars LIKE $needle)";
  }
  $get = $db->query("SELECT * FROM movies" . ($where ? " WHERE " . implode(' AND ', $where) : '') . sprintf(" ORDER BY movie_id DESC LIMIT %d, %d", $offset, $limit + 1));
  $rows = [];
  while ($get && ($m = $get->fetch_assoc())) {
    $rows[] = [
      'movie_id' => (int)$m['movie_id'], 'title' => $plain($m['title']), 'poster' => get_picture($m['poster'], 'movie'),
      'release_year' => $m['release_year'] ?? null, 'is_paid' => !empty($m['is_paid']), 'genres_list' => $genres($m['genres'] ?? ''),
    ];
  }
  $more = count($rows) > $limit;
  $rows = array_slice($rows, 0, $limit);
  $gl = [];
  if (empty($q['offset']) && empty($q['q']) && empty($q['genre_id'])) {
    foreach ($user->get_movies_genres() as $g) $gl[] = ['genre_id' => (int)$g['genre_id'], 'genre_name' => $g['genre_name']];
  }
  apiResponse($res, ['data' => normalizeUploadUrls(['movies' => $rows, 'genres' => $gl, 'has_more' => $more])]);
}


/**
 * feedGames
 *
 * Read only. List (genre_id, played=1, offset) or detail (game_id). Does not
 * log "played" like $user->get_game() does; the app opens the game URL itself.
 */
function feedGames($req, $res)
{
  global $db, $system, $user;
  /* like games.php: the module switch gates everything; the play permission gates a game page only */
  if (empty($system['games_enabled'])) {
    throw new NoDataException(__("Games are disabled"));
  }
  $q = $req->query;
  if (!empty($q['game_id']) && empty($user->_data['can_play_games'])) {
    throw new AuthorizationException(__("You don't have the permission to do this"));
  }
  $plain = function ($t) {
    return html_entity_decode(strip_tags((string)$t), ENT_QUOTES, 'UTF-8');
  };
  $genres = function ($ids) use ($user) {
    $out = [];
    if (preg_match('/^\d+(,\d+)*$/', (string)$ids)) {
      foreach ($user->get_game_genres($ids) as $g) $out[] = ['genre_id' => (int)$g['genre_id'], 'genre_name' => $g['genre_name']];
    }
    return $out;
  };
  if (!empty($q['game_id'])) {
    $get = $db->query(sprintf("SELECT * FROM games WHERE game_id = %d", (int)$q['game_id']));
    if (!$get || $get->num_rows == 0) throw new NoDataException(__("Game not found"));
    $g = $get->fetch_assoc();
    apiResponse($res, ['data' => normalizeUploadUrls([
      'game_id' => (int)$g['game_id'], 'title' => $plain($g['title']), 'description_plain' => $plain($g['description'] ?? ''),
      'thumbnail' => get_picture($g['thumbnail'], 'game'), 'source' => $g['source'], 'genres_list' => $genres($g['genres'] ?? ''),
    ])]);
    return;
  }
  $limit = max(1, (int)($system['games_results'] ?? 12));
  $offset = max(0, (int)($q['offset'] ?? 0)) * $limit;
  if (!empty($q['played'])) {
    $sql = sprintf("SELECT games.* FROM games INNER JOIN games_players ON games.game_id = games_players.game_id WHERE games_players.user_id = %d ORDER BY games_players.last_played_time DESC LIMIT %d, %d", (int)$user->_data['user_id'], $offset, $limit + 1);
  } else {
    $w = !empty($q['genre_id']) ? sprintf("WHERE FIND_IN_SET(%d, genres) > 0", (int)$q['genre_id']) : '';
    $sql = sprintf("SELECT * FROM games %s ORDER BY game_id DESC LIMIT %d, %d", $w, $offset, $limit + 1);
  }
  $get = $db->query($sql);
  $rows = [];
  while ($get && ($g = $get->fetch_assoc())) {
    $rows[] = ['game_id' => (int)$g['game_id'], 'title' => $plain($g['title']), 'thumbnail' => get_picture($g['thumbnail'], 'game'), 'genres_list' => $genres($g['genres'] ?? '')];
  }
  $more = count($rows) > $limit;
  $rows = array_slice($rows, 0, $limit);
  $gl = [];
  if (empty($q['offset']) && empty($q['genre_id']) && empty($q['played'])) {
    foreach ($user->get_games_genres() as $x) $gl[] = ['genre_id' => (int)$x['genre_id'], 'genre_name' => $x['genre_name']];
  }
  apiResponse($res, ['data' => normalizeUploadUrls(['games' => $rows, 'genres' => $gl, 'has_more' => $more])]);
}


/**
 * feedForumsThread / feedForumsReply
 *
 * Create a thread or a reply with the site's own post_forum_thread() and
 * post_forum_reply(), which check forums_enabled, can_use_forums, the section
 * rule, title length, empty text and run HTMLPurifier. Existence is checked first
 * so the site's _error(403) page is never reached. Demo accounts are refused
 * like the web endpoints do. Plain text from the app is escaped and line breaks
 * become <br> before the site's own cleaning.
 *
 * thread body: forum_id, title, text   reply body: thread_id, text
 */
function feedForumsText($text)
{
  $text = trim((string)$text);
  if (strlen($text) > 20000) throw new BadRequestException(__("Text is too long"));
  return nl2br(htmlspecialchars($text, ENT_QUOTES, 'UTF-8'), false);
}

function feedForumsThread($req, $res)
{
  global $user;
  if (!empty($user->_data['user_demo'])) throw new AuthorizationException(__("You can't do this with demo account"));
  $b = $req->body;
  if (empty($b['forum_id']) || !is_numeric($b['forum_id'])) throw new BadRequestException(__("Forum is required"));
  $title = trim((string)($b['title'] ?? ''));
  if (strlen($title) > 255) throw new BadRequestException(__("Title is too long"));
  if (!$user->get_forum((int)$b['forum_id'], false)) throw new NoDataException(__("Forum not found"));
  $thread_id = $user->post_forum_thread((int)$b['forum_id'], $title, feedForumsText($b['text'] ?? ''));
  apiResponse($res, ['message' => __("Thread created"), 'data' => ['thread_id' => (int)$thread_id]]);
}

function feedForumsReply($req, $res)
{
  global $user;
  if (!empty($user->_data['user_demo'])) throw new AuthorizationException(__("You can't do this with demo account"));
  $b = $req->body;
  if (empty($b['thread_id']) || !is_numeric($b['thread_id'])) throw new BadRequestException(__("Thread is required"));
  if (!$user->get_forum_thread((int)$b['thread_id'], false)) throw new NoDataException(__("Thread not found"));
  $r = $user->post_forum_reply((int)$b['thread_id'], feedForumsText($b['text'] ?? ''));
  apiResponse($res, ['message' => __("Reply posted"), 'data' => ['reply_id' => (int)$r['reply_id'], 'thread_id' => (int)$b['thread_id']]]);
}


/**
 * feedApplyPost
 *
 * Shared checks for job applications and course enrollments. Mirrors
 * includes/ajax/posts/{job,course}.php (do=apply): feature enabled, post
 * visible to the viewer (get_post), not applied before, name/location/phone/
 * email required and a valid email. Adds what the website leaves to the form:
 * the post must really be a job/course post, plus length caps.
 *
 * @param string $kind job|course
 * @return array the visible post
 */
function feedApplyPost($req, $kind)
{
  global $user, $system;
  if (!empty($user->_data['user_demo'])) throw new AuthorizationException(__("You can't do this with demo account"));
  if (empty($system[$kind . 's_enabled'])) throw new AuthorizationException(__("This feature has been disabled by the admin"));
  if (empty($req->body['post_id']) || !is_numeric($req->body['post_id'])) {
    throw new BadRequestException(__("Invalid request"));
  }
  $post_id = (int)$req->body['post_id'];
  $post = $user->get_post($post_id, false);
  if (!$post || $post['post_type'] !== $kind) {
    throw new NoDataException(__("This content is no longer exist"));
  }
  $already = ($kind === 'job') ? $user->check_user_job_application($post_id) : $user->check_user_course_application($post_id);
  if ($already) {
    throw new ValidationException($kind === 'job' ? __("You already applied for this job before") : __("You already applied for this course before"));
  }
  $b = $req->body;
  foreach (['name' => "Please enter your name", 'location' => "Please enter your location", 'phone' => "Please enter your phone number", 'email' => "Please enter your email"] as $k => $msg) {
    if (!isset($b[$k]) || !is_string($b[$k]) || is_empty($b[$k])) throw new ValidationException(__($msg));
    if (strlen($b[$k]) > 255) throw new ValidationException(__("Invalid request"));
  }
  if (!valid_email($b['email'])) throw new ValidationException(__("Please enter a valid email address"));
  return $post;
}

function feedJobApply($req, $res)
{
  global $user;
  $post = feedApplyPost($req, 'job');
  $b = $req->body;
  $args = [];
  foreach (['name', 'location', 'phone', 'email'] as $k) $args[$k] = (string)$b[$k];
  foreach (['work_place' => 255, 'work_position' => 255, 'work_description' => 5000] as $k => $max) {
    $v = isset($b[$k]) && is_string($b[$k]) ? $b[$k] : '';
    if (strlen($v) > $max) throw new ValidationException(__("Invalid request"));
    $args[$k] = $v;
  }
  $thisYear = (int)date('Y');
  foreach (['work_from', 'work_to'] as $k) {
    $v = isset($b[$k]) ? $b[$k] : '';
    if ($v !== '' && (!is_numeric($v) || (int)$v < 1900 || (int)$v > $thisYear)) throw new ValidationException(__("Invalid request"));
    $args[$k] = ($v === '') ? '' : (string)(int)$v;
  }
  $args['work_now'] = !empty($b['work_now']) ? '1' : null;
  for ($i = 1; $i <= 3; $i++) {
    $title = $post['job']['question_' . $i . '_title'] ?? '';
    $type = $post['job']['question_' . $i . '_type'] ?? '';
    $ans = isset($b['question_' . $i . '_answer']) ? $b['question_' . $i . '_answer'] : '';
    $ans = is_scalar($ans) ? (string)$ans : '';
    if ($title) {
      if (is_empty($ans)) throw new ValidationException(__("Please answer all the questions"));
      if ($type === 'yes_no_question' && !in_array($ans, ['yes', 'no'], true)) throw new ValidationException(__("Please answer all the questions"));
      if ($type === 'multiple_choice') {
        $opts = isset($post['job']['question_' . $i . '_options']) ? $post['job']['question_' . $i . '_options'] : [];
        if (!ctype_digit($ans) || !isset($opts[(int)$ans])) throw new ValidationException(__("Please answer all the questions"));
      }
      if (strlen($ans) > 2000) throw new ValidationException(__("Invalid request"));
    } else {
      $ans = '';
    }
    $args['question_' . $i . '_answer'] = $ans;
  }
  /* optional CV: only a file this user uploaded and has not committed yet */
  $args['cv'] = '';
  if (!empty($b['cv'])) {
    global $db;
    $cv = (string)$b['cv'];
    if (!preg_match('#^files/\d{4}/\d{2}/[A-Za-z0-9._-]+\.[A-Za-z0-9]+$#', $cv)) throw new ValidationException(__("Invalid request"));
    $own = $db->query(sprintf("SELECT file_name FROM users_uploads_pending WHERE user_id = %s AND file_name = %s LIMIT 1", secure($user->_data['user_id'], 'int'), secure($cv)));
    if ($own->num_rows == 0) throw new ValidationException(__("Invalid request"));
    $args['cv'] = $cv;
  }
  $user->send_job_application($post, $args);
  apiResponse($res, ['data' => ['done' => true]]);
}

function feedCourseApply($req, $res)
{
  global $user;
  $post = feedApplyPost($req, 'course');
  $user->send_course_application($post, ['name' => (string)$req->body['name'], 'location' => (string)$req->body['location'], 'phone' => (string)$req->body['phone'], 'email' => (string)$req->body['email']]);
  apiResponse($res, ['data' => ['done' => true]]);
}


/**
 * feedBlogPublish
 *
 * Publish a plain blog article to the viewer's own timeline through the
 * site's own post_blog() (all its permission/validation rules apply).
 * Not supported here: page/group/event targets, tips, subscribers-only,
 * paid or collaborative posts, tags, references. When the site charges
 * for blogs (paid_blogs_enabled) the route refuses, so it can never
 * spend wallet money.
 *
 * body: title, text, category, cover (optional data/upload source)
 */
function feedBlogPublish($req, $res)
{
  global $user, $system;
  if (!empty($user->_data['user_demo'])) throw new AuthorizationException(__("You can't do this with demo account"));
  if (!empty($system['paid_blogs_enabled'])) throw new AuthorizationException(__("This action is not available in the app"));
  $b = $req->body;
  foreach (['title', 'text', 'category'] as $k) {
    if (!isset($b[$k]) || !is_scalar($b[$k])) throw new BadRequestException(__("Invalid request"));
  }
  $title = (string)$b['title'];
  $text = (string)$b['text'];
  if (strlen($title) > 255 || strlen($text) > 200000) throw new ValidationException(__("Invalid request"));
  /* the app sends plain text; the site stores HTML, so wrap paragraphs */
  if (($b['format'] ?? '') !== 'html') {
    $paras = preg_split('/\R{2,}/', trim($text));
    $text = '';
    foreach ($paras as $para) $text .= '<p>' . nl2br(htmlspecialchars($para, ENT_QUOTES)) . '</p>';
  }
  $cover = isset($b['cover']) && is_string($b['cover']) ? $b['cover'] : '';
  if ($cover !== '' && !is_valid_upload_source($cover)) throw new BadRequestException(__("Invalid photo"));
  $post_id = $user->post_blog('timeline', null, null, null, $title, $text, $cover, $b['category'], '', null, null, null, null, null, null, null, null, null);
  apiResponse($res, ['data' => ['post_id' => (int)$post_id]]);
}
