// AGE动漫（www.agedm.io）站源。
// 分类走站内目录页，搜索/详情走站内移动接口，播放地址从云解析页里取 m3u8。

var SITE = 'https://www.agedm.io';
var API = 'https://api.agedm.io/v2';
var RESOLVE_ZJ = 'https://m3u8.wuzhoupai.com:8443/?url=';
var RESOLVE_VIP = 'https://yyds.wuzhoupai.com:8443/?url=';
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';

var categories = [
  { id: 'all', name: '全部' },
  { id: 'airing', name: '连载' },
  { id: 'finished', name: '完结' },
  { id: 'movie', name: '剧场版' },
  { id: 'ova', name: 'OVA' },
  { id: 'jp', name: '日本' },
  { id: 'cn', name: '中国' },
  { id: 'us', name: '欧美' },
];

function validCategory(category) {
  return category === '' || categories.some(function (entry) { return entry.id === category; });
}

function catalogPath(category, page) {
  var p = page || 1;
  switch (category) {
    case 'airing':
      return 'all-all-all-all-all-time-' + p + '-all-all-' + encodeURIComponent('连载');
    case 'finished':
      return 'all-all-all-all-all-time-' + p + '-all-all-' + encodeURIComponent('完结');
    case 'movie':
      return encodeURIComponent('剧场版') + '-all-all-all-all-time-' + p;
    case 'ova':
      return 'OVA-all-all-all-all-time-' + p;
    case 'jp':
      return 'all-all-all-all-all-time-' + p + '-' + encodeURIComponent('日本') + '-all-all';
    case 'cn':
      return 'all-all-all-all-all-time-' + p + '-' + encodeURIComponent('中国') + '-all-all';
    case 'us':
      return 'all-all-all-all-all-time-' + p + '-' + encodeURIComponent('欧美') + '-all-all';
    default:
      return 'all-all-all-all-all-time-' + p;
  }
}

function fetchText(url, referer) {
  var response = host.fetchText({ url: url, referer: referer || SITE + '/' });
  return response && response.body ? response.body : '';
}

function decodeEntities(text) {
  return String(text || '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');
}

function dramaOf(id, title, cover, extra) {
  var name = decodeEntities(title || '').trim();
  var drama = {
    id: host.dramaId(String(id)),
    source: host.source,
    sourceId: String(id),
    title: name,
    name: name,
    cover: cover || '',
    desc: (extra && extra.desc) || '',
    intro: (extra && extra.intro) || '',
    totalEpisode: (extra && extra.totalEpisode) || 0,
  };
  return drama;
}

function parseCatalog(html) {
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
      { desc: statusMatch ? decodeEntities(statusMatch[1]).trim() : '' }
    ));
  }
  return items;
}

function apiDetail(sourceId) {
  var url = API + '/detail/' + encodeURIComponent(sourceId);
  var body = fetchText(url, 'https://m.agedm.io/');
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

function parseM3u8(html) {
  var match = String(html || '').match(/https?:\/\/[^"'\s<>]+\.m3u8[^"'\s<>]*/);
  return match ? match[0] : '';
}

module.exports = {
  validCategory: validCategory,

  categories: function () {
    return categories;
  },

  catalogPage: function (page, category) {
    if (!validCategory(category)) {
      throw new Error('AGE 没有分类 ' + category);
    }
    var key = category || 'all';
    var url = SITE + '/catalog/' + catalogPath(key, page);
    var html = fetchText(url);
    var items = parseCatalog(html);
    return { items: items, hasMore: items.length > 0 };
  },

  search: function (page, query) {
    var text = String(query || '').trim();
    if (!text) return { items: [], hasMore: false };
    var url = API + '/search?page=' + (page || 1) + '&query=' + encodeURIComponent(text);
    var body = fetchText(url, 'https://m.agedm.io/');
    var data = body ? JSON.parse(body) : null;
    var videos = data && data.data && data.data.videos ? data.data.videos : [];
    var items = videos.map(function (video) {
      return dramaOf(video.id, video.name, video.cover, {
        desc: (video.type || '') + ' · ' + (video.status || ''),
        intro: video.intro || '',
      });
    });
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
      var label = entry[0] || String(i + 1);
      chapters.push({
        id: String(sourceId) + '|' + line + '|' + i,
        source: host.source,
        title: label,
        currentEpisode: i + 1,
      });
    }
    var drama = dramaOf(sourceId, video.name, video.cover, {
      desc: (video.type || '') + ' · ' + (video.status || ''),
      intro: video.intro || '',
      totalEpisode: chapters.length,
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
    var lines = [line];
    var fallback = ['bfzym3u8', 'wjm3u8', 'hnm3u8', 'ffm3u8', 'xigua'];
    for (var i = 0; i < fallback.length; i++) {
      if (fallback[i] !== line) lines.push(fallback[i]);
    }
    for (var j = 0; j < lines.length; j++) {
      var list = playlists[lines[j]] || [];
      if (!list[index]) continue;
      var code = list[index][1];
      var html = fetchText(RESOLVE_ZJ + code, SITE + '/');
      var url = parseM3u8(html);
      if (!url) {
        html = fetchText(RESOLVE_VIP + code, SITE + '/');
        url = parseM3u8(html);
      }
      if (url) return { url: url, referer: SITE + '/', durationMs: 0 };
    }
    throw new Error('AGE 播放地址解析失败');
  },
};
