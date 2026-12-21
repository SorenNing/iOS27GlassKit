#!/usr/bin/env python3
"""Extract original firmware assets only; never execute/package them."""
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import threading,subprocess,re,json,hashlib,time,zipfile,plistlib
ROOT=Path(__file__).resolve().parents[1]
IPSW=Path('/var/minis/mounts/com~apple~CloudDocs/下载/iPhone16,2_27.3_24C5058a_Restore.ipsw')
TOOL=Path('/tmp/ipsw_tool/ipsw')
OUT=ROOT/'firmware-original';OUT.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(IPSW) as z:
 manifest=plistlib.loads(z.read('BuildManifest.plist'))
 identity={k:manifest.get(k) for k in ['ProductVersion','ProductBuildVersion','SupportedProductTypes']}
 assert identity['ProductVersion']=='27.3' and identity['ProductBuildVersion']=='24C5058a',identity
SIZE=IPSW.stat().st_size
class Handler(BaseHTTPRequestHandler):
 protocol_version='HTTP/1.1'
 def log_message(self,*args):pass
 def serve(self,body):
  start,end=0,SIZE-1;rg=self.headers.get('Range');status=200
  if rg:
   m=re.fullmatch(r'bytes=(\d+)-(\d*)',rg)
   if not m:self.send_error(416);return
   start=int(m[1]);end=min(int(m[2]) if m[2] else SIZE-1,SIZE-1);status=206
  if not 0<=start<=end<SIZE:self.send_error(416);return
  self.send_response(status);self.send_header('Accept-Ranges','bytes');self.send_header('Content-Length',str(end-start+1));self.send_header('Content-Type','application/octet-stream');self.send_header('ETag','"LF27-24C5058a-'+str(SIZE)+'"')
  if status==206:self.send_header('Content-Range',f'bytes {start}-{end}/{SIZE}')
  self.end_headers()
  if body:
   try:
    with IPSW.open('rb') as f:
     f.seek(start);left=end-start+1
     while left:
      d=f.read(min(left,1024*1024))
      if not d:raise IOError('short source read')
      self.wfile.write(d);left-=len(d)
   except (BrokenPipeError,ConnectionResetError):pass
 def do_HEAD(self):self.serve(False)
 def do_GET(self):self.serve(True)
srv=ThreadingHTTPServer(('127.0.0.1',0),Handler);srv.daemon_threads=True
threading.Thread(target=srv.serve_forever,daemon=True).start()
pattern=r'^/System/Library/(PrivateFrameworks/SpringBoard\.framework/Flashlight-(Dynamic|Leading-D83|Leading-Expanded-D83)\.ca/.*|CoreServices/SystemVersion\.plist)$'
cmd=[str(TOOL),'extract','--remote','--files','--ranged','--pattern',pattern,'-o',str(OUT),f'http://127.0.0.1:{srv.server_port}/{IPSW.name}']
start=time.time();print('EXTRACTING',json.dumps(identity),flush=True)
try:
 p=subprocess.run(cmd,capture_output=True,text=True,timeout=600)
 (ROOT/'extraction.log').write_text(p.stdout+'\nSTDERR\n'+p.stderr)
 print('RC',p.returncode,'SECONDS',round(time.time()-start,2),flush=True)
 print((p.stdout+'\n'+p.stderr)[-6000:],flush=True)
 if p.returncode:raise SystemExit(p.returncode)
finally:srv.shutdown();srv.server_close()
files=[]
for f in sorted(OUT.rglob('*')):
 if f.is_file():files.append({'path':str(f.relative_to(OUT)),'bytes':f.stat().st_size,'sha256':hashlib.sha256(f.read_bytes()).hexdigest()})
report={'source':str(IPSW),'ipsw_size':SIZE,'firmware':identity,'files':files,'sample_resources_substituted':False,'executed':False}
(ROOT/'firmware-manifest.json').write_text(json.dumps(report,indent=2))
print('EXTRACTED_FILES',len(files),'BYTES',sum(x['bytes'] for x in files))
