"""Disposable loopback-only DAV fixture for the parity builds. No external paths."""
import hashlib
import html
import os
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path, PurePosixPath
from urllib.parse import quote, unquote, urlsplit

PORT = 46837
LIMIT = 256 * 1024 * 1024
gate = threading.RLock()
dirs = {'/fixture', '/fixture/second', '/fixture/volume', '/fixture/legacy'}
files = {}  # DAV href -> (private generated file, etag)


def relative(value):
    parts = urlsplit(value)
    key = unquote(parts.path)
    if (not key.startswith('/fixture/') or parts.query or parts.fragment
            or '..' in key.split('/') or '\\' in key or '\0' in key):
        return None
    return key.rstrip('/')


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def reply(self, status=200, data=b'', etag='', mime='application/octet-stream'):
        self.send_response(status)
        self.send_header('DAV', '1,2')
        self.send_header('Content-Type', mime)
        self.send_header('Content-Length', str(data.stat().st_size if isinstance(data, Path) else len(data)))
        if etag:
            self.send_header('ETag', etag)
        self.end_headers()
        if self.command == 'HEAD':
            return
        if isinstance(data, Path):
            with data.open('rb') as source:
                while chunk := source.read(262144):
                    self.wfile.write(chunk)
        else:
            self.wfile.write(data)

    def body(self):
        chunked = self.headers.get('Transfer-Encoding', '').lower() == 'chunked'
        remain = int(self.headers.get('Content-Length', '0'))
        count = 0
        while True:
            if chunked:
                remain = int(self.rfile.readline(128).split(b';')[0], 16)
                if remain == 0:
                    self.rfile.readline(128)
                    break
            if remain < 0 or count + remain > LIMIT:
                raise ValueError('oversize')
            while remain:
                data = self.rfile.read(min(remain, 262144))
                if not data:
                    raise ValueError('short')
                yield data
                count += len(data)
                remain -= len(data)
            if not chunked:
                break
            if self.rfile.read(2) != b'\r\n':
                raise ValueError('invalid body')

    def serve(self):
        key = relative(self.path)
        if not key:
            self.close_connection = True
            return self.reply(403)
        method = self.command
        with tempfile.NamedTemporaryFile(dir=storage, delete=False) as dst:
            obj = Path(dst.name)
            digest = hashlib.sha256()
            try:
                for chunk in self.body():
                    digest.update(chunk)
                    if method == 'PUT':
                        dst.write(chunk)
            except ValueError:
                obj.unlink(missing_ok=True)
                self.close_connection = True
                return self.reply(413)
        if method != 'PUT':
            obj.unlink()
        with gate:
            current = files.get(key)
            if method == 'OPTIONS':
                return self.reply()
            if method == 'MKCOL':
                if key in dirs:
                    return self.reply(405)
                dirs.add(key)
                return self.reply(201)
            if method == 'PUT':
                if ((self.headers.get('If-None-Match') == '*' and current) or
                        ('If-Match' in self.headers and (not current or self.headers['If-Match'] != current[1]))):
                    obj.unlink()
                    return self.reply(412)
                etag = '"' + digest.hexdigest() + '"'
                files[key] = (obj, etag)
                return self.reply(204 if current else 201, etag=etag)
            if key not in dirs and not current:
                return self.reply(404)
            if method == 'PROPFIND':
                xml = ['<?xml version="1.0" encoding="UTF-8"?><D:multistatus xmlns:D="DAV:">']
                for k in sorted(dirs.union(files.keys())):
                    if k == key or (self.headers.get('Depth') != '0' and str(PurePosixPath(k).parent) == key):
                        tag = '<D:collection/>' if k in dirs else ''
                        link = html.escape(quote(k + ('/' if k in dirs else '')))
                        size = files[k][0].stat().st_size if k in files else 0
                        xml.append(f'<D:response><D:href>{link}</D:href><D:propstat><D:prop><D:resourcetype>{tag}</D:resourcetype><D:getcontentlength>{size}</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>')
                return self.reply(207, (''.join(xml) + '</D:multistatus>').encode(), mime='application/xml')
            if method == 'MOVE' and current:
                dest = relative(self.headers.get('Destination', ''))
                if not dest:
                    return self.reply(403)
                if dest in files and self.headers.get('Overwrite') == 'F':
                    return self.reply(412)
                files[dest] = files.pop(key)
                return self.reply(201)
            if method == 'DELETE' and current:
                files.pop(key)
                return self.reply(204)
        return self.reply(200, *current) if current else self.reply()

    do_GET = do_HEAD = do_PROPFIND = do_MKCOL = do_DELETE = do_MOVE = do_PUT = do_OPTIONS = serve


if __name__ == '__main__':
    import signal
    def stop(*_):
        raise SystemExit(0)
    signal.signal(signal.SIGTERM, stop)
    with tempfile.TemporaryDirectory() as storage:
        with ThreadingHTTPServer(('127.0.0.1', PORT), Handler) as server:
            print('Local DAV ready', os.getpid(), flush=True)
            server.serve_forever()
