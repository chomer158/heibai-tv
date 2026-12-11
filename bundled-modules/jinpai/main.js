// 金牌动漫（jinpai）：站源接口走 /api/mw-movie，搜索/详情/分集/播放全部带 sign。
// 只出动漫（type1=4），接口与签名逻辑来自源端规则本身。
var KEY = 'cb808529bae6b6be45ecfab29a4889bc';
var UA = 'okhttp/3.15';
var HOSTS = [
  'https://y2s52n7.com',
  'https://m.hkybqufgh.com',
  'https://m.sizhengxt.com',
  'https://m.9zhoukj.com',
  'https://m.jiabaide.cn',
  'https://www.hkybqufgh.com'
];

var TAB = { 'all': '', 'japan': '日本', 'cn': '中国大陆' };

function hexToBytes(hex) {
  var out = [];
  for (var i = 0; i < hex.length; i += 2) out.push(parseInt(hex.substr(i, 2), 16));
  return out;
}

// 纯 JS SHA-1（宿主只给了 md5/sha256，没有 sha1）
function sha1Hex(bytes) {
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
    for (var j2 = 16; j2 < 80; j2++) {
      w[j2] = rol(w[j2 - 3] ^ w[j2 - 8] ^ w[j2 - 14] ^ w[j2 - 16], 1);
    }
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
    h0 = (h0 + a) >>> 0; h1 = (h1 + b) >>> 0; h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0; h4 = (h4 + e) >>> 0;
  }
  function hex8(n) { var s = (n >>> 0).toString(16); while (s.length < 8) s = '0' + s; return s; }
  return hex8(h0) + hex8(h1) + hex8(h2) + hex8(h3) + hex8(h4);
}

function sign(raw) {
  var md5hex = host.hexEncode(host.md5(host.utf8Encode(String(raw))));
  // 源端是 sha1(md5 hex 字符串本身)，不是 sha1(原始摘要字节)
  var bytes = [];
  for (var i = 0; i < md5hex.length; i++) bytes.push(md5hex.charCodeAt(i));
  return sha1Hex(bytes);
}
function hdr(raw, t) {
  return {
    sign: sign(raw),
    T: String(t),
    Deviceid: 'Deviceid',
    'User-Agent': UA,
  };
}
function get(url, headers, timeout) {
  var res = host.fetch({
    method: 'GET',
    url: url,
    headers: headers || {},
    timeoutMs: timeout || 12000,
    anyStatus: true,
    limit: 6 * 1024 * 1024,
  });
  if (!res || res.status !== 200) return '';
  return String(res.body || '');
}
function parse(s) {
  try { return JSON.parse(s); } catch (e) { return null; }
}

var RESOLVED = '';
function pickHost() {
  if (RESOLVED) return RESOLVED;
  for (var i = 0; i < HOSTS.length; i++) {
    var h = HOSTS[i];
    var t = String(Date.now());
    var raw = 'key=' + KEY + '&t=' + t;
    var body = get(h + '/api/mw-movie/anonymous/home/hotSearch', hdr(raw, t), 8000);
    if (body && body.charAt(0) === '{') { RESOLVED = h; return h; }
  }
  RESOLVED = HOSTS[0];
  return RESOLVED;
}
function api(path, raw, t) {
  return get(pickHost() + path, hdr(raw, t), 15000);
}

function clean(s) {
  return String(s == null ? '' : s).replace(/\s+/g, ' ').trim();
}
function dramaOf(sourceId, title, cover, extra) {
  var info = extra || {};
  return {
    id: host.dramaId(String(sourceId)),
    source: host.source,
    sourceId: String(sourceId),
    title: clean(title),
    name: clean(title),
    cover: String(cover || ''),
    description: clean(info.description || ''),
    episodes: info.episodes || 0,
    category: clean(info.category || '动漫'),
    releaseStatus: clean(info.remarks || ''),
    tags: info.tags || [],
  };
}

function listVod(area, year, page) {
  var p = page || 1;
  var t = String(Date.now());
  var raw = 'area=' + (area || '') + '&pageNum=' + p + '&type1=4&year=' + (year || '') + '&key=' + KEY + '&t=' + t;
  var path = '/api/mw-movie/anonymous/video/list?type1=4&pageNum=' + p +
    '&area=' + encodeURIComponent(area || '') + '&year=' + encodeURIComponent(year || '');
  var j = parse(api(path, raw, t)) || {};
  var list = (j.data && j.data.list) || [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    var it = list[i] || {};
    out.push(dramaOf(it.vodId, it.vodName, it.vodPic, {
      remarks: it.vodRemarks,
      category: it.vodArea || '动漫',
    }));
  }
  return out;
}

