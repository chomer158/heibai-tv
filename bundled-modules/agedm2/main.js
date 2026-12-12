// AGE 动漫：分类、搜索、详情（含资料卡）、分集与播放解析。
var API = 'https://api.agedm.io/v2';
var SITE = 'https://www.agedm.io';

// AGE 的播放线路（playlists 的 key）→ 给人看的名字，和网站/盒子上的叫法一致。
var AGE_LINE_NAMES = {
  'ffm3u8': '非凡',
  'bfzym3u8': '暴风',
  'wjm3u8': '无尽',
  'hnm3u8': '红牛',
  'xigua': '西瓜',
};
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Safari/537.36';

var CATEGORIES = [
  { id: 'all', name: '全部' },
  { id: 'lianzai', name: '连载' },
  { id: 'wanjie', name: '完结' },
];

// —— 播放兜底：AGE 的地址解不了时，拿番名去 OmoFun 找同一集，取能直接播的 m3u8 ——
var OMOFUN = 'https://omofun.in';

function omofunRequest(url, referer) {
  var response;
  try {
    response = host.fetch({
      method: 'GET',
      url: url,
      headers: {
        'User-Agent': UA,
        Accept: 'text/html,application/json,*/*',
        Referer: referer || OMOFUN + '/',
      },
      timeoutMs: 6000,
      anyStatus: true,
      limit: 8 * 1024 * 1024,
    });
  } catch (e) {
    return '';
  }
  if (response.status !== 200) return '';
  return String(response.body || '');
}

function omofunCoreName(title) {
  return String(title || '')
    .replace(/剧场版|TV版|OVA|OAD/gi, '')
    .replace(/第\s*[\d一二三四五六七八九十]+\s*[季期部]/g, '')
    .replace(/part\s*[\d一二三四五六七八九十]+/gi, '')
    .replace(/[\s·:：,，!！?？\-—]/g, '')
    .trim();
}

function omofunPlay(id, episodeIndex) {
  var detail = omofunRequest(OMOFUN + '/vod/detail/' + id + '.html');
  if (!detail) return '';
  var re = /\/vod\/play\/\d+\/([A-Za-z0-9_]+)\.html/g;
  var slugs = [];
  var m;
  while ((m = re.exec(detail)) !== null) {
    if (slugs.indexOf(m[1]) < 0) slugs.push(m[1]);
  }
  if (!slugs.length) return '';
  var pos = episodeIndex - 1;
  if (pos < 0) pos = 0;
  if (pos > slugs.length - 1) pos = slugs.length - 1;
  var slug = slugs[pos];
  var json = omofunRequest(
    OMOFUN + '/_dyn_plays/' + id + '/' + slug,
    OMOFUN + '/vod/play/' + id + '/' + slug + '.html'
  );
  if (!json) return '';
  var hit = json.match(/"play_data"\s*:\s*"(https?:[^"]+?\.m3u8[^"]*)"/);
  return hit ? hit[1].replace(/\\\//g, '/') : '';
}

function omofunFind(title, episodeIndex) {
  var core = omofunCoreName(title);
  if (!core) return '';
  var html = omofunRequest(OMOFUN + '/vod/search.html?wd=' + encodeURIComponent(core));
  if (!html) return '';
  var re = /\/vod\/detail\/(\d+)\.html[\s\S]{0,400}?alt="([^"]*)"/g;
  var best = '';
  var bestScore = 0;
  var m;
  while ((m = re.exec(html)) !== null) {
    var id = m[1];
    var other = omofunCoreName(decodeEntities(m[2] || ''));
    if (!other) continue;
    var score = 0;
    if (other === core) score = 100;
    else if (other.indexOf(core) >= 0 || core.indexOf(other) >= 0) score = 60;
    if (score > bestScore) {
      bestScore = score;
      best = id;
    }
  }
  if (!best) return '';
  return omofunPlay(best, episodeIndex);
}

