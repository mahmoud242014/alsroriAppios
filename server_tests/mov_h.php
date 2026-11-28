<?php
class NoDataException extends Exception {} class BadRequestException extends Exception {} class AuthorizationException extends Exception {}
function __($s){return $s;} function get_picture($p,$t){return $p?"https://h/u/$p":"https://h/blank_$t.png";}
function secure($v,$t='',$q=true){$v=htmlentities((string)$v,ENT_QUOTES,'utf-8');$v=addslashes($v); if($t=='search')return "'%$v%'"; return $t=='int'?(int)$v:"'$v'";}
function licence_has_entitlement($n){return true;} define('ABSPATH','/t/abs/');
$GLOBALS['OUT']=null; function apiResponse($res,$d){$GLOBALS['OUT']=$d;}
$GLOBALS['SQL']=[];
class R{public $num_rows;public $rows;function __construct($r){$this->rows=$r;$this->num_rows=count($r);} function fetch_assoc(){return array_shift($this->rows);}}
class DB{function query($q){$GLOBALS['SQL'][]=$q;
 if(preg_match('/FROM movies WHERE movie_id = (\d+)/',$q,$m)){ $id=(int)$m[1]; $all=[1=>['movie_id'=>1,'title'=>'Free &amp; Fun','description'=>'<b>d</b>','poster'=>'photos/2026/01/p.jpg','genres'=>'1,2','is_paid'=>0,'price'=>0,'available_for'=>0,'views'=>5,'release_year'=>'2020','duration'=>'90','stars'=>'A,B','imdb_url'=>'','source_type'=>'uploaded','source'=>'videos/2026/01/m.mp4'],2=>['movie_id'=>2,'title'=>'Paid','description'=>'','poster'=>'','genres'=>'1','is_paid'=>1,'price'=>5,'available_for'=>7,'views'=>1,'release_year'=>'2021','duration'=>'100','stars'=>'','imdb_url'=>'','source_type'=>'youtube','source'=>'https://youtu.be/abc']]; return new R(isset($all[$id])?[$all[$id]]:[]);}
 if(strpos($q,'movies_payments')!==false){ return new R([['count'=>(strpos($q,'user_id = 7')!==false)?1:0]]);}
 if(strpos($q,'FROM movies')!==false){return new R([['movie_id'=>1,'title'=>'A','poster'=>'','genres'=>'1','is_paid'=>0,'release_year'=>'2020'],['movie_id'=>2,'title'=>'B','poster'=>'','genres'=>'','is_paid'=>1,'release_year'=>'']]);}
 if(preg_match('/FROM games WHERE game_id = (\d+)/',$q,$m)){return new R($m[1]==1?[['game_id'=>1,'title'=>'G','description'=>'x','thumbnail'=>'','source'=>'https://g.example/play','genres'=>'3']]:[]);}
 if(strpos($q,'FROM games')!==false||strpos($q,'games.*')!==false){return new R([['game_id'=>1,'title'=>'G','thumbnail'=>'','genres'=>'3']]);}
 return new R([]);}}
$db=new DB;
require getenv('CTRL');
class U{public $_data; function get_movie_genres($i){return [['genre_id'=>1,'genre_name'=>'Drama']];} function get_game_genres($i){return [['genre_id'=>3,'genre_name'=>'Arcade']];} function get_movies_genres(){return [['genre_id'=>1,'genre_name'=>'Drama']];} function get_games_genres(){return [['genre_id'=>3,'genre_name'=>'Arcade']];}}
$user=new U;
function t($label,$fn,$sys,$ud,$q){global $user,$system;$system=$sys+['system_uploads'=>'https://h/u'];$user->_data=$ud+['user_id'=>1,'user_group'=>3];$GLOBALS['OUT']=null;$GLOBALS['SQL']=[];
 try{$fn((object)['query'=>$q],null);$o=$GLOBALS['OUT']['data'];echo "$label => ",json_encode($o,JSON_UNESCAPED_SLASHES),"\n";}catch(Exception $e){echo "$label => ",get_class($e),': ',$e->getMessage(),"\n";}
 foreach($GLOBALS['SQL'] as $s) if(strpos($s,'UPDATE')!==false||strpos($s,'INSERT')!==false||strpos($s,'DELETE')!==false) echo "   !!! WRITE SQL: $s\n";}
$on=['movies_enabled'=>1,'games_enabled'=>1]; $ud=['can_watch_movies'=>1,'can_play_games'=>1];
t('movies disabled','feedMovies',['movies_enabled'=>0],$ud,[]);
t('movies list no permission (site lists anyway)','feedMovies',$on,['can_watch_movies'=>0],[]);t('movie page no permission','feedMovies',$on,['can_watch_movies'=>0],['movie_id'=>'1']);
t('movie list','feedMovies',$on,$ud,[]);
t('movie free detail','feedMovies',$on,$ud,['movie_id'=>'1']);
t('movie paid, not paid user','feedMovies',$on,$ud,['movie_id'=>'2']);
t('movie paid, paid user','feedMovies',$on,$ud+['user_id'=>7],['movie_id'=>'2']);
t('movie paid, admin','feedMovies',$on,$ud+['user_group'=>1],['movie_id'=>'2']);
t('movie missing','feedMovies',$on,$ud,['movie_id'=>'99']);
t("movie injection id",'feedMovies',$on,$ud,['movie_id'=>"1 OR 1=1"]);
t("search injection",'feedMovies',$on,$ud,['q'=>"x' OR '1'='1"]); echo "   sql: ",end($GLOBALS['SQL']),"\n";
t('genre injection','feedMovies',$on,$ud,['genre_id'=>'1;DROP TABLE movies']); echo "   sql: ",$GLOBALS['SQL'][0],"\n";
t('games list','feedGames',$on+['games_results'=>9],$ud,[]);
t('games detail','feedGames',$on,$ud,['game_id'=>'1']);
t('games played list','feedGames',$on,$ud,['played'=>'1']); echo "   sql: ",$GLOBALS['SQL'][0],"\n";
t('games disabled','feedGames',['games_enabled'=>0],$ud,[]);
t('games missing','feedGames',$on,$ud,['game_id'=>'5']);