function searchWord(wd, page) {
  var t = String(Date.now());
  var p = page || 1;
  var raw = 'keyword=' + wd + '&pageNum=' + p + '&pageSize=8&key=' + KEY + '&t=' + t;
  var path = '/api/mw-movie/anonymous/video/searchByWord?keyword=' + encodeURIComponent(wd) +
    '&pageNum=' + p + '&pageSize=8';
  var j = parse(api(path, raw, t)) || {};
  var list = (j.data && j.data.result && j.data.result.list) || [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    var it = list[i] || {};
    if (Number(it.typeId1) !== 4) continue;
    out.push(dramaOf(it.vodId, it.vodName, it.vodPic, {
      remarks: it.vodRemarks,
      category: it.vodArea || '动漫',
    }));
  }
  return out;
}

var RANK = { '蓝光': 5, '超清': 4, '高清': 3, '标清': 2, '流畅': 1 };
var QUALITY = { '蓝光': 1080, '超清': 1080, '高清': 720, '标清': 480, '流畅': 360 };

module.exports = {
  validCategory: function (category) {
    return TAB.hasOwnProperty(String(category || ''));
  },

  categories: function () {
    return [
      { id: 'all', name: '全部' },
      { id: 'japan', name: '日番' },
      { id: 'cn', name: '国漫' },
    ];
  },

  catalogPage: function (page, category) {
    var area = TAB.hasOwnProperty(String(category || '')) ? TAB[String(category || '')] : '';
    var items = listVod(area, '', page || 1);
    return { items: items, hasMore: items.length > 0 };
  },

  search: function (page, query) {
    var q = clean(query);
    var items = q ? searchWord(q, page || 1) : listVod('', '', page || 1);
    return { items: items, hasMore: items.length > 0 };
  },

  detail: function (sourceId) {
    var id = String(sourceId || '');
    var t = String(Date.now());
    var raw = 'id=' + id + '&key=' + KEY + '&t=' + t;
    var j = parse(api('/api/mw-movie/anonymous/video/detail?id=' + encodeURIComponent(id), raw, t)) || {};
    var d = j.data || {};
    var eps = d.episodeList || [];
    var chapters = [];
    for (var i = 0; i < eps.length; i++) {
      var e = eps[i] || {};
      var nid = String(e.nid || e.id || '');
      if (!nid) continue;
      chapters.push({
        id: host.chapterId(id, String(i + 1)),
        source: host.source,
        title: clean(e.name || e.title || (i + 1)),
        index: i + 1,
        playId: id + '@' + nid,
      });
    }
    var drama = dramaOf(id, d.vodName, d.vodPic, {
      description: d.vodContent || d.vodBlurb || '',
      episodes: chapters.length,
      remarks: d.vodRemarks,
      category: d.vodArea || '动漫',
    });
    return { drama: drama, chapters: chapters };
  },

  resolveMedia: function (task) {
    var dramaId = String((task && task.dramaId) || '');
    var sourceId = dramaId.split(':').pop();
    var chapter = (task && task.chapter) || {};
    var idx = parseInt(String(chapter.id || '').split(':').pop(), 10) || 0;
    if (!sourceId || !(idx >= 1)) throw new Error('金牌分集信息无效');

    var t = String(Date.now());
    var rawDetail = 'id=' + sourceId + '&key=' + KEY + '&t=' + t;
    var dj = parse(api('/api/mw-movie/anonymous/video/detail?id=' + encodeURIComponent(sourceId), rawDetail, t)) || {};
    var eps = (dj.data && dj.data.episodeList) || [];
    var ep = eps[idx - 1] || {};
    var nid = String(ep.nid || ep.id || '');
    if (!nid) throw new Error('金牌没找到这一集');

    var t2 = String(Date.now());
    var raw = 'id=' + sourceId + '&nid=' + nid + '&key=' + KEY + '&t=' + t2;
    var body = api('/api/mw-movie/anonymous/v2/video/episode/url?id=' + encodeURIComponent(sourceId) +
      '&nid=' + encodeURIComponent(nid), raw, t2);
    var j = parse(body) || {};
    var list = (j.data && j.data.list) || [];
    var gears = [];
    var seen = {};
    for (var i = 0; i < list.length; i++) {
      var g = list[i] || {};
      var u = String(g.url || '');
      if (!u || u.indexOf('.m3u8') < 0) continue;
      if (seen[u]) continue;
      seen[u] = true;
      var name = clean(g.resolutionName || g.name || '');
      gears.push({
        url: u,
        referer: pickHost() + '/',
        quality: QUALITY[name] || 0,
        rank: RANK[name] || 0,
      });
    }
    if (!gears.length) throw new Error('金牌没给可播的 m3u8');
    gears.sort(function (a, b) { return b.rank - a.rank; });
    var main = gears[0];
    var variants = [];
    for (var k = 1; k < gears.length; k++) {
      variants.push({ url: gears[k].url, referer: gears[k].referer, quality: gears[k].quality });
    }
    return { url: main.url, referer: main.referer, quality: main.quality, variants: variants };
  },
};
