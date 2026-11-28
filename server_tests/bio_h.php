<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {}
function __($s){return $s;} function get_picture($p,$t){return $p;}
function secure($v,$t='',$q=true){ if($v!=='null'){ $v=htmlentities((string)$v,ENT_QUOTES,'utf-8'); $v=addslashes($v); if($t==='int'){ $v=$q?"'".intval($v)."'":intval($v);} else { $v=$q?"'".$v."'":$v; } } return $v; }
function print_money($x){return '$'.number_format($x,2);}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
require getenv('CTRL');
class DB{public $sql=[];function query($s){$this->sql[]=$s;}}
class U{public $_data=['user_id'=>10,'user_wallet_balance'=>12.5,'user_points'=>7]; public $settings_called=false;
 function settings($a,$b){$this->settings_called=true;}
 function wallet_get_transactions(){return [['transaction_id'=>1,'amount'=>'5','type'=>'in','date'=>'d','node_type'=>'recharge','secret'=>'X']];}
 function get_points_transactions(){return [['points'=>5,'node_type'=>'x','time'=>'t','secret'=>'Y']];}}
$db=new DB;$user=new U;$system=['biography_info_enabled'=>1];
function bio($b){global $db,$user;$db->sql=[];$user->settings_called=false;$GLOBALS['OUT']=null;try{feedProfileEdit((object)['body'=>$b],null);echo "OK ",json_encode($GLOBALS['OUT'])," | ",implode(';',$db->sql)," | settings_called=",var_export($user->settings_called,true),"\n";}catch(Exception $e){echo get_class($e)," | sql=",count($db->sql),"\n";}}
bio(['section'=>'bio','fields'=>['biography'=>"Hi <b>there</b>'; DROP TABLE users;--"]]);
bio(['section'=>'bio','fields'=>['biography'=>str_repeat('a',1001)]]);
bio(['section'=>'bio','fields'=>['biography'=>['x']]]);
bio(['section'=>'bio','fields'=>['biography'=>'x','user_id'=>99,'firstname'=>'Z']]);
bio(['section'=>'bio']);
$system['biography_info_enabled']=0; bio(['section'=>'bio','fields'=>['biography'=>'x']]); $system['biography_info_enabled']=1;
bio(['section'=>'password','fields'=>['a'=>'b']]);
$system=['wallet_enabled'=>1,'points_enabled'=>1,'biography_info_enabled'=>1];
feedWallet(null,null); $o=$GLOBALS['OUT']['data']; echo json_encode($o),"\n";
echo isset($o['transactions'][0]['secret'])||isset($o['points_log'][0]['secret']) ? "WALLET LEAK\n":"wallet whitelist ok\n";
$system['wallet_enabled']=0;$system['points_enabled']=0;feedWallet(null,null);echo json_encode($GLOBALS['OUT']['data']),"\n";
