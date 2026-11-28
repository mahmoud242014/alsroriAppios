<?php
class NoDataException extends Exception {}
class BadRequestException extends Exception {}
function __($s) { return $s; }
function get_picture($p, $t) { return $p ?: "blank_$t.png"; }
$GLOBALS['OUT'] = null;
function apiResponse($res, $d) { $GLOBALS['OUT'] = $d; }
require getenv('CTRL');

class MockUser {
  public $_data = ['user_id' => 10, 'user_group' => 3];
  public $_is_admin = false; public $_is_moderator = false;
  public $c;
  function __construct($c) { $this->c = $c; $this->_is_admin = !empty($c['site_admin']); $this->_is_moderator = !empty($c['site_mod']); if (!empty($c['group_staff'])) $this->_data['user_group'] = 1; }
  function get_page($id) { return ['page_title'=>'P','page_name'=>'p','page_picture'=>'','page_cover'=>'','page_description'=>'','page_likes'=>1,'page_verified'=>0,'page_admin'=>1,'page_monetization_enabled'=>!empty($this->c['paid']),'page_monetization_plans'=>1]; }
  function get_group($id) { return ['group_title'=>'G','group_name'=>'g','group_picture'=>'','group_cover'=>'','group_description'=>'secret desc','group_members'=>3,'group_privacy'=>$this->c['privacy'],'group_admin'=>1,'group_monetization_enabled'=>!empty($this->c['paid']),'group_monetization_plans'=>1]; }
  function get_event($id) { return ['event_title'=>'E','event_cover'=>'','event_description'=>'','event_going'=>1,'event_interested'=>1,'event_location'=>'','event_start_date'=>'','event_end_date'=>'','event_privacy'=>$this->c['privacy']]; }
  function check_page_adminship($u,$i){return !empty($this->c['admin']);} function check_group_adminship($u,$i){return !empty($this->c['admin']);} function check_event_adminship($u,$i){return !empty($this->c['admin']);}
  function check_page_membership($u,$i){return !empty($this->c['member']);}
  function check_group_membership($u,$i){return $this->c['m'] ?? false;}
  function check_event_membership($u,$i){return $this->c['em'] ?? false;}
  function check_group_invitation($u,$i){return !empty($this->c['invited']);}
  function check_user_permission($u,$p){return true;}
  function is_subscribed($id,$kind){return !empty($this->c['subscribed']);}
  function get_posts($args){ $GLOBALS['POSTS_ASKED'] = $args['get']; return [['post_id'=>1]]; }
}
$system = ['pages_enabled'=>1,'groups_enabled'=>1,'events_enabled'=>1,'system_uploads'=>'u','newsfeed_results'=>10,'monetization_enabled'=>1];
$cases = json_decode(file_get_contents(getenv('CASES')), true);
$fail = 0;
foreach ($cases as $c) {
  $user = new MockUser($c);
  $GLOBALS['OUT'] = null; $GLOBALS['POSTS_ASKED'] = null;
  $req = (object)['query' => ['type' => $c['type'], 'id' => '5']];
  try { feedSpace($req, null); $res = $GLOBALS['OUT']['data']['locked'] ? 'locked' : (count($GLOBALS['OUT']['data']['posts']) ? 'open' : 'open-empty'); $desc = $GLOBALS['OUT']['data']['info']['description'] ?? ''; }
  catch (NoDataException $e) { $res = 'hidden'; $desc = ''; }
  $asked = $GLOBALS['POSTS_ASKED'] !== null;
  $ok = ($res === $c['expect']) && (($c['expect'] === 'open') === $asked);
  if (!$ok) $fail++;
  echo ($ok ? 'PASS ' : 'FAIL ') . $c['name'] . " => $res" . ($asked ? ' (posts queried)' : ' (posts NOT queried)') . "\n";
}
echo $fail ? "FAILURES: $fail\n" : "ALL PASS (" . count($cases) . ")\n";
