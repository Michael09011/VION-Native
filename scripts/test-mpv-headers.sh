#!/usr/bin/env bash
# Synthetic local-only HLS; never reads user playlists or external content.
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d -t vion-headers); export T
trap 'rm -rf "$T"' EXIT
ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc2=size=320x180:rate=12 -t 3 -an -c:v libx264 -g 12 -pix_fmt yuv420p -f hls -hls_time 1 -hls_list_size 0 "$T/a.m3u8"
cp "$T/a.m3u8" "$T/b.m3u8"
mpv_prefix=$(brew --prefix mpv)
clang -I Packages/VIONMPVBridge/include -I "$mpv_prefix/include" Tests/Fixtures/mpv_headers.c Packages/VIONMPVBridge/Bridge.c -L"$mpv_prefix/lib" -lmpv -o "$T/harness"
python3 - <<'PY'
import os, http.server, threading, subprocess, pathlib, functools
root=pathlib.Path(os.environ['T']); events=[]
class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        events.append((self.path,self.headers.get('User-Agent',''),self.headers.get('Referer',''),self.headers.get('Origin','')))
        super().do_GET()
with http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(Handler,directory=root)) as server:
    threading.Thread(target=server.serve_forever,daemon=True).start()
    base=f'http://127.0.0.1:{server.server_port}'
    r=subprocess.run([str(root/'harness'),base+'/a.m3u8',base+'/b.m3u8'],capture_output=True,text=True,timeout=20)
    server.shutdown()
print(r.stdout.strip())
first=[x for x in events if x[0]=='/a.m3u8']; second=[x for x in events if x[0]=='/b.m3u8']; segment=[x for x in events if x[0].endswith('.ts')]
expected=('VION-Synthetic-UA','https://example.invalid/watch','https://example.invalid')
manifest=bool(first and first[0][1:]==expected); segments=any(x[1:]==expected for x in segment); isolated=bool(second and second[0][1]!='VION-Synthetic-UA' and not second[0][2] and not second[0][3])
print('manifest_header_match',manifest); print('segment_header_match',segments); print('second_channel_no_leak',isolated)
assert r.returncode==0 and manifest and segments and isolated
PY
