// 黄果短剧榜（huangguotop.com）：国内直连就能播的黄果系镜像，走它自己的 JSON 接口
const siteBaseUrl = "https://huangguotop.com";
const userAgent = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
const channel = "黄果短剧";
const idPattern = /^[1-9][0-9]{0,17}$/;

// 题材分类：这个站没有分类接口，用它的搜索接口按题材词自动归类
const GENRES = ["穿越", "重生", "甜宠", "战神", "系统", "复仇", "都市", "古装", "逆袭", "总裁"];

// 直连优先；直连超时/失败再走自家中转（中转出口在服务器，只放行黄果域名）
const relayBase = "https://f.huajijiang.app/ds/relay?u=";
const directTimeoutMs = 9000;
const relayTimeoutMs = 20000;

function apiUrl(path) {
  return siteBaseUrl + path;
}

function relayUrl(target) {
  return relayBase + encodeURIComponent(target);
}

function requestOnce(method, url, referer, body, timeoutMs) {
  const headers = {
    "User-Agent": userAgent,
    Accept: "application/json",
    Referer: referer || siteBaseUrl + "/",
  };
  if (method === "POST") {
    headers["Content-Type"] = "application/json";
    headers["Origin"] = siteBaseUrl;
  }
  const options = {
    method,
    url,
    headers,
    timeoutMs,
    anyStatus: true,
    limit: 8 * 1024 * 1024,
  };
  if (body) options.body = body;
  return host.fetch(options);
}

function parseJsonBody(body, label) {
  const text = String(body || "");
  const start = text.indexOf("{");
  if (start < 0) throw new Error(label + "返回的不是 JSON");
  return JSON.parse(text.slice(start));
}

function requestJson(method, path, referer, body, label) {
  const target = apiUrl(path);
  const fallbackReferer = referer || siteBaseUrl + "/";
  try {
    const direct = requestOnce(method, target, fallbackReferer, body, directTimeoutMs);
    if (direct.status === 200) return parseJsonBody(direct.body, label);
  } catch (err) {
    // 直连挂了，落到下面的中转
  }
  const relayed = requestOnce(method, relayUrl(target), fallbackReferer, body, relayTimeoutMs);
  if (relayed.status !== 200) {
    throw new Error((label === "黄果短剧播放接口" ? "黄果短剧播放接口 " : "黄果短剧接口 ") + relayed.status);
  }
  return parseJsonBody(relayed.body, label);
}

function getJson(path, origin) {
  const json = requestJson("GET", path, origin, "", "黄果短剧接口");
  if (json && json.status === 0 && json.msg) {
    throw new Error("黄果短剧：" + json.msg);
  }
  return json;
}

function postJson(path, referer) {
  const json = requestJson("POST", path, referer, "{}", "黄果短剧播放接口");
  if (!json || json.status !== 1) {
    throw new Error("黄果短剧：" + ((json && json.msg) || "播放接口没给地址"));
  }
  return json;
}

function truncate(text, limit) {
  const chars = Array.from(String(text || "").trim());
  return chars.length <= limit ? chars.join("") : chars.slice(0, limit).join("") + "…";
}

function stripTags(value) {
  return String(value || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
}

function toDrama(row) {
  const id = String(row.id || "");
  const cover = String(row.cover || "").trim();
  const remark = String(row.total_episodes || row.episode_count || "") !== "" ? String(row.total_episodes || row.episode_count) + " 集" : "";
  return {
    id: host.dramaId(id),
    source: host.source,
    sourceId: id,
    title: truncate(row.title, 200),
    name: truncate(row.title, 200),
    cover,
    coverUrl: cover,
    channelName: channel,
    categoryName: "黄果短剧",
    remark,
    badge: remark,
    episodeCount: Number(row.total_episodes || row.episode_count || 0) || undefined,
  };
}

module.exports = {
  validCategory(category) {
    return category === "" || category === "all" || category.indexOf("q:") === 0;
  },

  categories() {
    const list = [{ id: "all", name: "全部" }];
    for (const genre of GENRES) list.push({ id: "q:" + genre, name: genre });
    return list;
  },

  catalogPage(page, category) {
    page = Math.max(1, Math.min(100000, Math.floor(page) || 1));
    const keyword = typeof category === "string" && category.indexOf("q:") === 0 ? category.slice(2) : "";
    const json = getJson(
      keyword === ""
        ? "/api/videos?page=" + page
        : "/api/search?q=" + encodeURIComponent(keyword) + "&page=" + page
    );
    const rows = (json.data && json.data.items) || [];
    const pages = keyword === ""
      ? (json.data && json.data.pagination && json.data.pagination.pages) || page
      : (rows.length >= 20 ? page + 1 : page);
    return { items: rows.map(toDrama), hasMore: pages > page };
  },

  search(page, query) {
    const keyword = String(query || "").trim();
    if (keyword === "") return { items: [], hasMore: false };
    page = Math.max(1, Math.min(100000, Math.floor(page) || 1));
    const json = getJson("/api/search?q=" + encodeURIComponent(keyword) + "&page=" + page);
    const rows = (json.data && (json.data.items || json.data.list)) || [];
    return { items: rows.map(toDrama), hasMore: rows.length >= 20 };
  },

  detail(sourceId) {
    const id = String(sourceId || "");
    if (!idPattern.test(id)) throw new Error("黄果短剧条目编号无效");
    const json = getJson("/api/videos/" + id);
    const data = json.data || {};
    const episodes = Array.isArray(data.episodes) ? data.episodes : [];
    if (episodes.length === 0) throw new Error("黄果短剧这部剧暂无分集");
    const drama = toDrama(data);
    const description = truncate(stripTags(data.description), 8000);
    drama.desc = description;
    drama.intro = description;
    drama.tags = Array.isArray(data.tags) ? data.tags.slice(0, 12) : [];
    drama.totalEpisode = episodes.length;
    const chapters = episodes.map(function (episode) {
      const number = Number(episode.ep_num || 0);
      return {
        id: host.chapterId(id, String(number)),
        source: host.source,
        title: truncate(episode.title || "第 " + number + " 集", 64),
        index: number,
      };
    });
    return { drama, chapters };
  },

  resolveMedia(task) {
    const dramaId = String(task.dramaId || "").split(":").pop();
    const chapterId = String((task.chapter && task.chapter.id) || "");
    const number = Number(chapterId.split(":").pop() || 0);
    if (!idPattern.test(dramaId) || !(number >= 1)) {
      throw new Error("黄果短剧分集信息无效，请刷新详情");
    }
    const referer = siteBaseUrl + "/video/" + dramaId + "/" + number + "/";
    const json = postJson("/api/videos/" + dramaId + "/episodes/" + number + "/playback", referer);
    const streams = (json.data && json.data.streams) || {};
    const clean = (value) => String(value || "").replace(/\\\//g, "/");
    const main = clean(streams.main);
    const hevc = clean(streams.hevc);
    const mainOk = /^https?:\/\//i.test(main);
    const hevcOk = /^https?:\/\//i.test(hevc) && hevc !== main;
    if (!mainOk && !hevcOk) throw new Error("黄果短剧没拿到播放地址");
    const primary = mainOk ? main : hevc;
    // HEVC 那条留着当备用流：卡的时候在画质里切过去。
    const variants = mainOk && hevcOk ? [{ url: hevc, quality: 720, referer }] : [];
    return host.prepareWebMedia({ url: primary, quality: 1080, variants, referer }, channel);
  },
};
