'use strict';
// 黄果短剧（huangguotop.com）中转路由
// 用法：在 drama-social 的 server.js 里
//   const { createRelayHandler } = require('./ds-relay-route');
//   const handleRelay = createRelayHandler();
// 请求分发处（解析出 pathname / url 之后、进入 /ds/* 业务前）加：
//   if (pathname === '/ds/relay') { handleRelay(req, res, url); return; }
//
// 设计：只放行清单里的域名，只要 https，只透传 GET/POST，
// 响应限 8MB、15 秒超时，按来源 IP 限速，避免被当成公开代理。

const https = require('https');
const { URL } = require('url');

const ALLOWED_HOSTS = new Set(['huangguotop.com']);
const MAX_BYTES = 8 * 1024 * 1024;
const UPSTREAM_TIMEOUT_MS = 15000;
const RATE_LIMIT = { windowMs: 60000, max: 120 };

const hits = new Map(); // ip -> { count, resetAt }

function rateLimited(ip) {
  const now = Date.now();
  const entry = hits.get(ip);
  if (!entry || entry.resetAt <= now) {
    hits.set(ip, { count: 1, resetAt: now + RATE_LIMIT.windowMs });
    if (hits.size > 5000) {
      for (const [key, value] of hits) {
        if (value.resetAt <= now) hits.delete(key);
      }
    }
    return false;
  }
  entry.count += 1;
  return entry.count > RATE_LIMIT.max;
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

function clientIp(req) {
  const forwarded = String(req.headers['cf-connecting-ip'] || req.headers['x-forwarded-for'] || '');
  const first = forwarded.split(',')[0].trim();
  return first || (req.socket && req.socket.remoteAddress) || 'unknown';
}

function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > limit) {
        reject(new Error('body too large'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function forward(targetUrl, method, body, headers) {
  return new Promise((resolve, reject) => {
    const options = {
      method,
      hostname: targetUrl.hostname,
      path: targetUrl.pathname + targetUrl.search,
      headers,
      timeout: UPSTREAM_TIMEOUT_MS,
    };
    const request = https.request(options, (response) => {
      const chunks = [];
      let size = 0;
      response.on('data', (chunk) => {
        size += chunk.length;
        if (size > MAX_BYTES) {
          request.destroy();
          reject(new Error('upstream too large'));
          return;
        }
        chunks.push(chunk);
      });
      response.on('end', () => {
        resolve({ status: response.statusCode || 502, headers: response.headers, body: Buffer.concat(chunks) });
      });
      response.on('error', reject);
    });
    request.on('timeout', () => request.destroy(new Error('upstream timeout')));
    request.on('error', reject);
    if (body && body.length) request.write(body);
    request.end();
  });
}

function createRelayHandler() {
  return async function handleRelay(req, res, url) {
    const ip = clientIp(req);
    if (rateLimited(ip)) return sendJson(res, 429, { ok: false, msg: '请求太快了，稍等一会儿' });
    if (req.method !== 'GET' && req.method !== 'POST') {
      return sendJson(res, 405, { ok: false, msg: 'method not allowed' });
    }
    const raw = url && url.searchParams ? url.searchParams.get('u') : '';
    let target;
    try {
      target = new URL(String(raw || ''));
    } catch {
      return sendJson(res, 400, { ok: false, msg: '缺少目标地址' });
    }
    if (target.protocol !== 'https:' || !ALLOWED_HOSTS.has(target.hostname.toLowerCase())) {
      return sendJson(res, 403, { ok: false, msg: '这个域名不中转' });
    }
    let body = Buffer.alloc(0);
    if (req.method === 'POST') {
      try {
        body = await readBody(req, MAX_BYTES);
      } catch {
        return sendJson(res, 413, { ok: false, msg: '请求体太大' });
      }
      if (!body.length) body = Buffer.from('{}');
    }
    const headers = {
      'User-Agent':
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      Accept: 'application/json, text/plain, */*',
      Referer: 'https://huangguotop.com/',
    };
    if (req.method === 'POST') {
      headers['Content-Type'] = 'application/json';
      headers['Origin'] = 'https://huangguotop.com';
      headers['Content-Length'] = body.length;
    }
    try {
      const upstream = await forward(target, req.method, body, headers);
      res.writeHead(upstream.status, {
        'Content-Type': upstream.headers['content-type'] || 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
        'Content-Length': upstream.body.length,
      });
      res.end(upstream.body);
    } catch (err) {
      sendJson(res, 502, { ok: false, msg: '中转没连上：' + (err && err.message ? err.message : 'unknown') });
    }
  };
}

module.exports = { createRelayHandler };
