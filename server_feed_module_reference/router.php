<?php

/**
 * APIs -> modules -> feed -> router
 *
 * Read-only native-app extension: newsfeed, posts, comments,
 * stories, profile, notifications, search.
 * Reuses Sngine core functions so privacy, ownership and
 * visibility checks stay identical to the website.
 *
 * @package Sngine
 * @author Zamblek
 */

// get controller
require('modules/feed/controller.php');

# [get] newsfeed posts
$app->get('/feed/posts', function ($req, $res) {
  feedPosts($req, $res);
});

# [get] single post
$app->get('/feed/post', function ($req, $res) {
  feedPost($req, $res);
});

# [get] post comments
$app->get('/feed/comments', function ($req, $res) {
  feedComments($req, $res);
});

# [get] user profile (+ its posts)
$app->get('/feed/profile', function ($req, $res) {
  feedProfile($req, $res);
});

# [get] notifications
$app->get('/feed/notifications', function ($req, $res) {
  feedNotifications($req, $res);
});

# [get] search
$app->get('/feed/search', function ($req, $res) {
  feedSearch($req, $res);
});

# [get] stories
$app->get('/feed/stories', function ($req, $res) {
  feedStories($req, $res);
});

# [get] story viewers (owner-only)
$app->get('/feed/story/viewers', function ($req, $res) {
  feedStoryViewers($req, $res);
});

# [post] publish a story (photos/videos/text/audio)
$app->post('/feed/story/publish', function ($req, $res) {
  feedStoryPublish($req, $res);
});

# [post] react to a story media item
$app->post('/feed/story/react', function ($req, $res) {
  feedStoryReact($req, $res);
});

# [post] react to a post
$app->post('/feed/post/react', function ($req, $res) {
  feedPostReact($req, $res);
});

# [post] comment on a post
$app->post('/feed/comment', function ($req, $res) {
  feedPostComment($req, $res);
});

# [post] share a post to the viewer's timeline
$app->post('/feed/post/share', function ($req, $res) {
  feedPostShare($req, $res);
});

# [post] remove the viewer's reaction from a post
$app->post('/feed/post/unreact', function ($req, $res) {
  feedPostUnreact($req, $res);
});

# [post] publish a text/photo post on the viewer's timeline
$app->post('/feed/post/publish', function ($req, $res) {
  feedPostPublish($req, $res);
});

# [post] edit the text of an own post
$app->post('/feed/post/edit', function ($req, $res) {
  feedPostEdit($req, $res);
});

# [post] delete an own post
$app->post('/feed/post/delete', function ($req, $res) {
  feedPostDelete($req, $res);
});

# [get] which site sections are enabled (boolean flags only)
$app->get('/feed/modules', function ($req, $res) {
  feedModules($req, $res);
});

# [get] friends list (own or a user's)
$app->get('/feed/friends', function ($req, $res) {
  feedFriends($req, $res);
});

# [get] pending friend requests
$app->get('/feed/friend_requests', function ($req, $res) {
  feedFriendRequests($req, $res);
});

# [post] friend / follow actions
$app->post('/feed/connect', function ($req, $res) {
  feedConnect($req, $res);
});

# [get] pages / groups / events browse
$app->get('/feed/directory', function ($req, $res) {
  feedDirectory($req, $res);
});

# [get] replies of a comment
$app->get('/feed/replies', function ($req, $res) {
  feedReplies($req, $res);
});

# [post] delete / edit / react to a comment
$app->post('/feed/comment/delete', function ($req, $res) {
  feedCommentDelete($req, $res);
});
$app->post('/feed/comment/edit', function ($req, $res) {
  feedCommentEdit($req, $res);
});
$app->post('/feed/comment/react', function ($req, $res) {
  feedCommentReact($req, $res);
});

$app->post('/feed/profile/edit', function ($req, $res) {
  feedProfileEdit($req, $res);
});
$app->post('/feed/poll/vote', function ($req, $res) {
  feedPollVote($req, $res);
});
$app->get('/feed/space', function ($req, $res) {
  feedSpace($req, $res);
});
$app->get('/feed/forums', function ($req, $res) {
  feedForums($req, $res);
});
$app->get('/feed/movies', function ($req, $res) {
  feedMovies($req, $res);
});
$app->get('/feed/games', function ($req, $res) {
  feedGames($req, $res);
});
$app->post('/feed/blog/publish', function ($req, $res) {
  feedBlogPublish($req, $res);
});
$app->post('/feed/job/apply', function ($req, $res) {
  feedJobApply($req, $res);
});
$app->post('/feed/course/apply', function ($req, $res) {
  feedCourseApply($req, $res);
});
$app->post('/feed/forums/thread', function ($req, $res) {
  feedForumsThread($req, $res);
});
$app->post('/feed/forums/reply', function ($req, $res) {
  feedForumsReply($req, $res);
});
$app->get('/feed/wallet', function ($req, $res) {
  feedWallet($req, $res);
});
