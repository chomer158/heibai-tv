// OmoFun 动漫：列表、搜索、详情、分集、播放直链。
// 站点是苹果CMS，但 /api.php 接口关掉了，所以这里直接解析页面 + 站内动态播放接口。
var SITE = 'https://omofun.in';
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Safari/537.36';

var CATEGORIES = [
  { id: '', name: '最新' },
  { id: 'anime', name: '日漫' },
  { id: 'movie', name: '剧场' },
  { id: 'year:2025', name: '2025' },
  { id: 'year:2024', name: '2024' }
];

function request(url, referer, asJson) {
  var response = host.fetch({
    method: 'GET',
    url: url,
    headers: {
      'User-Agent': UA,
      Accept: asJson ? 'application/json' : 'text/html,application/xhtml+xml',
      Referer: referer || (SITE + '/')
    },
    timeoutMs: 25000,
    anyStatus: true,
    limit: 8 * 1024 * 1024
  });
  if (response.status !== 200) throw new Error('OmoFun 接口 ' + response.status);
  var body = String(response.body || '');
  if (!asJson) return body;
  var start = body.indexOf('{');
  if (start < 0) throw new Error('OmoFun 返回的不是 JSON');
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

function absolute(url) {
  var value = decodeEntities(url || '').trim();
  if (!value) return '';
  if (value.indexOf('//') === 0) return 'https:' + value;
  if (value.charAt(0) === '/') return SITE + value;
  return value;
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
    tags: info.tags || []
  };
}

function parseList(html) {
  var items = [];
  var seen = {};
  var re = /(<a[^>]*href="\/vod\/detail\/(\d+)\.html"[^>]*>)([\s\S]*?)<\/a>/g;
  var match;
  while ((match = re.exec(html)) !== null) {
    var id = match[2];
    if (seen[id]) continue;
    seen[id] = true;
    var open = match[1];
    var body = match[3];
    var titleMatch = open.match(/title="([^"]*)"/);
    var name = titleMatch ? decodeEntities(titleMatch[1]) : '';
    if (!name) {
      var altMatch = body.match(/<img[^>]*alt="([^"]*)"/);
      if (altMatch) name = decodeEntities(altMatch[1]);
    }
    if (!name) {
      var fallbackTitle = body.match(
        /(?:module-poster-item-title|module-card-item-title)[\s\S]*?<\/a>\s*([^<]{1,60})</
      );
      if (fallbackTitle) name = decodeEntities(fallbackTitle[1]);
    }
    var coverMatch = body.match(/data-original="([^"]+)"/);
    items.push(dramaOf(
      id,
      name || ('OmoFun ' + id),
      coverMatch ? absolute(coverMatch[1]) : ''
    ));
  }
  return items;
}

function parseDetail(html, sourceId) {
  var title = '';
  var titleMatch = html.match(/<title>([\s\S]*?)<\/title>/);
  if (titleMatch) {
    title = decodeEntities(titleMatch[1]).replace(/详情介绍[\s\S]*$/, '').trim();
  }
  var h1 = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/);
  if (h1) {
    var h1Text = decodeEntities(h1[1].replace(/<[^>]+>/g, '')).trim();
    if (h1Text) title = h1Text;
  }

  var cover = '';
  var og = html.match(/property="og:image"\s+content="([^"]+)"/);
  if (!og) og = html.match(/content="([^"]+)"\s+property="og:image"/);
  if (og) cover = absolute(og[1]);
  if (!cover) {
    var posterMatch = html.match(/module-info-poster[\s\S]*?<img[^>]*>/);
    if (posterMatch) {
      var posterImg = posterMatch[0].match(/(?:data-original|src)="([^"]+)"/);
      if (posterImg) cover = absolute(posterImg[1]);
    }
  }
  if (!cover) {
    var coverMatch = html.match(/data-original="([^"]+)"/);
    if (coverMatch) cover = absolute(coverMatch[1]);
  }

  var intro = '';
  var introMatch = html.match(/module-info-introduction-content[\s\S]*?<p>([\s\S]*?)<\/p>/);
  if (introMatch) {
    intro = decodeEntities(introMatch[1].replace(/<[^>]+>/g, '')).trim();
  }

  var slugs = [];
  var seen = {};
  var playRe = /\/vod\/play\/(\d+)\/([A-Za-z0-9_]+)\.html/g;
  var playMatch;
  while ((playMatch = playRe.exec(html)) !== null) {
    if (playMatch[1] !== sourceId) continue;
    var slug = playMatch[2];
    if (seen[slug]) continue;
    seen[slug] = true;
    slugs.push(slug);
  }
  slugs.sort(function (left, right) {
    var leftEp = /^ep(\d+)$/.exec(left);
    var rightEp = /^ep(\d+)$/.exec(right);
    var leftValue = leftEp ? parseInt(leftEp[1], 10) : 999999;
    var rightValue = rightEp ? parseInt(rightEp[1], 10) : 999999;
    return leftValue - rightValue;
  });

  var chapters = [];
  for (var i = 0; i < slugs.length; i++) {
    var current = slugs[i];
    var ep = /^ep(\d+)$/.exec(current);
    chapters.push({
      id: host.chapterId(sourceId, current),
      source: host.source,
      title: ep ? ('第' + ep[1] + '集') : (current === 'movie' ? '正片' : current),
      index: i + 1
    });
  }

  var drama = dramaOf(sourceId, title, cover, {
    description: intro,
    episodes: chapters.length
  });
  return { drama: drama, chapters: chapters };
}

