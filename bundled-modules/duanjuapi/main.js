// 短剧合集：直接对接 MacCMS 采集接口（provide/vod），拿到的就是 m3u8
const primaryRoot = "http://api.wujinapi.me";
const backupRoot = "https://api.guangsuapi.com";
const thirdRoot = "https://360zy.com";
const userAgent = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
const channel = "短剧合集";
const pageSize = 36;

// 分类：id 编码成「接口前缀 + 该接口的分类 id」
const catalog = [
  { id: "w41", name: "短剧" },
  { id: "w62", name: "擦边短剧" },
  { id: "w63", name: "漫剧" },
  { id: "w29", name: "国产动漫" },
  { id: "w30", name: "日韩动漫" },
  { id: "w31", name: "欧美动漫" },
  { id: "j24", name: "极速动漫" },
  { id: "f30", name: "非凡动漫" },
  { id: "g51", name: "擦边短剧B" },
  { id: "g52", name: "AI漫剧B" },
  { id: "z46", name: "爽文短剧" },
];

const apiRoots = { w: primaryRoot, g: backupRoot, z: thirdRoot, j: "http://jszyapi.com", f: "http://ffzy.tv" };
const GENRES = ["穿越", "重生", "甜宠", "战神", "系统", "复仇", "都市", "古装", "逆袭", "总裁"];
const idPattern = /^[a-z][0-9]{1,9}$/;
const itemPattern = /^([a-z])([1-9][0-9]{0,17})$/;

function apiUrl(prefix, params) {
  const root = apiRoots[prefix] || primaryRoot;
  return root + "/api.php/provide/vod/?" + params;
}

function fetchJson(url) {
  const body = host.fetchText({ url, referer: "", userAgent, noCache: true }).body;
  if (!body || body.length < 2) throw new Error("短剧合集接口没有返回内容");
  const start = body.indexOf("{");
  if (start < 0) throw new Error("短剧合集接口返回的不是 JSON");
  return JSON.parse(body.slice(start));
}

function truncate(text, limit) {
  const chars = Array.from(String(text || "").trim());
  return chars.length <= limit ? chars.join("") : chars.slice(0, limit).join("") + "…";
}

