#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
parallel=4 duration=10 timeout=30 samples=20 down=10485760 up=10485760
base=https://speed.cloudflare.com proxy= insecure=0 json=0
die(){ echo "$*" >&2; exit 1; }
size(){
  local s=${1^^} n unit mult
  [[ $s =~ ^([0-9]+)[[:space:]]*(B|KB|MB|GB|KIB|MIB|GIB)$ ]] || return 1
  n=${BASH_REMATCH[1]}; unit=${BASH_REMATCH[2]}
  case $unit in B) mult=1;; KB) mult=1000;; MB) mult=1000000;; GB) mult=1000000000;; KIB) mult=1024;; MIB) mult=1048576;; GIB) mult=1073741824;; esac
  [[ ${#n} -le 9 ]] || return 1
  n=$((10#$n*mult)); ((n>0 && n<=2147483647)) || return 1
  echo "$n"
}
while (($#)); do
  case $1 in
    --help|-h) echo "cfspeed.sh --parallel N --duration SECONDS --download-size SIZE --upload-size SIZE --latency-samples N --http-timeout SECONDS --base-url URL --proxy URL --json"; exit 0;;
    --json|-j) json=1; shift; continue;;
    --insecure|-k) insecure=1; shift; continue;;
  esac
  (($#>=2)) || die "Missing option value"
  case $1 in
    --parallel|-p) parallel=$2;; --duration|-d) duration=$2;; --http-timeout) timeout=$2;; --latency-samples) samples=$2;;
    --download-size) down=$(size "$2") || die "Invalid download size";;
    --upload-size) up=$(size "$2") || die "Invalid upload size";;
    --base-url) base=$2;; --proxy) [[ -n $2 ]] || die "Invalid proxy"; proxy=$2;; *) die "Unknown option";;
  esac
  shift 2
