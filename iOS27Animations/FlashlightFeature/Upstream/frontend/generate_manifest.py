"""Generate only frontend's fixed resource allow-list, from extracted firmware, not the sample."""
from pathlib import Path
import hashlib,json
root=Path(__file__).resolve().parents[1]
base=root/'firmware-original/24C5058a__iPhone16,2/System/Library/PrivateFrameworks/SpringBoard.framework'
entries={p.relative_to(base).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(base.rglob('*')) if p.is_file()}
assert len(entries)==26
text='// Generated from original 24C5058a / iPhone16,2; do not substitute sample resources.\n@{\n'
text+=''.join('    @'+json.dumps(k)+': @'+json.dumps(v)+',\n' for k,v in entries.items())
text+='}\n'
(root/'frontend/LF27ResourceManifest.inc').write_text(text)
print('verified firmware input; generated',len(entries),'hashes')
