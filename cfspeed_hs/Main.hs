{-# LANGUAGE OverloadedStrings #-}
import Control.Concurrent
import Control.Exception
import Control.Monad hiding (join)
import Data.Aeson (object, (.=), encode)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as L
import Data.Char (isDigit, toUpper, isSpace)
import Data.List (sort, isPrefixOf, dropWhileEnd)
import Data.Time
import GHC.Clock (getMonotonicTimeNSec)
import Numeric (showHex)
import System.Directory (removeFile)
import System.Environment (getArgs)
import System.Exit
import System.IO
import System.Process
import Text.Printf
import Text.Read (readMaybe)

data Opt = Opt { parallel :: Int, samples :: Int, down :: Int, up :: Int, duration :: Double, timeout :: Double, base :: String, outputJson :: Bool }
defaults :: Opt
defaults = Opt 4 20 10485760 10485760 10 30 "https://speed.cloudflare.com" False
bad :: IO a
bad = ioError (userError "Invalid options or HTTP failure")
number :: Read a => String -> IO a
number s = maybe bad pure (readMaybe s)
sizeArg :: String -> IO Int
sizeArg s = do
 let (n,u) = span isDigit s
 v <- number n :: IO Integer
 f <- maybe bad pure (lookup (map toUpper (filter (not . isSpace) u)) [("B",1),("KB",1000),("MB",1000000),("GB",1000000000),("KIB",1024),("MIB",1048576),("GIB",1073741824)])
 if v>0 && v*f<=2147483647 then pure (fromIntegral (v*f)) else bad
parse :: Opt -> [String] -> IO Opt
parse o [] = pure o
parse o ("--json":xs) = parse (o{outputJson=True}) xs
parse o ("-j":xs) = parse (o{outputJson=True}) xs
parse o (k:v:xs) = do
 n <- case k of
  "--parallel" -> (\x->o{parallel=max 1 (min 64 x)}) <$> number v
  "--duration" -> (\x->o{duration=x}) <$> number v
  "--http-timeout" -> (\x->o{timeout=x}) <$> number v
  "--latency-samples" -> (\x->o{samples=x}) <$> number v
  "--download-size" -> (\x->o{down=x}) <$> sizeArg v
  "--upload-size" -> (\x->o{up=x}) <$> sizeArg v
  "--base-url" -> pure (o{base=v})
  _ -> bad
 parse n xs
parse _ _ = bad
now :: IO Double
now = (/1e9) . fromIntegral <$> getMonotonicTimeNSec
median :: [Double] -> Double
median []=0
median v=let s=sort v;n=length s in (s!!(div (n-1) 2)+s!!(div n 2))/2
attempt :: IO a -> IO (Maybe a)
attempt a = catch (Just <$> a) handler where
 handler :: IOException -> IO (Maybe a)
 handler _ = pure Nothing
randomBytes :: Int -> IO B.ByteString
randomBytes n=withBinaryFile "/dev/urandom" ReadMode $ \h -> do
 b<-B.hGet h n
 if B.length b==n then pure b else bad
nonce :: IO String
nonce=concatMap (\b->let s=showHex b "" in if length s==1 then '0':s else s) . B.unpack <$> randomBytes 12
request :: Opt -> String -> String -> Double -> FilePath -> IO String
request o path mode t payload = do
 when (t<=0) bad
 let common=["-q","--silent","--fail","--proto","=http,https","--noproxy","*","--proxy","","--max-time",printf "%.6f" (max 0.001 t),"--header","Accept-Encoding: identity"]
 let extra=if mode=="trace" then ["--max-filesize","65536","--write-out","\n%{http_code}"] else ["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"]++(if mode=="head" then ["--head"] else if mode=="up" then ["--header","Content-Type: application/octet-stream","--data-binary","@"++payload] else [])
 (code,out,_)<-readProcessWithExitCode "timeout" (["--kill-after=1s",printf "%.6fs" (t+0.25),"curl"]++common++extra++[base o++path]) ""
 if code==ExitSuccess then pure out else bad
transfer :: Opt -> String -> String -> Double -> FilePath -> IO (Integer,Double)
transfer o path mode t payload=do
 s<-words <$> request o path mode t payload
 case s of
  [c,d,u,l]->do
   status<-number c :: IO Int
   unless (status>=200&&status<300) bad
   b<-number (if mode=="up" then u else d)
   ms<-(*1000) <$> number l
   pure (b,ms)
  _->bad
probe :: Opt -> Double -> IO Double
probe o t=snd <$> transfer o "/__down?bytes=0" "head" t ""
spawn :: IO a -> IO (MVar (Either SomeException a))
spawn action=do
 m<-newEmptyMVar
 _<-forkFinally action (putMVar m)
 pure m
join :: MVar (Either SomeException a) -> IO a
join m=takeMVar m >>= either throwIO pure
phase :: Opt -> Bool -> FilePath -> IO (Integer,Double,Double,Int)
phase o upload payload=do
 start<-now
 let end=start+duration o
 let remaining=(-) end <$> now
 let worker b f=do
      r<-remaining
      if r<=0.002 then pure (b,f) else do
       n<-nonce
       let path=if upload then "/__up?nocache="++n else "/__down?bytes="++show (down o)++"&nocache="++n
       res<-attempt (transfer o path (if upload then "up" else "down") (min r (timeout o)) payload)
       case res of
        Just (bytes,_)->worker (b+bytes) f
        Nothing->do x<-remaining;pure (b,if x>0.002 then 1 else 0)
 let loaded xs=do
      r<-remaining
      if r<=0.5 then pure (median xs) else do
       threadDelay 500000
       x<-remaining
       if x<=0 then pure (median xs) else do
        v<-attempt (probe o (min x (timeout o)))
        loaded (maybe xs (:xs) v)
 p<-spawn (loaded [])
 w<-replicateM (parallel o) (spawn (worker 0 0))
 results<-mapM join w
 elapsed<-subtract start <$> now
 l<-join p
 let b=sum (map fst results); f=sum (map snd results)
 when (b<=0) bad
 pure (b,fromIntegral b*8/elapsed/1e6,l,f)
traceInfo :: Opt -> IO (String,String)
traceInfo o=do
 x<-attempt (request o "/cdn-cgi/trace" "trace" (timeout o) "")
 let ls=maybe [] lines x
 let field k fallback=case filter (isPrefixOf k) ls of (v:_)->dropWhileEnd isSpace (drop (length k) v);_->fallback
 if not (null ls) && take 1 (last ls)=="2" then pure (field "colo=" "" ,field "loc=" "unknown") else pure ("","unknown")
run :: [String] -> IO ()
run args=do
 raw<-parse defaults args
 let o=raw{base=dropWhileEnd (=='/') (base raw)}
 unless (duration o>0&&duration o<=86400&&timeout o>0&&timeout o<=86400&&samples o>=1&&samples o<=10000&&any (\p->isPrefixOf p (base o)) ["http://","https://"]&&not (any (\c->isSpace c||elem c ("@?#"::String)) (base o))) bad
 stamp<-formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" <$> getCurrentTime
 (colo,server)<-traceInfo o
 idle<-fmap (foldr (\v xs -> maybe xs (:xs) v) []) (replicateM (samples o) (attempt (probe o (timeout o))))
 when (null idle) bad
 let m=median idle;j=median (map (abs . subtract m) idle)
 bracket (openBinaryTempFile "/tmp" "cfspeed-hs") (\(p,h)->finally (hClose h) (removeFile p)) $ \(p,h)->do
  let fill n=when (n>0) $ do
       let k=min n 65536
       randomBytes k >>= B.hPut h
       fill (n-k)
  fill (up o);hFlush h
  (db,dm,dl,df)<-phase o False p
  (ub,um,ul,uf)<-phase o True p
  if outputJson o then L.putStrLn $ encode $ object ["download_mbps".=dm,"upload_mbps".=um,"latency_ms".=m,"jitter_ms".=j,"loaded_latency_ms".=dl,"upload_loaded_latency_ms".=ul,"colo".=colo,"server".=server,"timestamp".=stamp,"download_bytes".=db,"upload_bytes".=ub,"parallel_streams".=parallel o,"failed_streams".=(df+uf)] else printf "Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\n" dm um m
main :: IO ()
main=do
 args<-getArgs
 if any (\x->x=="--help"||x=="-h") args then putStrLn "cfspeed-haskell --parallel N --duration SEC --base-url URL --json" else catch (run args) handler
 where handler :: SomeException -> IO ();handler _=hPutStrLn stderr "Speed test failed (check options and connectivity; explicit proxy is unsupported)" >> exitFailure
