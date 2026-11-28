<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {} class AuthorizationException extends Exception {} class ValidationException extends Exception {}
function __($s){return $s;}
function is_empty($v){return !isset($v) || trim($v)==='';}
function valid_email($e){return (bool)filter_var($e,FILTER_VALIDATE_EMAIL);}
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
$system=['jobs_enabled'=>1,'courses_enabled'=>1];
function secure($v,$t=null,$q=true){return is_numeric($v)&&$t==='int'?(int)$v:"'".addslashes((string)$v)."'";}
class R{public $num_rows;function __construct($n){$this->num_rows=$n;}}
class DB{public $pending=['files/2026/11/cv.pdf'];function query($sql){preg_match("/file_name = '([^']*)'/",$sql,$m);return new R(in_array($m[1]??'',$this->pending)?1:0);}}
$db=new DB;
require getenv('CTRL');
$job=['post_id'=>10,'post_type'=>'job','job'=>['question_1_title'=>'Why?','question_1_type'=>'free_text','question_2_title'=>'Remote?','question_2_type'=>'yes_no_question','question_3_title'=>'Shift','question_3_type'=>'multiple_choice','question_3_options'=>['day','night']]];
$plain=['post_id'=>11,'post_type'=>'job','job'=>['question_1_title'=>'','question_2_title'=>'','question_3_title'=>'']];
class U{public $_data=['user_id'=>1]; public $log=[]; public $applied=[];
 function get_post($id,$f){switch($id){case 10:return $GLOBALS['job'];case 11:return $GLOBALS['plain'];case 14:return ['post_id'=>14]+$GLOBALS['plain'];case 12:return ['post_id'=>12,'post_type'=>'photos'];case 13:return ['post_id'=>13,'post_type'=>'course'];}return false;}
 function check_user_job_application($id){return $id==14;} function check_user_course_application($id){return $id==13&&!empty($this->applied);}
 function send_job_application($p,$a){$this->log[]=['job',$p['post_id'],$a];}
 function send_course_application($p,$a){$this->log[]=['course',$p['post_id'],$a];}}
$user=new U;
function t($label,$fn,$body,$ud=[]){global $user;$user->_data=['user_id'=>1]+$ud;$user->log=[];$GLOBALS['OUT']=null;
 try{$fn((object)['body'=>$body],null);echo "$label => ",json_encode($GLOBALS['OUT']['data']),' site calls=',json_encode($user->log),"\n";}catch(Exception $e){echo "$label => ",get_class($e),': ',$e->getMessage(),' site calls=',count($user->log),"\n";}}
$base=['name'=>'A B','location'=>'Cairo','phone'=>'123','email'=>'a@b.co'];
t('job ok (3 questions)','feedJobApply',['post_id'=>'10']+$base+['question_1_answer'=>'because','question_2_answer'=>'yes','question_3_answer'=>'1','work_from'=>'2015','work_to'=>'2020','work_now'=>'1','work_place'=>'X']);
t('job ok no questions','feedJobApply',['post_id'=>'11']+$base);
t('job unanswered question','feedJobApply',['post_id'=>'10']+$base+['question_1_answer'=>'x','question_2_answer'=>'yes']);
t('job bad yes/no','feedJobApply',['post_id'=>'10']+$base+['question_1_answer'=>'x','question_2_answer'=>'maybe','question_3_answer'=>'0']);
t('job choice out of range','feedJobApply',['post_id'=>'10']+$base+['question_1_answer'=>'x','question_2_answer'=>'no','question_3_answer'=>'5']);
t('job answers to absent questions are dropped','feedJobApply',['post_id'=>'11']+$base+['question_1_answer'=>'smuggled']);
t('job already applied','feedJobApply',['post_id'=>'14']+$base);
t('job wrong post type','feedJobApply',['post_id'=>'12']+$base);
t('job missing post','feedJobApply',['post_id'=>'99']+$base);
t('job demo','feedJobApply',['post_id'=>'11']+$base,['user_demo'=>1]);
t('job bad email','feedJobApply',['post_id'=>'11','email'=>'nope']+$base);
t('job missing phone','feedJobApply',['post_id'=>'11','phone'=>'']+$base);
t('job id injection','feedJobApply',['post_id'=>'11 OR 1=1']+$base);
t('job year out of range','feedJobApply',['post_id'=>'11','work_from'=>'1800']+$base);
t('job cv owned','feedJobApply',['post_id'=>'11','cv'=>'files/2026/11/cv.pdf']+$base);
t('job cv not owned','feedJobApply',['post_id'=>'11','cv'=>'files/2026/11/other.pdf']+$base);
t('job cv traversal','feedJobApply',['post_id'=>'11','cv'=>'../../config.php']+$base);
$system['jobs_enabled']=0; t('job disabled','feedJobApply',['post_id'=>'11']+$base); $system['jobs_enabled']=1;
t('course ok','feedCourseApply',['post_id'=>'13']+$base);
$user->applied=[1]; t('course already applied','feedCourseApply',['post_id'=>'13']+$base); $user->applied=[];
t('course wrong type (job post)','feedCourseApply',['post_id'=>'11']+$base);
t('course demo','feedCourseApply',['post_id'=>'13']+$base,['user_demo'=>1]);