// AGE 和 OmoFun 都没有时，再去非凡（ffzy.tv）搜同名剧。
// 非凡的搜索接口没被 Cloudflare 挡，当季新番基本都收。
// 非凡现在给的是分享页（/share/<id>），真地址藏在页面里的 const url = "...m3u8..."。
function ffzyShareUrl(shareUrl) {
  try {
    var html = request(shareUrl, 'http://ffzy.tv/', false);
    var m = String(html || '').match(/const\s+url\s*=\s*"([^"]+\.m3u8[^"]*)"/);
    if (!m) return '';
    var path = m[1].replace(/\\\//g, '/');
    if (/^https?:\/\//.test(path)) return path;
    var i = shareUrl.indexOf('/', 8);
    var origin = i > 0 ? shareUrl.slice(0, i) : shareUrl;
    return origin + (path.charAt(0) === '/' ? path : '/' + path);
  } catch (e) {
    return '';
  }
}

var ZY_API = "https://360zyzz.com/api.php/provide/vod/";
function zyFind(title, episodeIndex) {
  var core = omofunCoreName(title);
  if (!core) return "";
  var body;
  try {
    body = request(ZY_API + "?ac=detail&wd=" + encodeURIComponent(core), "https://360zyzz.com/", true);
  } catch (e) {
    return "";
  }
  var list = (body && body.list) || [];
  var best = null;
  var bestScore = 0;
  for (var i = 0; i < list.length; i++) {
    var other = omofunCoreName(String(list[i].vod_name || ""));
    if (!other) continue;
    var score = 0;
    if (other === core) score = 100;
    else if (other.indexOf(core) >= 0 || core.indexOf(other) >= 0) score = 60;
    if (score > bestScore) { bestScore = score; best = list[i]; }
  }
  if (!best || bestScore < 60) return "";
  var groups = String(best.vod_play_url || "").split("$$$");
  for (var g = 0; g < groups.length; g++) {
    var eps = groups[g].split("#");
    var pick = eps[Math.min(episodeIndex - 1, eps.length - 1)] || "";
    var u = pick.split("$").pop();
    if (/\.m3u8([?#]|$)/i.test(u)) return u;
  }
  return "";
}

function ffzyFind(title, episodeIndex) {
  var core = omofunCoreName(title);
  if (!core) return '';
  var url = 'http://ffzy.tv/api.php/provide/vod/?ac=detail&wd=' + encodeURIComponent(core);
  var body;
  try {
    body = request(url, 'http://ffzy.tv/', true);
  } catch (e) {
    return '';
  }
  var list = (body && body.list) || [];
  var best = null;
  var bestScore = 0;
  for (var i = 0; i < list.length; i++) {
    var other = omofunCoreName(String(list[i].vod_name || ''));
    if (!other) continue;
    var score = 0;
    if (other === core) score = 100;
    else if (other.indexOf(core) >= 0 || core.indexOf(other) >= 0) score = 60;
    if (score > bestScore) {
      bestScore = score;
      best = list[i];
    }
  }
  if (!best) return '';
  var raw = String(best.vod_play_url || '');
  var groups = raw.split('$$$');
  for (var g = 0; g < groups.length; g++) {
    var parts = groups[g].split('#');
    var pick = parts[Math.min(episodeIndex - 1, parts.length - 1)] || '';
    var u = pick.split('$').pop();
    if (!/^https?:\/\//.test(u)) continue;
    if (/\.m3u8/.test(u)) return u;
    // 分享页：进页面把真 m3u8 抠出来
    if (u.indexOf('/share/') >= 0) {
      var real = ffzyShareUrl(u);
      if (real) return real;
    }
  }
  return '';
}

function request(url, referer, asJson) {
  var lastFailure = '';
  // AGE 的接口偶尔会瞬断（EOF / 连接重置），多试两次基本就过了。
  for (var attempt = 0; attempt < 3; attempt++) {
    var response;
    try {
      response = host.fetch({
        method: 'GET',
        url: url,
        headers: {
          'User-Agent': UA,
          Accept: asJson ? 'application/json' : 'text/html,application/xhtml+xml',
          Referer: referer || SITE + '/',
        },
        timeoutMs: 25000,
        anyStatus: true,
        limit: 8 * 1024 * 1024,
      });
    } catch (error) {
      lastFailure = String((error && error.message) || error || '');
      continue;
    }
    if (response.status === 403 || response.status === 404) {
      throw new Error('AGE 接口 ' + response.status);
    }
    if (response.status !== 200) {
      lastFailure = 'HTTP ' + response.status;
      continue;
    }
    var body = String(response.body || '');
    if (!asJson) return body;
    var brace = body.indexOf('{');
    if (brace < 0) {
      lastFailure = '返回内容不是 JSON';
      continue;
    }
    try {
      return JSON.parse(body.slice(brace));
    } catch (error) {
      lastFailure = '解析 JSON 失败';
    }
  }
  throw new Error('AGE 这会儿连不上，换一下网络或等会儿再试');
}

function decodeEntities(text) {
  return String(text || '')
    .replace(/&amp;/g, '&')
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');
}

function dramaOf(id, title, cover, extra) {
  var name = decodeEntities(title || '').trim();
  var info = extra || {};
  return {
    id: host.dramaId(String(id)),
    source: host.source,
    sourceId: String(id),
    title: name,
    name: name,
    cover: cover || '',
    description: info.description || '',
    episodes: info.episodes || 0,
    category: info.category || '',
    releaseStatus: info.releaseStatus || '',
    tags: info.tags || [],
  };
}

function fromVideos(rows) {
  var items = [];
  for (var i = 0; i < rows.length; i++) {
    var row = rows[i] || {};
    items.push(dramaOf(row.id, row.name, row.cover, {
      description: row.intro || '',
      releaseStatus: row.status || '',
      category: [row.type, row.premiere].filter(Boolean).join(' · '),
      tags: row.tags_arr || (row.tags ? String(row.tags).split(/\s+/) : []),
    }));
  }
  return items;
}

function parseCatalogHtml(html) {
  var items = [];
  var chunks = String(html || '').split('cata_video_item');
  for (var i = 1; i < chunks.length; i++) {
    var chunk = chunks[i];
    var idMatch = chunk.match(/\/detail\/(\d+)/);
    if (!idMatch) continue;
    var titleMatch = chunk.match(/title="([^"]*)"/);
    var coverMatch = chunk.match(/data-original="([^"]+)"/);
    var statusMatch = chunk.match(/video_play_status[^>]*>([^<]*)</);
    items.push(dramaOf(
      idMatch[1],
      titleMatch ? titleMatch[1] : ('AGE ' + idMatch[1]),
      coverMatch ? decodeEntities(coverMatch[1]) : '',
      { releaseStatus: statusMatch ? decodeEntities(statusMatch[1]).trim() : '' }
    ));
  }
  return items;
}

function apiDetail(sourceId) {
  return request(API + '/detail/' + encodeURIComponent(sourceId), 'https://m.agedm.io/', true);
}

function pickLine(playlists) {
  var order = ['bfzym3u8', 'wjm3u8', 'hnm3u8', 'ffm3u8', 'xigua'];
  var best = '';
  var bestCount = 0;
  for (var i = 0; i < order.length; i++) {
    var list = playlists[order[i]];
    if (list && list.length > bestCount) {
      best = order[i];
      bestCount = list.length;
    }
  }
  if (best) return best;
  for (var key in playlists) {
    if (!Object.prototype.hasOwnProperty.call(playlists, key)) continue;
    var value = playlists[key];
    if (value && value.length > bestCount) {
      best = key;
      bestCount = value.length;
    }
  }
  return best;
}

// —— 选源测速：同名的几个候选里，谁的第一片下得快就用谁 ——
function speedJoin(base, line) {
  if (/^https?:\/\//i.test(line)) return line;
  var slash = base.lastIndexOf('/');
  return slash > 8 ? base.slice(0, slash + 1) + line : line;
}

function speedSegmentOf(text, base) {
  var lines = String(text || "").split(/\r?\n/);
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim();
    if (!line || line.charAt(0) === "#") continue;
    var abs = speedJoin(base, line);
    if (/\.m3u8(\?|$)/i.test(abs)) return { sub: abs };
    return { seg: abs };
  }
  return {};
}

function probeSpeed(candidate) {
  try {
    var list = host.fetch({
      method: "GET",
      url: candidate.url,
      headers: { "User-Agent": UA, Referer: candidate.referer || candidate.url, Accept: "*/*" },
      timeoutMs: 1800,
      anyStatus: true,
      limit: 256 * 1024,
    });
    if (!list || list.status !== 200) return 999999;
    var got = speedSegmentOf(list.body, candidate.url);
    if (got.sub) {
      try {
        var sub = host.fetch({
          method: "GET",
          url: got.sub,
          headers: { "User-Agent": UA, Referer: candidate.url, Accept: "*/*" },
          timeoutMs: 1800,
          anyStatus: true,
          limit: 256 * 1024,
        });
        if (sub && sub.status === 200) got = speedSegmentOf(sub.body, got.sub);
      } catch (e) {}
    }
    if (!got.seg) return 999999;
    var t0 = Date.now();
    var part = host.fetch({
      method: "GET",
      url: got.seg,
      headers: { "User-Agent": UA, Referer: candidate.url, Accept: "*/*" },
      timeoutMs: 1500,
      anyStatus: true,
      limit: 96 * 1024,
    });
    if (!part || (part.status !== 200 && part.status !== 206)) return 999999;
    return Date.now() - t0;
  } catch (e) {
    return 999999;
  }
}

function pickFastest(candidates, cacheKey) {
  if (candidates.length <= 1) return candidates[0];
  if (cacheKey) {
    try {
      var cached = host.cacheGet("agedm2:pick:" + cacheKey);
      if (cached) {
        var hit = JSON.parse(cached);
        for (var c = 0; c < candidates.length; c++) {
          if (candidates[c].url === hit.url) return candidates[c];
        }
      }
    } catch (e) {}
  }
  var best = candidates[0];
  var bestMs = 999999;
  for (var i = 0; i < candidates.length; i++) {
    var ms = probeSpeed(candidates[i]);
    if (ms < bestMs) {
      bestMs = ms;
      best = candidates[i];
    }
  }
  if (cacheKey) {
    try {
      host.cacheSet("agedm2:pick:" + cacheKey, JSON.stringify({ url: best.url }), 30 * 60 * 1000);
    } catch (e) {}
  }
  return best;
}

// —— 金牌动漫：AGE 的候选源之一（同一个源、带 sign 的 /api/mw-movie） ——
var GOLD_KEY = "cb808529bae6b6be45ecfab29a4889bc";
var GOLD_HOSTS = [
  "https://y2s52n7.com",
  "https://m.hkybqufgh.com",
  "https://m.sizhengxt.com",
  "https://m.9zhoukj.com",
  "https://m.jiabaide.cn",
  "https://www.hkybqufgh.com"
];
var GOLD_RESOLVED = "";
var GOLD_DOWN = false;

function goldSha1Hex(bytes) {
  var ml = bytes.length * 8;
  var msg = bytes.slice();
  msg.push(0x80);
  while (msg.length % 64 !== 56) msg.push(0);
  var hi = Math.floor(ml / 4294967296);
  var lo = ml >>> 0;
  msg.push((hi >>> 24) & 255, (hi >>> 16) & 255, (hi >>> 8) & 255, hi & 255);
  msg.push((lo >>> 24) & 255, (lo >>> 16) & 255, (lo >>> 8) & 255, lo & 255);
  var h0 = 0x67452301, h1 = 0xefcdab89, h2 = 0x98badcfe, h3 = 0x10325476, h4 = 0xc3d2e1f0;
  function rol(n, s) { return ((n << s) | (n >>> (32 - s))) >>> 0; }
  for (var i = 0; i < msg.length; i += 64) {
    var w = [];
    for (var j = 0; j < 16; j++) {
      w[j] = ((msg[i + j * 4] << 24) | (msg[i + j * 4 + 1] << 16) | (msg[i + j * 4 + 2] << 8) | msg[i + j * 4 + 3]) >>> 0;
    }
    for (var j2 = 16; j2 < 80; j2++) w[j2] = rol(w[j2 - 3] ^ w[j2 - 8] ^ w[j2 - 14] ^ w[j2 - 16], 1);
    var a = h0, b = h1, c = h2, d = h3, e = h4;
    for (var k = 0; k < 80; k++) {
      var f, kk;
      if (k < 20) { f = (b & c) | ((~b) & d); kk = 0x5a827999; }
      else if (k < 40) { f = b ^ c ^ d; kk = 0x6ed9eba1; }
      else if (k < 60) { f = (b & c) | (b & d) | (c & d); kk = 0x8f1bbcdc; }
      else { f = b ^ c ^ d; kk = 0xca62c1d6; }
      var tmp = (rol(a, 5) + (f >>> 0) + e + kk + w[k]) >>> 0;
      e = d; d = c; c = rol(b, 30); b = a; a = tmp;
    }
    h0 = (h0 + a) >>> 0; h1 = (h1 + b) >>> 0; h2 = (h2 + c) >>> 0; h3 = (h3 + d) >>> 0; h4 = (h4 + e) >>> 0;
  }
  function hex8(n) { var s = (n >>> 0).toString(16); while (s.length < 8) s = "0" + s; return s; }
  return hex8(h0) + hex8(h1) + hex8(h2) + hex8(h3) + hex8(h4);
}

function goldSign(rawStr) {
  var md5hex = host.hexEncode(host.md5(host.utf8Encode(String(rawStr))));
  var bytes = [];
  for (var i = 0; i < md5hex.length; i++) bytes.push(md5hex.charCodeAt(i));
  return goldSha1Hex(bytes);
}

function goldHdr(rawStr, t) {
  return { sign: goldSign(rawStr), T: String(t), Deviceid: "Deviceid", "User-Agent": "okhttp/3.15" };
}

function goldGet(url, headers, timeout) {
  var res;
  try {
    res = host.fetch({
      method: "GET",
      url: url,
      headers: headers || {},
      timeoutMs: timeout || 8000,
      anyStatus: true,
      limit: 6 * 1024 * 1024,
    });
  } catch (e) {
    return "";
  }
  if (!res || res.status !== 200) return "";
  return String(res.body || "");
}

function goldParse(s) {
  try { return JSON.parse(s); } catch (e) { return null; }
}

function goldPickHost() {
  if (GOLD_RESOLVED) return GOLD_RESOLVED;
  if (GOLD_DOWN) return "";
  // 金牌的镜像国内经常连不上：一轮最多探 6 秒，全挂就当场放弃，别拖住整条取址。
  var deadline = Date.now() + 6000;
  for (var i = 0; i < GOLD_HOSTS.length; i++) {
    if (Date.now() > deadline) break;
    var h = GOLD_HOSTS[i];
    var t = String(Date.now());
    var body = goldGet(h + "/api/mw-movie/anonymous/home/hotSearch", goldHdr("key=" + GOLD_KEY + "&t=" + t, t), 3000);
    if (body && body.charAt(0) === "{") { GOLD_RESOLVED = h; return h; }
  }
  GOLD_DOWN = true;
  return "";
}

function goldApi(path, rawStr, t) {
  var goldHost = goldPickHost();
  if (!goldHost) return "";
  return goldGet(goldHost + path, goldHdr(rawStr, t), 8000);
}

function goldCoreName(title) {
  return String(title || "")
    .replace(/劇場版|TV版|OVA|OAD/gi, "")
    .replace(/第\s*[\d一二三四五六七八九十]+\s*[季期部]/g, "")
    .replace(/part\s*[\d一二三四五六七八九十]+/gi, "")
    .replace(/[\s·:：，,、！!？?\-—]/g, "")
    .trim();
}

function goldFind(title, episodeIndex) {
  var wd = String(title || "").trim();
  if (!wd) return "";
  var t = String(Date.now());
  var rawStr = "keyword=" + wd + "&pageNum=1&pageSize=8&key=" + GOLD_KEY + "&t=" + t;
  var j = goldParse(goldApi("/api/mw-movie/anonymous/video/searchByWord?keyword=" + encodeURIComponent(wd) + "&pageNum=1&pageSize=8", rawStr, t)) || {};
  var list = (j.data && j.data.result && j.data.result.list) || [];
  var core = goldCoreName(wd);
  var bestId = "";
  var bestScore = 0;
  for (var i = 0; i < list.length; i++) {
    var it = list[i] || {};
    if (Number(it.typeId1) !== 4) continue;
    var other = goldCoreName(String(it.vodName || ""));
    if (!other) continue;
    var score = 0;
    if (other === core) score = 100;
    else if (other.indexOf(core) >= 0 || core.indexOf(other) >= 0) score = 60;
    if (score > bestScore) { bestScore = score; bestId = String(it.vodId || ""); }
  }
  if (!bestId || bestScore < 60) return "";
  var t2 = String(Date.now());
  var d = goldParse(goldApi("/api/mw-movie/anonymous/video/detail?id=" + encodeURIComponent(bestId), "id=" + bestId + "&key=" + GOLD_KEY + "&t=" + t2, t2)) || {};
  var eps = (d.data && d.data.episodeList) || [];
  var ep = eps[episodeIndex - 1] || eps[0];
  if (!ep) return "";
  var nid = String(ep.nid || ep.id || "");
  if (!nid) return "";
  var t3 = String(Date.now());
  var j3 = goldParse(goldApi("/api/mw-movie/anonymous/v2/video/episode/url?id=" + encodeURIComponent(bestId) + "&nid=" + encodeURIComponent(nid), "id=" + bestId + "&nid=" + nid + "&key=" + GOLD_KEY + "&t=" + t3, t3)) || {};
  var urls = (j3.data && j3.data.list) || [];
  for (var k = 0; k < urls.length; k++) {
    var u = String((urls[k] || {}).url || "");
    if (/\.m3u8?([?#]|$)/i.test(u)) return u;
  }
  return "";
}

module.exports = {
  source: 'agedm2',

  validCategory: function (category) {
    // agef: 是官网目录那整屏筛选（地区/版本/年份…），catalogPage 里单独处理。
    if (String(category || '').indexOf('agef:') === 0) return true;
    return category === '' || category === 'all' || category === 'lianzai' || category === 'wanjie';
  },

  categories: function () {
    return CATEGORIES;
  },

  catalogPage: function (page, category) {
    var p = page || 1;
    var key = String(category || '');
    if (key.indexOf('agef:') === 0) {
      // AGE 自己的多条件筛选：agef:<版本>-<年份>-<首字母>-<类型>-<资源>-<排序>-<页码>-<地区>-<季度>-<状态>
      var parts = key.slice(5).split('-');
      if (parts.length >= 7) {
        parts[6] = String(p);
        var htmlFiltered = request(SITE + '/catalog/' + parts.join('-'), SITE + '/', false);
        var filtered = parseCatalogHtml(htmlFiltered);
        return { items: filtered, hasMore: filtered.length >= 20 };
      }
    }
    if (category === 'lianzai' || category === 'wanjie') {
      var html = request(SITE + '/catalog/all-all-all-all-all-' + category + '-' + p, SITE + '/', false);
      var list = parseCatalogHtml(html);
      return { items: list, hasMore: list.length >= 20 };
    }
    var data = request(API + '/catalog?page=' + p, 'https://m.agedm.io/', true);
    var items = fromVideos(data.videos || []);
    return { items: items, hasMore: items.length >= 20 };
  },

  search: function (page, query) {
    var url = API + '/search?page=' + (page || 1) + '&query=' + encodeURIComponent(query || '');
    var data = request(url, 'https://m.agedm.io/', true);
    // AGE 搜索接口的外层是 { code, data: { videos: [...] } }，以前当成数组取，永远搜不到。
    var wrapped = (data.data && data.data.videos) || data.data || data.list || [];
    var rows = Array.isArray(wrapped) ? wrapped : [];
    var items = fromVideos(rows);
    return { items: items, hasMore: items.length > 0 };
  },

  detail: function (sourceId) {
    var data = apiDetail(sourceId);
    var video = data.video || {};
    var playlists = video.playlists || {};
    var mainLine = pickLine(playlists);
    var keys = [];
    if (mainLine) keys.push(mainLine);
    for (var known in AGE_LINE_NAMES) {
      if (playlists[known] && playlists[known].length && keys.indexOf(known) < 0) keys.push(known);
    }
    for (var anyKey in playlists) {
      if (playlists[anyKey] && playlists[anyKey].length && keys.indexOf(anyKey) < 0) keys.push(anyKey);
    }
    var chapters = [];
    var mainCount = 0;
    for (var n = 0; n < keys.length; n++) {
      var key = keys[n];
      var list = playlists[key] || [];
      var lineName = AGE_LINE_NAMES[key] || String(key);
      if (n === 0) mainCount = list.length;
      for (var i = 0; i < list.length; i++) {
        var entry = list[i] || [];
        chapters.push({
          id: host.chapterId(sourceId, String(i + 1)),
          source: host.source,
          title: String(entry[0] || (i + 1)),
          index: i + 1,
          line: lineName,
        });
      }
    }
    var tags = [];
    if (video.area) tags.push(String(video.area));
    if (video.type) tags.push(String(video.type));
    if (video.year) tags.push(String(video.year));
    var drama = dramaOf(sourceId, video.name, video.cover, {
      description: video.intro || '',
      episodes: mainCount,
      category: [video.area, video.type, video.year].filter(Boolean).join(' · '),
      releaseStatus: video.status || '',
      tags: tags,
    });
    return { drama: drama, chapters: chapters };
  },

  resolveMedia: function (task) {
    var sourceId = String((task && task.dramaId) || '').split(':').pop();
    var chapterId = String((task && task.chapter && task.chapter.id) || '');
    var index = parseInt(chapterId.split(':').pop(), 10) || 0;
    if (!sourceId || !(index >= 1)) throw new Error('AGE 分集信息无效');
    var data = apiDetail(sourceId);
    var playlists = (data.video && data.video.playlists) || {};
    var wantLine = String((task && task.chapter && task.chapter.line) || "");
    var line = "";
    if (wantLine) {
      for (var lk in AGE_LINE_NAMES) {
        if (AGE_LINE_NAMES[lk] === wantLine) { line = lk; break; }
      }
      if (!line && playlists[wantLine]) line = wantLine;
    }
    if (!line) line = pickLine(playlists);
    var entry = line ? (playlists[line] || [])[index - 1] : null;
    if (!entry || !entry[1]) throw new Error('AGE 播放地址缺失');
    var code = String(entry[1]);
    var title = String((data.video && data.video.name) || "");
    // 优先金牌：拿到就用，不参与测速。
    var gold = "";
    try { gold = goldFind(title, index); } catch (e) { gold = ""; }
    if (gold) return { url: gold, referer: goldPickHost() + "/" };
    var candidates = [];
    if (/^https?:\/\//.test(code) && /\.m3u8/.test(code)) {
      candidates.push({ url: code, referer: SITE + "/" });
    }
    var ffzy = ffzyFind(title, index);
    if (ffzy) candidates.push({ url: ffzy, referer: "http://ffzy.tv/" });
    var zy = zyFind(title, index);
    if (zy) candidates.push({ url: zy, referer: "https://360zyzz.com/" });
    var fallback = "";
    try { fallback = omofunFind(title, index); } catch (e) { fallback = ""; }
    if (fallback) candidates.push({ url: fallback, referer: OMOFUN + "/" });
    if (!candidates.length) throw new Error("这部在 AGE、非凡、OmoFun、金牌都没找到能播的片源；换一部看看");
    try { return pickFastest(candidates, title + "|" + index); } catch (e) { return candidates[0]; }
  },
};
