program cfspeed;
{$mode objfpc}{$H+}
uses SysUtils, Classes, Math, Process, BaseUnix, fpjson, DateUtils;
type
 TOptions = record
  Parallel,Samples,Down,Up: Integer;
  Duration,Timeout: Double;
  Base,WorkDir: string;
  Json: Boolean;
 end;
 TJob = class
  P: TProcess;
  Stats,Body,Mode: string;
  Deadline: Double;
  destructor Destroy; override;
 end;
 TReply = record Bytes:Int64; Lat:Double; Trace:string; end;
 TPhase = record Bytes:Int64; Mbps,Loaded:Double; Failed:Integer; end;
 TDoubles = array of Double;
var O:TOptions; FS:TFormatSettings; Sequence:QWord=0;
procedure Bad; begin raise Exception.Create('Invalid options or HTTP failure');end;
function ClockNow:Double;begin Result:=GetTickCount64/1000.0;end;
function Num(const S:string):Double;
begin if not TryStrToFloat(S,Result,FS) then Bad;if IsNan(Result) or IsInfinite(Result) then Bad;end;
function SizeArg(const S:string):Integer;
var I:Integer; N,F:Int64; U:string;
begin
 I:=1;while (I<=Length(S)) and (S[I] in ['0'..'9']) do Inc(I);
 N:=StrToInt64(Copy(S,1,I-1));U:=UpperCase(Trim(Copy(S,I,MaxInt)));
 case U of
 'B':F:=1;'KB':F:=1000;'MB':F:=1000000;'GB':F:=1000000000;
 'KIB':F:=1024;'MIB':F:=1048576;'GIB':F:=1073741824;else begin F:=0;Bad;end;end;
 if (N<=0) or (N>High(Integer) div F) then Bad;Result:=N*F;
end;
function Median(A:TDoubles):Double;
var I,J:Integer;X:Double;
begin
 if Length(A)=0 then Exit(0);A:=Copy(A);
 for I:=1 to High(A) do begin X:=A[I];J:=I-1;while (J>=0) and (A[J]>X) do begin A[J+1]:=A[J];Dec(J);end;A[J+1]:=X;end;
 Result:=(A[(Length(A)-1) div 2]+A[Length(A) div 2])/2;
end;
procedure AddSample(var A:TDoubles;X:Double);
begin SetLength(A,Length(A)+1);A[High(A)]:=X;end;
function ReadFileText(const Path:string):string;
var S:TFileStream;
begin S:=TFileStream.Create(Path,fmOpenRead);try if S.Size>131072 then Bad;SetLength(Result,S.Size);if S.Size>0 then S.ReadBuffer(Result[1],S.Size);finally S.Free;end;end;
destructor TJob.Destroy;
begin
 if Assigned(P) then begin
  if P.Running then begin fpKill(P.ProcessID,SIGKILL);P.WaitOnExit;end;
  P.Free;
 end;
 if Stats<>'' then DeleteFile(Stats);
 if Body<>'' then DeleteFile(Body);
 inherited Destroy;
end;
function StartJob(const Path,Mode,Payload:string;T:Double):TJob;
var Prefix:string;P:TProcess;
 procedure Arg(const V:string);begin P.Parameters.Add(V);end;
begin
 if T<=0 then Bad;
 Result:=TJob.Create;
 try
  Inc(Sequence);Prefix:=O.WorkDir+'/r'+IntToStr(Sequence);
  Result.Stats:=Prefix+'.stats';Result.Body:=Prefix+'.body';Result.Mode:=Mode;Result.Deadline:=ClockNow+T+0.25;
  P:=TProcess.Create(nil);Result.P:=P;P.Executable:='/bin/sh';
  Arg('-c');Arg('output=$1; shift; exec /usr/bin/curl "$@" > "$output"');Arg('cfspeed-curl');Arg(Result.Stats);
  Arg('-q');Arg('--globoff');Arg('--silent');Arg('--fail');Arg('--proto');Arg('=http,https');Arg('--noproxy');Arg('*');
  Arg('--max-time');Arg(FloatToStr(Max(T,0.001),FS));Arg('--header');Arg('Accept-Encoding: identity');
  Arg('--write-out');Arg('%{http_code} %{size_download} %{size_upload} %{time_total}');
  if Mode='trace' then begin Arg('--max-filesize');Arg('65536');Arg('--output');Arg(Result.Body);end
  else begin
   Arg('--output');Arg('/dev/null');
   if Mode='head' then Arg('--head');
   if Mode='up' then begin Arg('--header');Arg('Content-Type: application/octet-stream');Arg('--data-binary');Arg('@'+Payload);end;
  end;
  Arg(O.Base+Path);P.Execute;
 except Result.Free;raise;end;
