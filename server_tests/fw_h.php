<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {} class AuthorizationException extends Exception {}
function __($s){return $s;}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
require getenv('CTRL');
class U{public $_data=['user_id'=>1]; public $log=[];
 function get_forum($id,$c){return $id==5?['forum_id'=>5]:false;}
 function get_forum_thread($id,$u){return $id==9?['thread_id'=>9]:false;}
 function post_forum_thread($f,$t,$x){$this->log[]=['thread',$f,$t,$x];return 77;}
 function post_forum_reply($t,$x){$this->log[]=['reply',$t,$x];return ['reply_id'=>88,'thread'=>[]];}}
$user=new U;
function t($label,$fn,$body,$ud=[]){global $user;$user->_data=['user_id'=>1]+$ud;$user->log=[];$GLOBALS['OUT']=null;
 try{$fn((object)['body'=>$body],null);echo "$label => ",json_encode($GLOBALS['OUT']['data']),' site calls=',json_encode($user->log),"\n";}catch(Exception $e){echo "$label => ",get_class($e),': ',$e->getMessage(),' site calls=',count($user->log),"\n";}}
t('thread ok','feedForumsThread',['forum_id'=>'5','title'=>'Hello','text'=>"line1\n<script>x</script> & y"]);
t('thread demo','feedForumsThread',['forum_id'=>'5','title'=>'Hello','text'=>'x'],['user_demo'=>1]);
t('thread no forum id','feedForumsThread',['title'=>'Hello','text'=>'x']);
t('thread id injection','feedForumsThread',['forum_id'=>'5 OR 1=1','title'=>'Hello','text'=>'x']);
t('thread unknown forum','feedForumsThread',['forum_id'=>'6','title'=>'Hello','text'=>'x']);
t('thread long title','feedForumsThread',['forum_id'=>'5','title'=>str_repeat('a',256),'text'=>'x']);
t('thread huge text','feedForumsThread',['forum_id'=>'5','title'=>'Hello','text'=>str_repeat('a',20001)]);
t('thread empty title (site rule decides)','feedForumsThread',['forum_id'=>'5','title'=>'  ','text'=>'x']);
t('reply ok','feedForumsReply',['thread_id'=>'9','text'=>"hi\nthere"]);
t('reply demo','feedForumsReply',['thread_id'=>'9','text'=>'x'],['user_demo'=>1]);
t('reply unknown thread','feedForumsReply',['thread_id'=>'10','text'=>'x']);
t('reply bad id','feedForumsReply',['thread_id'=>'abc','text'=>'x']);
