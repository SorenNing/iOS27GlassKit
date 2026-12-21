#!/usr/bin/env python3
"""Syntax only, never link/package/dispatch. One bounded clang process per TU/arch."""
from pathlib import Path
import datetime,json,shlex,subprocess,sys,time
root=Path(__file__).resolve().parents[2]
front=root/'frontend'
output=front/'validation'
output.mkdir(exist_ok=True)
clang='/usr/bin/clang-19'
sdk=Path('/var/minis/shared/sdks/iPhoneOS16.5.sdk')
results=[]
for arch in ('arm64','arm64e'):
 for source in sorted(front.glob('*.mm')):
  command=[clang,'--no-default-config','-target',arch+'-apple-ios17.2.1','-isysroot',str(sdk),'-stdlib=libc++','-nostdinc++','-isystem',str(sdk/'usr/include/c++/v1'),'-x','objective-c++','-std=c++17','-fobjc-arc','-fblocks','-fsyntax-only','-Wall','-Wextra','-Werror','-Wno-deprecated-declarations','-ferror-limit=0','-I',str(front),str(source)]
  started=datetime.datetime.now(datetime.timezone.utc).isoformat()
  begin=time.monotonic()
  try:
   completed=subprocess.run(command,cwd=root,text=True,capture_output=True,timeout=300)
   status='PASS' if completed.returncode==0 else 'FAIL'
   returncode=completed.returncode
   stdout,stderr=completed.stdout,completed.stderr
  except subprocess.TimeoutExpired as error:
   status='TIMEOUT';returncode=None
   stdout=error.stdout or '';stderr=error.stderr or ''
   if isinstance(stdout,bytes):stdout=stdout.decode(errors='replace')
   if isinstance(stderr,bytes):stderr=stderr.decode(errors='replace')
  except OSError as error:
   status='LAUNCH_ERROR';returncode=None;stdout='';stderr=str(error)
  duration=round(time.monotonic()-begin,3)
  name=f'{source.stem}-{arch}.log'
  row={'source':str(source.relative_to(root)),'arch':arch,'started_utc':started,'timeout_seconds':300,'duration_seconds':duration,'status':status,'exit_code':returncode,'command':command,'stdout_bytes':len(stdout.encode()),'stderr_bytes':len(stderr.encode()),'log':'frontend/validation/'+name}
  header=f"COMMAND: {shlex.join(command)}\nSTARTED_UTC: {started}\nTIMEOUT_SECONDS: 300\nSTATUS: {status}\nEXIT_CODE: {returncode}\nDURATION_SECONDS: {duration}\n"
  (output/name).write_text(header+'STDOUT:\n'+stdout+'\nSTDERR:\n'+stderr+'\n')
  results.append(row)
  (output/'syntax-results.json').write_text(json.dumps(results,indent=2)+'\n')
  print(f'{source.name} {arch}: {status}, exit={returncode}, {duration}s, stdout={len(stdout)} stderr={len(stderr)}',flush=True)
  if status!='PASS':print(stderr,flush=True)
print('Syntax-only results; empty diagnostics alone are not a pass. All PASS entries require a completed process with exit 0.',flush=True)
sys.exit(0 if len(results)==6 and all(r['status']=='PASS' for r in results) else 1)
