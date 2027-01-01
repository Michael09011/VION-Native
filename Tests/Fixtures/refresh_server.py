# Synthetic loopback only; no broadcast URLs, credentials or media.
import http.server
import sys
from pathlib import Path
from collections import Counter
counts=Counter()
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        counts[self.path]+=1
        n=counts[self.path]
        if self.path=="/playlist":
            body=('#EXTM3U\n#EXTINF:-1 tvg-id="test",Synthetic\n'+("stream-old.m3u8" if n==1 else "stream-new.m3u8")+'\n').encode() if n<=2 else b"<html>error</html>"
        elif self.path=="/epg":
            body=b'<tv><channel id="test"><display-name>Synthetic</display-name></channel><programme channel="test" start="20270102090000 +0900" stop="20270102100000 +0900"><title>Synthetic programme</title></programme></tv>' if n==1 else b"<html>error</html>"
        else:
            self.send_error(404);return
        self.send_response(200);self.send_header("Content-Length",str(len(body)));self.end_headers();self.wfile.write(body)
server=http.server.HTTPServer(("127.0.0.1",0),Handler)
Path(sys.argv[1]).write_text(str(server.server_port))
server.serve_forever()
