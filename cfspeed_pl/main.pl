use strict;
use warnings;
use Time::HiRes qw(clock_gettime CLOCK_MONOTONIC sleep);
use JSON::PP;
use File::Temp qw(tempdir);
use POSIX qw(strftime _exit);
use List::Util qw(min max sum);
use Scalar::Util qw(looks_like_number);
use IO::Handle;

sub now { clock_gettime(CLOCK_MONOTONIC) }
sub bad { die "Invalid options or HTTP failure\n" }
sub median { my @a=sort {$a<=>$b} @_;return 0 unless @a;return ($a[int(($#a)/2)]+$a[int(@a/2)])/2 }
sub random_bytes {
 my($n)=@_;open my $f,'<:raw','/dev/urandom' or bad();my $b='';
 while(length($b)<$n){my $r=read($f,my $chunk,$n-length($b));defined($r)&&$r>0 or bad();$b.=$chunk}
 close $f;return $b
}
sub nonce { unpack('H*',random_bytes(12)) }
sub number { my($s)=@_;$s=~/\A(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?\z/ or bad();0+$s }
sub size_arg {
 my($s)=@_;my($n,$u)=$s=~/\A(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)\z/i;
 defined $n or bad();my %f=(B=>1,KB=>1000,MB=>1000000,GB=>1000000000,KIB=>1024,MIB=>1048576,GIB=>1073741824);
 my $v=$n*$f{uc $u};$v>0&&$v<=2147483647 or bad();return $v
}
sub options {
 my %o=(parallel=>4,samples=>20,down=>10485760,up=>10485760,duration=>10,timeout=>30,base=>'https://speed.cloudflare.com',json=>0);
 my @a=@_;
 while(@a){
  my $k=shift @a;if($k eq '--json'||$k eq '-j'){$o{json}=1;next}
  @a or bad();my $v=shift @a;
  if($k eq '--parallel'){$v=~/\A-?\d+\z/ or bad();$o{parallel}=max(1,min(64,$v))}
  elsif($k eq '--duration'){$o{duration}=number($v)}
  elsif($k eq '--http-timeout'){$o{timeout}=number($v)}
  elsif($k eq '--latency-samples'){$v=~/\A\d+\z/ or bad();$o{samples}=0+$v}
  elsif($k eq '--download-size'){$o{down}=size_arg($v)}
  elsif($k eq '--upload-size'){$o{up}=size_arg($v)}
  elsif($k eq '--base-url'){$o{base}=$v}
  else{bad()}
 }
 $o{duration}>0&&$o{duration}<=86400&&$o{timeout}>0&&$o{timeout}<=86400&&$o{samples}>=1&&$o{samples}<=10000 or bad();
 $o{base}=~m{\Ahttps?://[^/@?#\s]+} && $o{base}!~/[@?#\s]/ or bad();$o{base}=~s{/+\z}{};
 return \%o
}
sub request {
 my($o,$path,$mode,$t,$payload)=@_;$t>0 or bad();
 my @a=('/usr/bin/timeout','--kill-after=1s',sprintf('%.6fs',$t+0.25),'/usr/bin/curl','-q','--globoff','--silent','--fail','--proto','=http,https','--noproxy','*','--max-time',sprintf('%.6f',max(0.001,$t)),'--header','Accept-Encoding: identity');
 if($mode eq 'trace'){push @a,'--max-filesize','65536','--write-out',"\n%{http_code}"}
 else {
  push @a,'--output','/dev/null','--write-out','%{http_code} %{size_download} %{size_upload} %{time_total}';
  push @a,'--head' if $mode eq 'head';
  push @a,'--header','Content-Type: application/octet-stream','--data-binary','@'.$payload if $mode eq 'up';
 }
 push @a,$o->{base}.$path;
 open my $p,'-|',@a or bad();local $/;my $s=<$p>//'';close $p or bad();length($s)<=131072 or bad();return $s
}
sub transfer {
 my($o,$path,$mode,$t,$payload)=@_;
 my @v=split ' ',request($o,$path,$mode,$t,$payload);
 @v==4&&$v[0]=~/\A2\d\d\z/ or bad();my $b=$v[$mode eq 'up'?2:1];$b=~/\A\d+\z/ or bad();
 return (0+$b,number($v[3])*1000)
}
sub probe { my($o,$t)=@_;my(undef,$l)=transfer($o,'/__down?bytes=0','head',$t,'');return $l }
sub worker {
 my($o,$upload,$payload,$end)=@_;my $b=0;
 while($end-now()>0.002){
  my $n=nonce();my $path=$upload?"/__up?nocache=$n":"/__down?bytes=$o->{down}&nocache=$n";
  my $r=eval {my($x)=transfer($o,$path,$upload?'up':'down',min($o->{timeout},$end-now()),$payload);$x};
  return [$b,$end-now()>0.002?1:0] unless defined $r;$b+=$r;
 }
 return [$b,0]
}
sub loaded {
 my($o,$end)=@_;my @v;
 while($end-now()>0.5){sleep(0.5);my $r=$end-now();last if $r<=0;my $x=eval{probe($o,min($o->{timeout},$r))};push @v,$x if defined $x}
 return median(@v)
}
sub spawn {
 my($path,$f)=@_;my $pid=fork();defined $pid or bad();
 if(!$pid){
  eval{my $v=$f->();open my $out,'>:raw',$path or bad();print {$out} encode_json($v);close $out or bad();1} or _exit(1);
  _exit(0)
 }
 return [$pid,$path]
}
sub join_job {
 my($job)=@_;waitpid($job->[0],0)==$job->[0] && $?==0 or bad();
 open my $f,'<:raw',$job->[1] or bad();local $/;my $v=decode_json(<$f>);close $f;unlink $job->[1];return $v
}
sub phase {
 my($o,$up,$payload,$dir)=@_;my $start=now();my $end=$start+$o->{duration};
 my $p=spawn("$dir/probe",sub{loaded($o,$end)});my @w;
 for my $i(1..$o->{parallel}){push @w,spawn("$dir/worker$i",sub{worker($o,$up,$payload,$end)})}
 my @r=map {join_job($_)} @w;my $elapsed=now()-$start;my $l=join_job($p);
 my $b=sum(map {$_->[0]} @r);my $f=sum(map {$_->[1]} @r);$b>0 or bad();return ($b,$b*8/$elapsed/1e6,$l,$f)
}
sub run {
 my $o=options(@_);my $stamp=strftime('%Y-%m-%dT%H:%M:%SZ',gmtime());my($colo,$server)=('','unknown');
 my $trace=eval{request($o,'/cdn-cgi/trace','trace',$o->{timeout},'')};
 if(defined $trace&&$trace=~/\n2\d\d\s*\z/){$colo=$1 if $trace=~/^colo=([^\r\n]*)/m;$server=$1 if $trace=~/^loc=([^\r\n]*)/m}
 my @idle;for(1..$o->{samples}){my $v=eval{probe($o,$o->{timeout})};push @idle,$v if defined $v}
 @idle or bad();my $m=median(@idle);my $j=median(map {abs($_-$m)} @idle);
 my $dir=tempdir('cfspeed-pl-XXXXXXXX',TMPDIR=>1,CLEANUP=>1);my $payload="$dir/upload";
 open my $f,'>:raw',$payload or bad();my $n=$o->{up};while($n>0){my $k=min($n,65536);print {$f} random_bytes($k) or bad();$n-=$k}close $f or bad();
 my($db,$dm,$dl,$df)=phase($o,0,$payload,$dir);my($ub,$um,$ul,$uf)=phase($o,1,$payload,$dir);
 if($o->{json}){print encode_json({download_mbps=>$dm,upload_mbps=>$um,latency_ms=>$m,jitter_ms=>$j,loaded_latency_ms=>$dl,upload_loaded_latency_ms=>$ul,colo=>$colo,server=>$server,timestamp=>$stamp,download_bytes=>$db,upload_bytes=>$ub,parallel_streams=>$o->{parallel},failed_streams=>$df+$uf}),"\n"}
 else{printf "Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\n",$dm,$um,$m}
}
if(grep {$_ eq '--help'||$_ eq '-h'} @ARGV){print "cfspeed-perl --parallel N --duration SEC --base-url URL --json\n";exit 0}
eval{run(@ARGV);1} or do{print STDERR "Speed test failed (check options and connectivity; explicit proxy is unsupported)\n";exit 1};
