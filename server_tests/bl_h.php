<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {} class AuthorizationException extends Exception {} class ValidationException extends Exception {}
function __($s){return $s;}
function is_valid_upload_source($s){return is_string($s)&&preg_match('#^files/\d{4}/\d{2}/[\w.-]+$#',$s);}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
$system=['paid_blogs_enabled'=>0];
$db=null;
require getenv('CTRL');
class U{public $_data=['user_id'=>1]; public $log=[];
 function post_blog(){$this->log[]=func_get_args();return 77;}}
$user=new U;
function t($label,$body,$ud=[]){global $user;$user->_data=['user_id'=>1]+$ud;$user->log=[];$GLOBALS['OUT']=null;
 try{feedBlogPublish((object)['body'=>$body],null);echo "$label => ",json_encode($GLOBALS['OUT']['data']),' call=',json_encode($user->log),"\n";}catch(Exception $e){echo "$label => ",get_class($e),': ',$e->getMessage(),' calls=',count($user->log),"\n";}}
t('ok plain text',['title'=>'Hello','text'=>"Line one\nline two\n\nSecond <b>para</b> & more",'category'=>'3']);
t('ok html passthrough',['title'=>'Hello','text'=>'<p>x</p>','category'=>'3','format'=>'html']);
t('ok cover',['title'=>'Hello','text'=>'x','category'=>'3','cover'=>'files/2026/11/a.jpg']);
t('bad cover',['title'=>'Hello','text'=>'x','category'=>'3','cover'=>'../../etc/passwd']);
t('missing title',['text'=>'x','category'=>'3']);
t('array text',['title'=>'Hello','text'=>['a'],'category'=>'3']);
t('long title',['title'=>str_repeat('a',300),'text'=>'x','category'=>'3']);
t('demo',['title'=>'Hello','text'=>'x','category'=>'3'],['user_demo'=>1]);
$system['paid_blogs_enabled']=1; t('paid blogs site refuses (no wallet spend)',['title'=>'Hello','text'=>'x','category'=>'3']);
