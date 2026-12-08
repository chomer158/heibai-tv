// AGE 动漫：分类、搜索、详情（含资料卡）、分集与播放解析。
var API = 'https://api.agedm.io/v2';
var SITE = 'https://www.agedm.io';
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Safari/537.36';

var CATEGORIES = [
  { id: 'all', name: '全部' },
  { id: 'lianzai', name: '连载' },
  { id: 'wanjie', name: '完结' },
];

// —— 播放兜底：AGE 的地址解不了时，拿番名去 OmoFun 找同一集，取能直接播的 m3u8 ——
var OMOFUN = 'https://omofun.in';

function omofunRequest(url, referer) {
  var response = host.fetch({
    method: 'GET',
    url: url,
    headers: {
      'User-Agent': UA,
      Accept: 'text/html,application/json,*/*',
      Referer: referer || OMOFUN + '/',
    },
    timeoutMs: 20000,
    anyStatus: true,
    limit: 8 * 1024 * 1024,
  });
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
    if (groups[g].indexOf('.m3u8') < 0) continue;
    var parts = groups[g].split('#');
    var pick = parts[Math.min(episodeIndex - 1, parts.length - 1)] || '';
    var u = pick.split('$').pop();
    if (/^https?:\/\//.test(u) && /\.m3u8/.test(u)) return u;
  }
  return '';
}

function request(url, referer, asJson) {
  var response = host.fetch({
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
  if (response.status !== 200) throw new Error('AGE 接口 ' + response.status);
  var body = String(response.body || '');
  if (!asJson) return body;
  var start = body.indexOf('{');
  if (start < 0) throw new Error('AGE 返回的不是 JSON');
  return JSON.parse(body.slice(start));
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

module.exports = {
  source: 'agedm',

  validCategory: function (category) {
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
    var line = pickLine(playlists);
    var list = line ? playlists[line] : [];
    var chapters = [];
    for (var i = 0; i < list.length; i++) {
      var entry = list[i] || [];
      chapters.push({
        id: host.chapterId(sourceId, String(i + 1)),
        source: host.source,
        title: String(entry[0] || (i + 1)),
        index: i + 1,
      });
    }
    var tags = [];
    if (video.area) tags.push(String(video.area));
    if (video.type) tags.push(String(video.type));
    if (video.year) tags.push(String(video.year));
    var drama = dramaOf(sourceId, video.name, video.cover, {
      description: video.intro || '',
      episodes: chapters.length,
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
    var line = pickLine(playlists);
    var entry = line ? (playlists[line] || [])[index - 1] : null;
    if (!entry || !entry[1]) throw new Error('AGE 播放地址缺失');
    var code = String(entry[1]);
    if (/^https?:\/\//.test(code) && /\.m3u8/.test(code)) {
      return { url: code, referer: SITE + '/' };
    }
    // AGE 那层云解析（yyds.wuzhoupai.com）已经解不出来了，返回的都是占位；
    // 别每次播放都去撞它——直接拿番名去 OmoFun 找能播的 m3u8。
    var title = String((data.video && data.video.name) || '');
    var fallback = omofunFind(title, index);
    if (fallback) return { url: fallback, referer: OMOFUN + '/' };
    var ffzy = ffzyFind(title, index);
    if (ffzy) return { url: ffzy, referer: 'http://ffzy.tv/' };
    throw new Error('这部在 OmoFun、非凡都没找到能播的片源；换一部看看');
  },
};
