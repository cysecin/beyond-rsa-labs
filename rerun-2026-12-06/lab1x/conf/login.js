// Login helper for the browser run (login.lab.test). GET /login?s=pair:ML-DSA-65 sets a session split into cookies
// under 4,096 B (name + value), the way web frameworks chunk a large session: session.0, session.1, ...
// "pair" = an ID token and an access token (the same token twice, as in the header tests); "one" = one token.
// GET /echo answers with the size of the Cookie header the browser sent. Nothing else.
const http = require('http'), fs = require('fs');
const tok = a => fs.readFileSync(`/lab/work/jwt_${a}.txt`, 'utf8');
const CHUNK = 4000;
http.createServer({ maxHeaderSize: 262144 }, (req, res) => {
  const u = new URL(req.url, 'http://x');
  if (u.pathname === '/login') {
    const [kind, alg] = (u.searchParams.get('s') || '').split(':');
    const value = kind === 'pair' ? tok(alg) + '~' + tok(alg) : tok(alg);
    const cookies = [];
    for (let i = 0, n = 0; i < value.length; i += CHUNK, n++)
      cookies.push(`session.${n}=${value.slice(i, i + CHUNK)}; Domain=lab.test; Path=/; HttpOnly; SameSite=Lax`);
    res.writeHead(200, { 'Set-Cookie': cookies, 'content-type': 'application/json' });
    return res.end(JSON.stringify({ chunks: cookies.length, valueBytes: value.length,
      largestSetCookieNameValue: Math.max(...cookies.map(c => c.split(';')[0].length)) }));
  }
  if (u.pathname === '/echo') {
    res.writeHead(200, { 'content-type': 'application/json' });
    return res.end(JSON.stringify({ cookieHeaderBytes: (req.headers.cookie || '').length }));
  }
  res.writeHead(404); res.end();
}).listen(8080);