end;
function Poll(J:TJob):Integer;
begin
 if not J.P.Running then Exit(J.P.ExitStatus);
 if ClockNow>=J.Deadline then begin fpKill(J.P.ProcessID,SIGKILL);J.P.WaitOnExit;Exit(124);end;
 Result:=-1;
end;
function Collect(J:TJob;Code:Integer):TReply;
var A:TStringList;C:Integer;
begin
 Result.Bytes:=0;Result.Lat:=0;Result.Trace:='';
 if Code<>0 then Bad;A:=TStringList.Create;
 try
  A.Delimiter:=' ';A.StrictDelimiter:=True;A.DelimitedText:=Trim(ReadFileText(J.Stats));
  if A.Count<>4 then Bad;C:=StrToInt(A[0]);if (C<200) or (C>=300) then Bad;
  if J.Mode='up' then Result.Bytes:=StrToInt64(A[2]) else Result.Bytes:=StrToInt64(A[1]);
  Result.Lat:=Num(A[3])*1000;
  if J.Mode='trace' then Result.Trace:=ReadFileText(J.Body);
 finally A.Free;end;
end;
function Request(const Path,Mode:string;T:Double):TReply;
var J:TJob;C:Integer;
begin J:=StartJob(Path,Mode,'',T);try repeat C:=Poll(J);if C=-1 then Sleep(1);until C<>-1;Result:=Collect(J,C);finally J.Free;end;end;
function Probe(T:Double):Double;var R:TReply;begin R:=Request('/__down?bytes=0','head',T);Result:=R.Lat;end;
function Phase(Upload:Boolean;const Payload:string):TPhase;
var Slots:array[0..63] of TJob;Stopped:array[0..63] of Boolean;
 P:TJob;V:TDoubles;Start,Deadline,NextProbe,Elapsed:Double;I,C,Active:Integer;R:TReply;Path,Mode:string;
begin
 FillChar(Slots,SizeOf(Slots),0);FillChar(Stopped,SizeOf(Stopped),0);P:=nil;V:=nil;
 Result.Bytes:=0;Result.Failed:=0;Start:=ClockNow;Deadline:=Start+O.Duration;NextProbe:=Start+0.5;
 try
  repeat
   Active:=0;
   for I:=0 to O.Parallel-1 do begin
    if Assigned(Slots[I]) then begin
     C:=Poll(Slots[I]);if C<>-1 then begin
      try R:=Collect(Slots[I],C);Inc(Result.Bytes,R.Bytes);
      except Stopped[I]:=True;if Deadline-ClockNow>0.002 then Inc(Result.Failed);end;
      FreeAndNil(Slots[I]);
     end;
    end;
    if not Assigned(Slots[I]) and not Stopped[I] and (Deadline-ClockNow>0.002) then begin
     Path:=IntToStr(fpGetPid)+'-'+IntToStr(Sequence+1);
     if Upload then begin Mode:='up';Path:='/__up?nocache='+Path;end
     else begin Mode:='down';Path:='/__down?bytes='+IntToStr(O.Down)+'&nocache='+Path;end;
     try Slots[I]:=StartJob(Path,Mode,Payload,Min(O.Timeout,Deadline-ClockNow));
     except Stopped[I]:=True;if Deadline-ClockNow>0.002 then Inc(Result.Failed);end;
    end;
    if Assigned(Slots[I]) then Inc(Active);
   end;
   if Active=0 then Break;
   if Assigned(P) then begin C:=Poll(P);if C<>-1 then begin try R:=Collect(P,C);AddSample(V,R.Lat);except end;FreeAndNil(P);end;end;
   if not Assigned(P) and (ClockNow>=NextProbe) and (Deadline-ClockNow>0.002) then begin
    NextProbe:=ClockNow+0.5;try P:=StartJob('/__down?bytes=0','head','',Min(O.Timeout,Deadline-ClockNow));except end;
   end;
   Sleep(1);
  until False;
  Elapsed:=ClockNow-Start;if Result.Bytes<=0 then raise Exception.Create('Transfer phase returned no successful bytes');
  Result.Mbps:=Result.Bytes*8.0/Elapsed/1e6;Result.Loaded:=Median(V);
 finally
  for I:=0 to O.Parallel-1 do Slots[I].Free;
  P.Free;
 end;
end;
procedure FillPayload(const Path:string);
var Src,Dst:TFileStream;B:array[0..65535] of Byte;N,K:Integer;
begin
 Src:=TFileStream.Create('/dev/urandom',fmOpenRead);try Dst:=TFileStream.Create(Path,fmCreate);try
 N:=O.Up;while N>0 do begin K:=Min(N,SizeOf(B));Src.ReadBuffer(B,K);Dst.WriteBuffer(B,K);Dec(N,K);end;
 finally Dst.Free;end;finally Src.Free;end;