done
[[ $parallel =~ ^[0-9]{1,3}$ && $samples =~ ^[1-9][0-9]{0,3}$ ]] || die "Invalid worker/sample count"
parallel=$((10#$parallel)); ((parallel>=1)) || parallel=1; ((parallel<=64)) || parallel=64
for v in "$duration" "$timeout"; do
  [[ $v =~ ^[0-9]+([.][0-9]+)?$ ]] && awk -v n="$v" 'BEGIN{exit !(n>0 && n<=86400)}' || die "Invalid duration/timeout"
done
[[ $base =~ ^https?://[^/@?#[:space:]]+(/[^?#[:space:]]*)?$ ]] || die "Invalid base URL"
base=${base%/}
for cmd in curl jq awk sort date head mktemp; do command -v "$cmd" >/dev/null || die "Missing $cmd"; done
curlargs=(-q --globoff --silent --fail --proto '=http,https' --user-agent cfspeed/1.0 --header 'Accept-Encoding: identity' --noproxy '' --proxy '')
if [[ -n $proxy ]]; then
  [[ $proxy =~ ^(https?|socks5h?)://[^/[:space:]]+$ ]] || die "Invalid proxy"
  curlargs+=(--proxy "$proxy")
fi
((insecure==0)) || curlargs+=(--insecure)
tmp=$(mktemp -d); pids=()
cleanup(){ local p; for p in "${pids[@]}"; do kill "$p" 2>/dev/null || :; done; wait 2>/dev/null || :; rm -rf -- "$tmp"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
now(){ date +%s.%N; }
remaining(){ awk -v d="$1" -v n="$(now)" -v t="$timeout" 'BEGIN{r=d-n;if(r<0.002)exit 1;printf "%.6f",r<t?r:t}'; }
median(){ sort -n | awk '{a[NR]=$1} END{if(NR)print (a[int((NR+1)/2)]+a[int(NR/2)+1])/2;else print 0}'; }
probe(){ curl "${curlargs[@]}" --max-time "$1" -I -o /dev/null -w '%{http_code} %{time_total}' "$base/__down?bytes=0" | awk '$1>=200&&$1<300 {print $2*1000;ok=1} END{exit !ok}'; }
timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
trace=$(curl "${curlargs[@]}" --max-time "$timeout" --max-filesize 65536 "$base/cdn-cgi/trace" || :)
colo=$(awk -F= '$1=="colo"{print $2;exit}' <<<"$trace"); server=$(awk -F= '$1=="loc"{print $2;exit}' <<<"$trace"); server=${server:-unknown}
for ((i=0;i<samples;i++)); do probe "$timeout" >>"$tmp/idle" || :; done
[[ -s $tmp/idle ]] || die "All latency probes failed"
latency=$(median <"$tmp/idle")
jitter=$(awk -v m="$latency" '{v=$1-m;print v<0?-v:v}' "$tmp/idle" | median)
head -c "$up" /dev/urandom >"$tmp/payload"
worker(){
  local mode=$1 deadline=$2 index=$3 r out code count total=0 fail=0 seq=0
  while r=$(remaining "$deadline"); do
    seq=$((seq+1))
    local id="$BASHPID-$index-$seq-$(now)"
    if [[ $mode == down ]]; then
      out=$(curl "${curlargs[@]}" --max-time "$r" -o /dev/null -w '%{http_code} %{size_download}' "$base/__down?bytes=$down&nocache=$id") || out=
    else
      out=$(curl "${curlargs[@]}" --max-time "$r" -o /dev/null -w '%{http_code} %{size_upload}' --header 'Content-Type: application/octet-stream' --data-binary "@$tmp/payload" "$base/__up?nocache=$id") || out=
    fi
    read -r code count <<<"$out" || :
    if [[ $code =~ ^2[0-9][0-9]$ && $count =~ ^[0-9]+$ ]]; then
      total=$((total+count))
    else
      if remaining "$deadline" >/dev/null; then fail=1; fi
      break
    fi
  done
  printf '%s %s\n' "$total" "$fail" >"$tmp/$mode.$index"
}
loaded(){
  local deadline=$1 r
  while r=$(remaining "$deadline"); do
    sleep 0.5
    r=$(remaining "$deadline") || break
    probe "$r" || :
  done
}
phase(){
  local mode=$1 start deadline p i elapsed result lp
  start=$(now); deadline=$(awk -v n="$start" -v d="$duration" 'BEGIN{printf "%.6f",n+d}')
  loaded "$deadline" >"$tmp/$mode.lat" & lp=$!; pids=("$lp")
  local workers=()
  for ((i=0;i<parallel;i++)); do worker "$mode" "$deadline" "$i" & workers+=("$!"); pids+=("$!"); done
  for p in "${workers[@]}"; do wait "$p" || return 1; done
  elapsed=$(awk -v s="$start" -v n="$(now)" 'BEGIN{printf "%.6f",n-s}')
  wait "$lp" || :; pids=()
  result=$(awk '{b+=$1;f+=$2}END{printf "%.0f %d",b,f}' "$tmp/$mode".[0-9]*)
  read -r bytes failures <<<"$result"
  ((bytes>0)) || die "Zero successful transfer bytes"
  mbps=$(awk -v b="$bytes" -v e="$elapsed" 'BEGIN{if(e<=0)exit 1;print b*8/e/1000000}')
  load=$(median <"$tmp/$mode.lat")
}
phase down; db=$bytes; dm=$mbps; dl=$load; df=$failures
phase up; ub=$bytes; um=$mbps; ul=$load; uf=$failures
if ((json)); then
  jq -n --arg colo "$colo" --arg server "$server" --arg timestamp "$timestamp" \
    --argjson download_mbps "$dm" --argjson upload_mbps "$um" --argjson latency_ms "$latency" --argjson jitter_ms "$jitter" \
    --argjson loaded_latency_ms "$dl" --argjson upload_loaded_latency_ms "$ul" --argjson download_bytes "$db" --argjson upload_bytes "$ub" \
    --argjson parallel_streams "$parallel" --argjson failed_streams "$((df+uf))" \
    '{$colo,$server,$timestamp,$download_mbps,$upload_mbps,$latency_ms,$jitter_ms,$loaded_latency_ms,$upload_loaded_latency_ms,$download_bytes,$upload_bytes,$parallel_streams,$failed_streams}'
else
  printf 'Download: %s Mbps\nUpload: %s Mbps\nLatency: %s ms\nJitter: %s ms\nLoaded: %s / %s ms\nColo: %s\nBytes: %s / %s\nFailed workers: %s\n' "$dm" "$um" "$latency" "$jitter" "$dl" "$ul" "$colo" "$db" "$ub" "$((df+uf))"
fi
