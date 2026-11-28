<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {} class AuthorizationException extends Exception {} class ValidationException extends Exception {} function is_empty($v){return trim((string)$v)==='';}
function __($s){return $s;} function get_picture($p,$t){return $p;}
function secure($v,$t=''){return $t=='int'?(int)$v:"'".addslashes((string)$v)."'";}
function is_valid_upload_source($source){ if(!is_string($source)||$source==='')return false; if(str_contains($source,'..')||str_contains($source,"\0"))return false; if($source[0]==='/'||str_contains($source,'\\'))return false; return (bool)preg_match('#^(files|photos|sounds|videos)/\d{4}/\d{2}/[A-Za-z0-9._-]+\.[A-Za-z0-9]+$#',$source);}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
$GLOBALS['CONV']=[]; function ffmpeg_convert($a,$b,$c,$d,$e){$GLOBALS['CONV'][]=[$a,$b,$c,$e];}
class R{public $num_rows;public $rows;function __construct($r){$this->rows=$r;$this->num_rows=count($r);} function fetch_assoc(){return array_shift($this->rows);}}
class DB{function query($q){ if(strpos($q,'users_uploads_pending')!==false){ preg_match("/user_id = (\d+) AND file_name = '([^']*)'/",$q,$m); $ok=($m[1]==1 && in_array($m[2],['videos/2026/11/mine.mp4','videos/2026/11/mine2.mp4','photos/2026/11/th.jpg'])); return new R($ok?[['file_name'=>$m[2]]]:[]);} if(strpos($q,'posts_videos_categories')!==false){ if(strpos($q,'WHERE')===false) return new R([['category_id'=>'2','category_name'=>'Fun']]); preg_match('/category_id = (\d+)/',$q,$m); return new R($m[1]==2?[['category_id'=>2]]:[]);} return new R([]);} }
$db=new DB;
require getenv('CTRL');
class U{public $_data; public $calls=0; public $last; function publisher($i){$this->calls++; $this->last=$i; return ['post_id'=>5,'author_id'=>1];}}
$user=new U;
function t($label,$perm,$body,$sys=[]){global $user,$system;$system=$sys+['newsfeed_source'=>'default'];$user->_data=['user_id'=>1]+$perm;$user->calls=0;$user->last=null;$GLOBALS['OUT']=null;
 try{feedPostPublish((object)['body'=>$body],null);$l=$user->last;echo "$label => OK publisher calls=",$user->calls," reel=",json_encode($l['reel']??null)," video=",json_encode($l['video']??null)," cat=",json_encode($l['video_category']),' processing=',json_encode($GLOBALS['OUT']['data']['processing']),' poll=',json_encode($l['poll_options']??null),' rth=',json_encode($l['reel_thumbnail']),' vth=',json_encode($l['video_thumbnail']),"\n";}
 catch(Exception $e){echo "$label => ",get_class($e),': ',$e->getMessage()," (publisher calls=",$user->calls,")\n";}}
$P=['can_add_reels'=>1,'can_upload_videos'=>1];
t('reel ok',$P,['reel'=>'videos/2026/11/mine.mp4']);
t('video ok cat2',$P,['video'=>'videos/2026/11/mine.mp4','video_category'=>2,'message'=>'hi']);
t('video no category',$P,['video'=>'videos/2026/11/mine.mp4']);
t('video bad category',$P,['video'=>'videos/2026/11/mine.mp4','video_category'=>9]);
t('reel no permission',['can_add_reels'=>0,'can_upload_videos'=>1],['reel'=>'videos/2026/11/mine.mp4']);
t('video no permission',['can_add_reels'=>1,'can_upload_videos'=>0],['video'=>'videos/2026/11/mine.mp4','video_category'=>2]);
t("someone else's file",$P,['reel'=>'videos/2026/11/theirs.mp4']);
t('traversal',$P,['reel'=>'videos/2026/11/../../x.mp4']);
t('photo path as video',$P,['video'=>'photos/2026/11/a.jpg','video_category'=>2]);
t('reel + video together',$P,['reel'=>'videos/2026/11/mine.mp4','video'=>'videos/2026/11/mine2.mp4','video_category'=>2]);
t('reel + photos',$P,['reel'=>'videos/2026/11/mine.mp4','photos'=>['photos/2026/11/a.jpg']]);
t('reel, friends in all_posts',$P,['reel'=>'videos/2026/11/mine.mp4','privacy'=>'friends'],['newsfeed_source'=>'all_posts']);
t('reel+thumb',$P,['reel'=>'videos/2026/11/mine.mp4','thumbnail'=>'photos/2026/11/th.jpg']);
t('video+thumb',$P,['video'=>'videos/2026/11/mine.mp4','video_category'=>2,'thumbnail'=>'photos/2026/11/th.jpg']);
t('thumb not owned',$P,['reel'=>'videos/2026/11/mine.mp4','thumbnail'=>'photos/2026/11/other.jpg']);
t('thumb wrong folder',$P,['reel'=>'videos/2026/11/mine.mp4','thumbnail'=>'videos/2026/11/mine2.mp4']);
t('thumb without media',$P,['message'=>'x','thumbnail'=>'photos/2026/11/th.jpg']);
t('reel ffmpeg on+thumb',$P,['reel'=>'videos/2026/11/mine.mp4','thumbnail'=>'photos/2026/11/th.jpg'],['ffmpeg_enabled'=>'1']);
t('reel ffmpeg on',$P,['reel'=>'videos/2026/11/mine.mp4'],['ffmpeg_enabled'=>'1']);
$PL=['can_add_polls_posts'=>1];
t('poll ok',$PL,['message'=>'Best?','poll_options'=>['a','b']]);
t('poll blank option skipped, then <2',$PL,['message'=>'Q','poll_options'=>['a','  ']]);
t('poll one option',$PL,['message'=>'Q','poll_options'=>['a']]);
t('poll duplicate',$PL,['message'=>'Q','poll_options'=>['a','a']]);
t('poll too long',$PL,['message'=>'Q','poll_options'=>['a',str_repeat('x',256)]]);
t('poll no question',$PL,['message'=>'','poll_options'=>['a','b']]);
t('poll no permission',['can_add_polls_posts'=>0],['message'=>'Q','poll_options'=>['a','b']]);
t('poll + photos',$PL,['message'=>'Q','poll_options'=>['a','b'],'photos'=>['photos/2026/11/a.jpg']]);
t('poll + reel',$PL+$P,['message'=>'Q','poll_options'=>['a','b'],'reel'=>'videos/2026/11/mine.mp4']);
t('poll bad type',$PL,['message'=>'Q','poll_options'=>['a',['x']]]);
t('poll JSON string',$PL,['message'=>'Q','poll_options'=>'["x","y","z"]']);
t('poll friends in all_posts',$PL,['message'=>'Q','poll_options'=>['a','b'],'privacy'=>'friends'],['newsfeed_source'=>'all_posts']);
register_shutdown_function(function(){echo "shutdown conversions: ",json_encode($GLOBALS['CONV']),"\n";});
$system=['newsfeed_source'=>'default'];$user->_data=['user_id'=>1,'can_add_reels'=>1,'can_upload_videos'=>1];
feedModules((object)['body'=>[]],null); echo 'modules caps: ',json_encode(array_intersect_key($GLOBALS['OUT']['data'],array_flip(['can_add_reels','can_upload_videos','video_categories']))),"\n";
