// AGE 动漫：分类、搜索、详情（含资料卡）、分集与播放解析。
var API = 'https://api.agedm.io/v2';
var SITE = 'https://www.agedm.io';
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Safari/537.36';

var CATEGORIES = [
  { id: 'all', name: '全部' },
  { id: 'lianzai', name: '连载' },
  { id: 'wanjie', name: '完结' },
];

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
  source: 'agedm2',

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
    var resolvers = [
      'https://yyds.wuzhoupai.com:8443/?url=' + encodeURIComponent(code),
      'https://m3u8.wuzhoupai.com:8443/?url=' + encodeURIComponent(code),
    ];
    for (var i = 0; i < resolvers.length; i++) {
      var body = request(resolvers[i], SITE + '/', false);
      var found = String(body || '').match(/https?:\/\/[^"'\s<>]+\.m3u8[^"'\s<>]*/);
      if (found) return { url: found[0], referer: SITE + '/' };
    }
    throw new Error('AGE 的播放地址是加密的，App 里解不了；换别的源看这部吧');
  },
};