function pickPlay(plays) {
  var best = '';
  var bestScore = -1;
  for (var i = 0; i < plays.length; i++) {
    var url = String((plays[i] && plays[i].play_data) || '');
    if (!/^https?:\/\/[^"']+\.m3u8/.test(url)) continue;
    var score = 0;
    if (url.indexOf('https://') === 0) score += 2;
    if (!/^https?:\/\/\d+\.\d+\.\d+\.\d+/.test(url)) score += 1;
    if (score > bestScore) {
      bestScore = score;
      best = url;
    }
  }
  return best;
}

module.exports = {
  source: 'omofun',

  validCategory: function (category) {
    var key = String(category || '');
    return key === '' || key === 'anime' || key === 'movie' || key.indexOf('year:') === 0;
  },

  categories: function () {
    return CATEGORIES;
  },

  catalogPage: function (page, category) {
    var p = page || 1;
    var key = String(category || '');
    var url;
    if (key.indexOf('year:') === 0) {
      url = SITE + '/vod/show/anime.html?year=' + encodeURIComponent(key.slice(5)) + '&page=' + p;
    } else if (key === 'movie') {
      url = SITE + '/vod/type/movie.html?page=' + p;
    } else if (key === 'anime') {
      url = SITE + '/vod/type/anime.html?page=' + p;
    } else {
      url = SITE + '/vod/show/anime.html?page=' + p;
    }
    var items = parseList(request(url, SITE + '/', false));
    return { items: items, hasMore: items.length >= 20 };
  },

  search: function (page, query) {
    var q = String(query || '').trim();
    if (!q) return { items: [], hasMore: false };
    var url = SITE + '/vod/search.html?wd=' + encodeURIComponent(q) + '&page=' + (page || 1);
    var items = parseList(request(url, SITE + '/', false));
    return { items: items, hasMore: items.length >= 20 };
  },

  detail: function (sourceId) {
    var html = request(
      SITE + '/vod/detail/' + encodeURIComponent(sourceId) + '.html',
      SITE + '/',
      false
    );
    return parseDetail(html, String(sourceId));
  },

  resolveMedia: function (task) {
    var dramaId = String((task && task.dramaId) || '');
    var sourceId = dramaId.split(':').pop();
    var chapterId = String((task && task.chapter && task.chapter.id) || '');
    var slug = chapterId.split(':').pop();
    if (!sourceId || !slug) throw new Error('OmoFun 分集信息无效');
    var data = request(
      SITE + '/_dyn_plays/' + encodeURIComponent(sourceId) + '/' + encodeURIComponent(slug),
      SITE + '/',
      true
    );
    var url = pickPlay(data.video_plays || []);
    if (!url) throw new Error('OmoFun 播放地址缺失');
    return { url: url, referer: SITE + '/' };
  }
};
