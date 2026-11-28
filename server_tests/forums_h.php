<?php
class NoDataException extends Exception {}
function __($s){return $s;} function get_picture($p,$t){return $p?:"blank_$t.png";}
function secure($v,$t=''){return $v;}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
require getenv('CTRL');
class Res{public $n=0;public $rows=[];public $i=0;function __construct($r){$this->rows=$r;} function fetch_assoc(){return $this->rows[$this->i++]??null;}}
class DB{public $sql=[];function query($s){$this->sql[]=$s; if(strpos($s,'forums_replies')!==false) return new Res([['reply_id'=>1,'text'=>'a &amp; <b>b</b>','time'=>'t','user_id'=>3,'user_name'=>'u','user_firstname'=>'F','user_lastname'=>'L','user_gender'=>'male','user_picture'=>'']]); return new Res([['thread_id'=>2,'title'=>'T','text'=>'x','time'=>'t','replies'=>1,'views'=>2,'last_reply'=>'t','user_id'=>3,'user_name'=>'u','user_firstname'=>'F','user_lastname'=>'L'],['thread_id'=>3,'title'=>'T2','text'=>'y','time'=>'t','replies'=>0,'views'=>0,'last_reply'=>'t','user_id'=>3,'user_name'=>'u','user_firstname'=>'F','user_lastname'=>'L']]);}}
class U{function get_forums(){return [['forum_id'=>1,'forum_name'=>'A','forum_description'=>'d','total_threads'=>1,'total_replies'=>0,'secret'=>'X','childs'=>[['forum_id'=>2,'forum_name'=>'B','total_threads'=>0,'total_replies'=>0,'hid'=>1]]]];}
 function get_forum($id){return $id==9?false:['forum_id'=>$id,'forum_name'=>'A','total_threads'=>1,'total_replies'=>0];}
 function get_forum_thread($id,$v=false){ if($v)throw new Exception('views updated'); return $id==9?false:['thread_id'=>$id,'title'=>'T','text'=>'hi','time'=>'t','views'=>1,'replies'=>1,'forum_id'=>1,'user_id'=>3,'user_fullname'=>'F L','user_picture'=>'p.png'];}}
$db=new DB; $user=new U;
function run($q,$en=1){global $system;$system=['forums_enabled'=>$en,'system_uploads'=>'u'];$GLOBALS['OUT']=null;try{feedForums((object)['query'=>$q],null);echo json_encode($GLOBALS['OUT'],JSON_UNESCAPED_UNICODE),"\n";}catch(NoDataException $e){echo "NODATA ",$e->getMessage(),"\n";}}
run([]);run(['forum_id'=>1,'limit'=>1]);run(['thread_id'=>2]);run(['thread_id'=>9]);run(['forum_id'=>9]);run([],0);run(['forum_id'=>"1 OR 1=1",'offset'=>"-5; DROP"]);
echo end($db->sql),"\n";
