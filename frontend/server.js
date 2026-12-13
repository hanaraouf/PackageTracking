const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = process.env.PORT || 8080;
const BACKEND = new URL(process.env.BACKEND_URL || 'http://backend:3000');
const ROOT = path.join(__dirname, 'dist', 'packagetracking-frontend', 'browser');

const TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json',
  '.ico': 'image/x-icon',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8'
};

// send one file from the built app
function sendFile(res, file) {
  fs.readFile(file, (err, data) => {
    if (err) {
      res.writeHead(404, { 'Content-Type': 'text/plain' });
      return res.end('Not found');
    }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
    res.end(data);
  });
}

// forward the request to the backend and send its answer back
function proxyToBackend(req, res) {
  const upstream = http.request(
    {
      hostname: BACKEND.hostname,
      port: BACKEND.port || 80,
      path: req.url,
      method: req.method,
      headers: { ...req.headers, host: BACKEND.host }
    },
    backendRes => {
      res.writeHead(backendRes.statusCode, backendRes.headers);
      backendRes.pipe(res);
    }
  );
  upstream.on('error', () => {
    res.writeHead(502, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ message: 'Backend unavailable' }));
  });
  req.pipe(upstream);
}

http.createServer((req, res) => {
  // health check for the readiness and liveness probes
  if (req.url === '/healthz') {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    return res.end('ok\n');
  }

  // API calls go to the backend
  if (req.url.startsWith('/api/')) {
    return proxyToBackend(req, res);
  }

  // everything else: a real file, or index.html so Angular's router shows the page
  let urlPath;
  try {
    urlPath = decodeURIComponent(req.url.split('?')[0]);
  } catch {
    res.writeHead(400);
    return res.end();
  }
  const file = path.normalize(path.join(ROOT, urlPath));
  if (!file.startsWith(ROOT)) {
    res.writeHead(403);
    return res.end();
  }
  fs.stat(file, (err, stats) => {
    sendFile(res, !err && stats.isFile() ? file : path.join(ROOT, 'index.html'));
  });
}).listen(PORT, () => {
  console.log(`Frontend running on port ${PORT}, /api -> ${BACKEND.origin}`);
});