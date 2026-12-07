// AGE 动漫：分类、搜索、详情（含资料卡）、分集与播放解析。
var API = 'https://api.agedm.io/v2';
var SITE = 'https://www.agedm.io';
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Safari/537.36';

var categories = [
  { id: 'all', name: '全部' },
  { id: 'lianzai', name: '连载' },
  { id: 'wanjie', name: '完结' },
];

function fetchText(url, referer) {
  return host.fetchText({
    url: url,
    referer: referer || SITE + '/',
    headers: { 'user-agent': UA },
  });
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
  var body = fetchText(API + '/detail/' + encodeURIComponent(sourceId), 'https://m.agedm.io/');
  if (!body) throw new Error('AGE 详情为空');
  return JSON.parse(body);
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
  categories: function () {
    return categories;
  },

  catalog: function (category, page) {
    var p = page || 1;
    if (category === 'lianzai' || category === 'wanjie') {
      var html = fetchText(
        SITE + '/catalog/all-all-all-all-all-' + category + '-' + p,
        SITE + '/'
      );
      var list = parseCatalogHtml(html);
      return { items: list, hasMore: list.length >= 20 };
    }
    var body = fetchText(API + '/catalog?page=' + p, 'https://m.agedm.io/');
    var data = JSON.parse(body);
    var items = fromVideos(data.videos || []);
    return { items: items, hasMore: items.length >= 20 };
  },

  search: function (keyword, page) {
    var url = API + '/search?page=' + (page || 1) + '&query=' + encodeURIComponent(keyword || '');
    var data = JSON.parse(fetchText(url, 'https://m.agedm.io/'));
    var rows = data.data || data.list || [];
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
      var entry = list[i];
      chapters.push({
        id: String(sourceId) + '|' + line + '|' + i,
        source: host.source,
        title: entry[0] || String(i + 1),
        currentEpisode: i + 1,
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
    var chapterId = task && task.chapter && task.chapter.id ? String(task.chapter.id) : '';
    var parts = chapterId.split('|');
    if (parts.length < 3) throw new Error('AGE 分集信息无效');
    var sourceId = parts[0];
    var line = parts[1];
    var index = parseInt(parts[2], 10) || 0;
    var data = apiDetail(sourceId);
    var playlists = (data.video && data.video.playlists) || {};
    var entry = (playlists[line] || [])[index];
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
      var body = fetchText(resolvers[i], SITE + '/');
      var found = String(body || '').match(/https?:\/\/[^"'\s<>]+\.m3u8[^"'\s<>]*/);
      if (found) return { url: found[0], referer: SITE + '/' };
    }
    throw new Error('AGE 播放解析失败');
  },
};
