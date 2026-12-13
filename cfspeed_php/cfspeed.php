<?php
declare(strict_types=1);
function median(array $a): float {if(!$a)return 0;sort($a,SORT_NUMERIC);$n=count($a);return ($a[intdiv($n-1,2)]+$a[intdiv($n,2)])/2;}
function sizeArg(string $s):int{
 if(!preg_match('/^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$/i',trim($s),$m))throw new Exception('Invalid size');
 $f=['B'=>1,'KB'=>1000,'MB'=>1000000,'GB'=>1000000000,'KIB'=>1024,'MIB'=>1048576,'GIB'=>1073741824][strtoupper($m[2])];
 $n=(float)$m[1]*$f;if($n<=0||$n>2147483647)throw new Exception('Invalid size');return (int)$n;
}
function now():float{return hrtime(true)/1e9;}
final class SpeedClient {
 private array $o;private int $nonce=0;private string $id;
 public function __construct(array $o=[]){
  $this->o=$o+['parallel'=>4,'duration'=>10,'timeout'=>30,'samples'=>20,'down'=>10485760,'up'=>10485760,'base'=>'https://speed.cloudflare.com','proxy'=>'','insecure'=>false];
  $this->o['parallel']=max(1,min(64,$this->o['parallel']));
  foreach(['duration','timeout'] as $k)if(!is_finite((float)$this->o[$k])||$this->o[$k]<=0||$this->o[$k]>86400)throw new Exception('Invalid time');
  if($this->o['samples']<1||$this->o['samples']>10000||$this->o['down']<1||$this->o['up']<1)throw new Exception('Invalid options');
  $u=parse_url($this->o['base']);if(!$u||!in_array($u['scheme']??'',['http','https'],true)||empty($u['host'])||isset($u['user'])||isset($u['query'])||isset($u['fragment']))throw new Exception('Invalid base');
  $this->o['base']=rtrim($this->o['base'],'/');
  if($this->o['proxy']!==''){$p=parse_url($this->o['proxy']);if(!$p||!in_array($p['scheme']??'',['http','https','socks5','socks5h'],true)||empty($p['host']))throw new Exception('Invalid proxy');}
  $this->id=bin2hex(random_bytes(8));
 }
 private function handle(string $path,string $method,float $timeout,?string $payload=null,bool $collect=false):array{
  $c=curl_init($this->o['base'].$path);$state=(object)['bytes'=>0,'body'=>'','start'=>now()];
  curl_setopt_array($c,[CURLOPT_PROTOCOLS=>CURLPROTO_HTTP|CURLPROTO_HTTPS,CURLOPT_FOLLOWLOCATION=>false,CURLOPT_NOSIGNAL=>true,CURLOPT_TIMEOUT_MS=>max(1,(int)($timeout*1000)),CURLOPT_PROXY=>$this->o['proxy'],CURLOPT_NOPROXY=>'',CURLOPT_USERAGENT=>'cfspeed/1.0',CURLOPT_SSL_VERIFYPEER=>!$this->o['insecure'],CURLOPT_SSL_VERIFYHOST=>$this->o['insecure']?0:2,CURLOPT_HTTPHEADER=>['Accept-Encoding: identity','Expect:'],CURLOPT_WRITEFUNCTION=>function($ch,$chunk)use($state,$collect){$n=strlen($chunk);if($collect){if($state->bytes+$n>65536)return 0;$state->body.=$chunk;}$state->bytes+=$n;return $n;}]);
  if($method==='HEAD')curl_setopt($c,CURLOPT_NOBODY,true);
  if($payload!==null){curl_setopt($c,CURLOPT_POST,true);curl_setopt($c,CURLOPT_POSTFIELDS,$payload);}
  return [$c,$state];
 }
 private static function ok($c):bool{$status=curl_getinfo($c,CURLINFO_RESPONSE_CODE);return $status>=200&&$status<300;}
 private function request(string $path,string $method,bool $collect=false):object{
  [$c,$s]=$this->handle($path,$method,$this->o['timeout'],null,$collect);
  try{if(curl_exec($c)===false||!self::ok($c))throw new Exception('HTTP failure');return $s;}finally{curl_close($c);}
 }
 private function phase(bool $upload):array{
  $data=$upload?random_bytes($this->o['up']):null;
  $multi=curl_multi_init();$active=[];$bytes=0;$failed=0;$lat=[];$start=now();$deadline=$start+$this->o['duration'];$nextProbe=$start+.5;
  $launch=function(int $slot)use(&$active,$multi,$deadline,$data,$upload){
   $remain=$deadline-now();if($remain<.002)return;$nonce=$this->id.'-'.(++$this->nonce);
   $path=$slot<0?'/__down?bytes=0':($upload?'/__up?nocache='.$nonce:'/__down?bytes='.$this->o['down'].'&nocache='.$nonce);
   [$c,$s]=$this->handle($path,$slot<0?'HEAD':($upload?'POST':'GET'),min($remain,$this->o['timeout']),$slot<0?null:$data);
   if(curl_multi_add_handle($multi,$c)!==CURLM_OK)throw new Exception('curl multi failure');
   $active[spl_object_id($c)]=[$c,$s,$slot];
  };
  try{
   for($i=0;$i<$this->o['parallel'];$i++)$launch($i);
   while($active){
    if(curl_multi_exec($multi,$running)!==CURLM_OK)throw new Exception('curl multi failed');
    while($msg=curl_multi_info_read($multi)){
     $c=$msg['handle'];$key=spl_object_id($c);if(!isset($active[$key]))continue;
     [, $s,$slot]=$active[$key];$ok=$msg['result']===CURLE_OK&&self::ok($c);
     curl_multi_remove_handle($multi,$c);curl_close($c);unset($active[$key]);
     if($slot<0){if($ok)$lat[]=(now()-$s->start)*1000;}
     elseif($ok){$bytes+=$upload?strlen($data):$s->bytes;$launch($slot);}
     elseif(now()<$deadline-.002)$failed++;
    }
    if(now()>=$nextProbe&&now()<$deadline-.002&&array_filter($active,fn($v)=>$v[2]>=0)&&!array_filter($active,fn($v)=>$v[2]<0)){$launch(-1);$nextProbe=now()+.5;}
    if($active&&curl_multi_select($multi,.02)===-1)usleep(1000);
   }
  }finally{foreach($active as [$c]){curl_multi_remove_handle($multi,$c);curl_close($c);}curl_multi_close($multi);}
  $elapsed=now()-$start;if(!$bytes)throw new Exception('Zero successful transfer bytes');return [$bytes,$bytes*8/$elapsed/1e6,median($lat),$failed];
 }
 public function run():array{
  $ts=gmdate('Y-m-d\TH:i:s\Z');$colo='';$server='unknown';
  try{$r=$this->request('/cdn-cgi/trace','GET',true);foreach(preg_split('/\R/',$r->body) as $l){if(str_starts_with($l,'colo='))$colo=trim(substr($l,5));if(str_starts_with($l,'loc='))$server=trim(substr($l,4));}}catch(Throwable){}
  $idle=[];for($i=0;$i<$this->o['samples'];$i++){try{$t=now();$this->request('/__down?bytes=0','HEAD');$idle[]=(now()-$t)*1000;}catch(Throwable){}}
  if(!$idle)throw new Exception('All probes failed');$m=median($idle);$j=median(array_map(fn($v)=>abs($v-$m),$idle));
  [$db,$dm,$dl,$df]=$this->phase(false);[$ub,$um,$ul,$uf]=$this->phase(true);
  return ['download_mbps'=>$dm,'upload_mbps'=>$um,'latency_ms'=>$m,'jitter_ms'=>$j,'loaded_latency_ms'=>$dl,'upload_loaded_latency_ms'=>$ul,'colo'=>$colo,'server'=>$server,'timestamp'=>$ts,'download_bytes'=>$db,'upload_bytes'=>$ub,'parallel_streams'=>$this->o['parallel'],'failed_streams'=>$df+$uf];
 }
}
if(PHP_SAPI==='cli'&&realpath($_SERVER['SCRIPT_FILENAME'])===__FILE__){
 try{$o=[];$json=false;for($i=1;$i<$argc;$i++){
  $a=$argv[$i];if(in_array($a,['--help','-h'])){echo "cfspeed.php --parallel N --duration SEC --base-url URL --json\n";exit(0);}
  if(in_array($a,['--json','-j'])){$json=true;continue;}if(in_array($a,['--insecure','-k'])){$o['insecure']=true;continue;}
  if(++$i===$argc)throw new Exception('Missing option');$v=$argv[$i];
  switch($a){case '--parallel':case '-p':case '--latency-samples':if(!preg_match('/^\d+$/',$v))throw new Exception('Invalid integer');$o[$a==='--latency-samples'?'samples':'parallel']=(int)$v;break;
  case '--duration':case '-d':case '--http-timeout':if(!is_numeric($v))throw new Exception('Invalid time');$o[$a==='--http-timeout'?'timeout':'duration']=(float)$v;break;
  case '--download-size':case '--upload-size':$o[$a==='--download-size'?'down':'up']=sizeArg($v);break;
  case '--base-url':$o['base']=$v;break;case '--proxy':if($v==='')throw new Exception('Invalid proxy');$o['proxy']=$v;break;default:throw new Exception('Unknown option');}
 }$r=(new SpeedClient($o))->run();if($json)echo json_encode($r,JSON_THROW_ON_ERROR|JSON_PRETTY_PRINT).PHP_EOL;else printf("Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\nJitter: %.2f ms\nColo: %s\n",$r['download_mbps'],$r['upload_mbps'],$r['latency_ms'],$r['jitter_ms'],$r['colo']);
 }catch(Throwable){fwrite(STDERR,"Speed test failed (check options, proxy and connectivity)\n");exit(1);}
}
