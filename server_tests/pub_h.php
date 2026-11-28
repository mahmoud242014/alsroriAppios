<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {}
function __($s){return $s;} function get_picture($p,$t){return $p;} function is_valid_upload_source($s){return true;}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
require getenv('CTRL');
class U{public $_data=['user_id'=>1]; public $calls=0; function publisher($i){$this->calls++; $this->last=$i['privacy']; return ['post_id'=>5];}}
$user=new U;
function t($label,$src,$body){global $user,$system;$system=['newsfeed_source'=>$src];$user->calls=0;$GLOBALS['OUT']=null;try{feedPostPublish((object)['body'=>$body],null);echo "$label => published as ",$user->last," (publisher calls=",$user->calls,")\n";}catch(BadRequestException $e){echo "$label => REJECTED ",$e->getMessage()," (publisher calls=",$user->calls,")\n";}}
t('default src, friends','default',['message'=>'x','privacy'=>'friends']);
t('default src, me','default',['message'=>'x','privacy'=>'me']);
t('default src, public','default',['message'=>'x','privacy'=>'public']);
t('all_posts, friends (stale picker)','all_posts',['message'=>'x','privacy'=>'friends']);
t('all_posts, me (stale picker)','all_posts',['message'=>'x','privacy'=>'me']);
t('all_posts, public','all_posts',['message'=>'x','privacy'=>'public']);
t('all_posts, no privacy field (disabled picker)','all_posts',['message'=>'x']);
t('default, bogus value','default',['message'=>'x','privacy'=>'custom']);