function stripTags(value) {
  return String(value || "")
    .replace(/<[^>]*>/g, " ")
    .replace(/&nbsp;/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function playGroups(raw) {
  // vod_play_url 形如「第1集$url#第2集$url」，多线路用 $$$ 分隔，取第一条线路
  return String(raw || "").split("$$$").filter(function (group) {
    return String(group).trim() !== "";
  });
}

function episodeList(raw) {
  const groups = playGroups(raw);
  if (groups.length === 0) return [];
  // 有的站第一条线路是 share 页（不是 m3u8），优先挑带 .m3u8 的那条
  let line = groups[0];
  for (const group of groups) {
    if (String(group).indexOf(".m3u8") >= 0) {
      line = group;
      break;
    }
  }
  const episodes = [];
  const seen = new Set();
  const parts = line.split("#");
  for (let index = 0; index < parts.length; index++) {
    const part = String(parts[index]).trim();
    if (part === "") continue;
    const separator = part.indexOf("$");
    const title = separator >= 0 ? part.slice(0, separator) : "第 " + (index + 1) + " 集";
    let url = separator >= 0 ? part.slice(separator + 1).trim() : part;
    // 极速资源给的是 /play/<hash>，真正的播放列表要补 /index.m3u8
    if (/^https?:\/\/vv\.jisuzyv\.com\/play\/[A-Za-z0-9]+\/?$/i.test(url)) {
      url = url.replace(/\/?$/, "/index.m3u8");
    }
    // 这两个 CDN 的 https 证书链不全，播放器拉流会报 x509；它们 http 能用
    if (/^https:\/\//i.test(url) && /(ppqrrs\.com|jisuzyv\.com)/i.test(url)) {
      url = url.replace(/^https:\/\//i, "http://");
    }
    if (!/^https?:\/\//i.test(url) || seen.has(url)) continue;
    seen.add(url);
    episodes.push({ title: truncate(title || "第 " + (index + 1) + " 集", 64), url });
  }
  return episodes;
}

function toDrama(prefix, row) {
  const sourceId = prefix + String(row.vod_id);
  const cover = String(row.vod_pic || "").trim();
  const remark = stripTags(row.vod_remarks || "");
  return {
    id: host.dramaId(sourceId),
    source: host.source,
    sourceId,
    title: truncate(row.vod_name, 200),
    name: truncate(row.vod_name, 200),
    cover,
    coverUrl: cover,
    channelName: channel,
    categoryName: truncate(row.type_name || "短剧", 32),
    remark,
    badge: remark,
    episodeCount: episodeList(row.vod_play_url).length || undefined,
  };
}

function catalogPage(page, category, query, forcedPrefix) {
  page = Math.max(1, Math.min(100000, Math.floor(page) || 1));
  let prefix = forcedPrefix || "w";
  let typeId = "";
  if (category && idPattern.test(category)) {
    prefix = category.charAt(0);
    typeId = category.slice(1);
  }
  const params = ["ac=detail", "pg=" + page, "pagesize=" + pageSize];
  if (typeId) params.push("t=" + typeId);
  if (query) params.push("wd=" + encodeURIComponent(query));
  let json = fetchJson(apiUrl(prefix, params.join("&")));
  let rows = Array.isArray(json.list) ? json.list : [];
  // 主接口这一页空了就退到备用接口再试一次
  if (rows.length === 0 && prefix === "w") {
    json = fetchJson(apiUrl("g", params.join("&")));
    rows = Array.isArray(json.list) ? json.list : [];
    if (rows.length > 0) prefix = "g";
  }
  const items = rows.map(function (row) {
    return toDrama(prefix, row);
  });
  const pageCount = Number(json.pagecount || json.page || 0);
  return { items, hasMore: pageCount > page };
}

function findRow(prefix, sourceId) {
  const json = fetchJson(apiUrl(prefix, "ac=detail&ids=" + sourceId));
  const rows = Array.isArray(json.list) ? json.list : [];
  for (const row of rows) {
    if (String(row.vod_id) === String(sourceId)) return row;
  }
  return rows[0] || null;
}

// —— 播放线路择优 ——
// 三家接口的 m3u8 挂在不同 CDN 上，速度差很多。先测当前这条，
// 慢（1.5 秒内拿不到清单）才去别的接口找同一部剧同一集，挑响应最快的，
// 这样平时不多花流量，卡的时候才多问两家。
const FAST_ENOUGH_MS = 1500;

function asPlaylist(url) {
  if (!/^https?:\/\//i.test(url)) return "";
  return /\.m3u8(\?|$)/i.test(url) ? url : url.replace(/\/+$/, "") + "/index.m3u8";
}

function probeMs(url) {
  if (!url) return -1;
  const started = Date.now();
  try {
    const res = host.fetchText({ url: url, referer: "", userAgent: userAgent, noCache: true, timeoutMs: 2500 });
    const status = res && typeof res.status === "number" ? res.status : 200;
    if (status >= 400) return -1;
    return Date.now() - started;
  } catch (error) {
    return -1;
  }
}

function altEpisodeUrl(prefix, title, index) {
  try {
    const data = fetchJson(apiUrl(prefix, "ac=detail&wd=" + encodeURIComponent(title)));
    const row = (data.list || [])[0];
    if (!row) return "";
    const episodes = episodeList(row.vod_play_url);
    if (episodes.length === 0) return "";
    const episode = episodes[index] || episodes[episodes.length - 1];
    return asPlaylist(String(episode.url || ""));
  } catch (error) {
    return "";
  }
}

function pickFaster(current, task) {
  const baseMs = probeMs(current);
  if (baseMs >= 0 && baseMs < FAST_ENOUGH_MS) return current;
  const title = String((task.drama && task.drama.name) || "").trim();
  if (!title) return current;
  const index = Math.max(0, ((task.chapter && task.chapter.index) || 1) - 1);
  let best = current;
  let bestMs = baseMs;
  ["w", "g", "z"].forEach(function (prefix) {
    const candidate = altEpisodeUrl(prefix, title, index);
    if (!candidate || candidate === current) return;
    const ms = probeMs(candidate);
    if (ms >= 0 && (bestMs < 0 || ms < bestMs)) {
      best = candidate;
      bestMs = ms;
    }
  });
  return best;
}

module.exports = {
  validCategory(category) {
    return category === "" || idPattern.test(category) || String(category).indexOf("q:") === 0;
  },

  categories() {
    const list = catalog.slice();
    for (const genre of GENRES) list.push({ id: "q:" + genre, name: genre });
    return list;
  },

  catalogPage(page, category) {
    if (typeof category === "string" && category.indexOf("q:") === 0) {
      return catalogPage(page, "", category.slice(2), "g");
    }
    return catalogPage(page, category, "");
  },

  search(page, query) {
    // 主接口的搜索被 Cloudflare 挡着，搜索走备用接口
    return catalogPage(page, "", String(query || ""), "g");
  },

  detail(sourceId) {
    const match = String(sourceId || "").match(itemPattern);
    if (!match) throw new Error("短剧合集条目编号无效");
    const prefix = match[1];
    const vid = match[2];
    const row = findRow(prefix, vid);
    if (!row) throw new Error("短剧合集没有找到这部剧");
    const drama = toDrama(prefix, row);
    const episodes = episodeList(row.vod_play_url);
    if (episodes.length === 0) throw new Error("短剧合集这部剧暂无播放地址");
    const description = truncate(stripTags(row.vod_content || ""), 8000) || truncate(stripTags(row.vod_blurb || ""), 8000);
    drama.desc = description;
    drama.intro = description;
    drama.totalEpisode = episodes.length;
    const chapters = episodes.map(function (episode, index) {
      return {
        id: host.chapterId(sourceId, String(index)),
        source: host.source,
        title: episode.title,
        index: index + 1,
        pageUrl: episode.url,
      };
    });
    return { drama, chapters };
  },

  resolveMedia(task) {
    let url = String((task.chapter && task.chapter.pageUrl) || "");
    if (!/^https?:\/\//i.test(url)) throw new Error("短剧合集播放地址无效，请刷新详情");
    // 备用接口给的是播放页地址，真正的播放列表在它目录下的 index.m3u8
    if (!/\.m3u8(\?|$)/i.test(url)) {
      url = url.replace(/\/+$/, "") + "/index.m3u8";
    }
    return host.prepareWebMedia({ url: pickFaster(url, task), referer: "" }, channel);
  },
};