end;
procedure Main;
var I:Integer;K,V,Colo,Server,Stamp,Payload,Temp:string;Idle:TDoubles;R:TReply;D,U:TPhase;M,J:Double;Lines:TStringList;Obj:TJSONObject;
begin
 O.Parallel:=4;O.Samples:=20;O.Down:=10485760;O.Up:=10485760;O.Duration:=10;O.Timeout:=30;O.Base:='https://speed.cloudflare.com';
 I:=1;while I<=ParamCount do begin
  K:=ParamStr(I);Inc(I);if (K='--help') or (K='-h') then begin Writeln('cfspeed-pascal --parallel N --duration SEC --base-url URL --json');Exit;end;
  if (K='--json') or (K='-j') then begin O.Json:=True;Continue;end;
  if I>ParamCount then Bad;V:=ParamStr(I);Inc(I);
  case K of
   '--parallel','-p':O.Parallel:=Max(1,Min(64,StrToInt(V)));
   '--duration','-d':O.Duration:=Num(V);
   '--http-timeout':O.Timeout:=Num(V);
   '--latency-samples':O.Samples:=StrToInt(V);
   '--download-size':O.Down:=SizeArg(V);
   '--upload-size':O.Up:=SizeArg(V);
   '--base-url':O.Base:=V;else Bad;
  end;
 end;
 if (O.Duration<=0) or (O.Duration>86400) or (O.Timeout<=0) or (O.Timeout>86400) or (O.Samples<1) or (O.Samples>10000) then Bad;
 if (Pos('http://',O.Base)<>1) and (Pos('https://',O.Base)<>1) then Bad;
 for I:=1 to Length(O.Base) do if O.Base[I] in [#0..#32,'@','?','#'] then Bad;
 while (Length(O.Base)>0) and (O.Base[Length(O.Base)]='/') do Delete(O.Base,Length(O.Base),1);
 Temp:='/tmp/cfspeed-pascal-'+IntToStr(fpGetPid)+'-'+IntToStr(GetTickCount64);if fpMkdir(PChar(Temp),&700)<>0 then raise Exception.Create('Private temporary directory creation failed');O.WorkDir:=Temp;
 Payload:=O.WorkDir+'/upload';try
 Stamp:=FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"',LocalTimeToUniversal(Now));
 Colo:='';Server:='unknown';
 try R:=Request('/cdn-cgi/trace','trace',O.Timeout);Lines:=TStringList.Create;try Lines.Text:=R.Trace;for I:=0 to Lines.Count-1 do begin V:=Lines[I];if Pos('colo=',V)=1 then Colo:=Trim(Copy(V,6,MaxInt));if Pos('loc=',V)=1 then Server:=Trim(Copy(V,5,MaxInt));end;finally Lines.Free;end;except end;
 Idle:=nil;for I:=1 to O.Samples do try AddSample(Idle,Probe(O.Timeout));except end;
 if Length(Idle)=0 then raise Exception.Create('All idle latency requests failed');M:=Median(Idle);for I:=0 to High(Idle) do Idle[I]:=Abs(Idle[I]-M);J:=Median(Idle);
 FillPayload(Payload);D:=Phase(False,Payload);U:=Phase(True,Payload);
 if O.Json then begin Obj:=TJSONObject.Create;try
 Obj.Add('download_mbps',D.Mbps);Obj.Add('upload_mbps',U.Mbps);Obj.Add('latency_ms',M);Obj.Add('jitter_ms',J);Obj.Add('loaded_latency_ms',D.Loaded);Obj.Add('upload_loaded_latency_ms',U.Loaded);Obj.Add('colo',Colo);Obj.Add('server',Server);Obj.Add('timestamp',Stamp);Obj.Add('download_bytes',D.Bytes);Obj.Add('upload_bytes',U.Bytes);Obj.Add('parallel_streams',O.Parallel);Obj.Add('failed_streams',D.Failed+U.Failed);Writeln(Obj.AsJSON);finally Obj.Free;end;end
 else Writeln('Download: ',D.Mbps:0:2,' Mbps',LineEnding,'Upload: ',U.Mbps:0:2,' Mbps',LineEnding,'Latency: ',M:0:2,' ms');
 finally DeleteFile(Payload);RemoveDir(O.WorkDir);end;
end;
begin FS:=DefaultFormatSettings;FS.DecimalSeparator:='.';try Main;except on E:Exception do begin Writeln(StdErr,'Speed test failed (check options and connectivity; explicit proxy is unsupported): ',E.ClassName);if (E.Message='All idle latency requests failed') or (E.Message='Transfer phase returned no successful bytes') or (E.Message='Private temporary directory creation failed') then Writeln(StdErr,E.Message);Halt(1);end;end;end.
