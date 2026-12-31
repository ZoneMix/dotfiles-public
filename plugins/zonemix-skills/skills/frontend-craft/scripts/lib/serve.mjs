// A static file server on 127.0.0.1 for the gate fixtures, so the driver can hold API responses and read transfer sizes.
// A missing path that has a .json twin is served as that JSON, so pages can fetch api/items.
import { createServer } from 'node:http';
import { existsSync, readFileSync, statSync } from 'node:fs';
import { extname, join, normalize, sep } from 'node:path';

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.svg': 'image/svg+xml' };

export function serve(root) {
  const server = createServer((req, res) => {
    const path = normalize(join(root, decodeURIComponent(new URL(req.url, 'http://x').pathname)));
    const file = [path, `${path}.json`, join(path, 'index.html')].find((p) => p.startsWith(root + sep) && existsSync(p) && statSync(p).isFile());
    if (!file) { res.writeHead(404).end('not found'); return; }
    const body = readFileSync(file);
    res.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream', 'content-length': body.length, 'cache-control': 'no-store' }).end(body);
  });
  return new Promise((ok) => server.listen(0, '127.0.0.1', () => ok({
    url: (rel) => `http://127.0.0.1:${server.address().port}/${rel.split(sep).map(encodeURIComponent).join('/')}`,
    close: () => new Promise((done) => server.close(done)),
  })));
}
