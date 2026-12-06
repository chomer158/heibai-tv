// 黄果短剧榜（huangguotop.com）：国内直连就能播的黄果系镜像，走它自己的 JSON 接口
const siteBaseUrl = "https://huangguotop.com";
const userAgent = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
const channel = "黄果短剧";
const idPattern = /^[1-9][0-9]{0,17}$/;

function apiUrl(path) {
  return siteBaseUrl + path;
}

function getJson(path, origin) {
  const url = apiUrl(path);
  const response = host.fetch({
    method: "GET",
    url,
    headers: {
      "User-Agent": userAgent,
      Accept: "application/json",
      Referer: origin || siteBaseUrl + "/",
    },
    timeoutMs: 25000,
    anyStatus: true,
    limit: 8 * 1024 * 1024,
  });
  if (response.status !== 200) {
    throw new Error("黄果短剧接口 " + response.status);
  }
  const body = String(response.body || "");
  const start = body.indexOf("{");
  if (start < 0) throw new Error("黄果短剧接口返回的不是 JSON");
  const json = JSON.parse(body.slice(start));
  if (json && json.status === 0 && json.msg) {
    throw new Error("黄果短剧：" + json.msg);
  }
  return json;
}

function postJson(path, referer) {
  const response = host.fetch({
    method: "POST",
    url: apiUrl(path),
    body: "{}",
    headers: {
      "User-Agent": userAgent,
      Accept: "application/json",
      "Content-Type": "application/json",
      Origin: siteBaseUrl,
      Referer: referer || siteBaseUrl + "/",
    },
    timeoutMs: 25000,
    anyStatus: true,
    limit: 8 * 1024 * 1024,
  });
  if (response.status !== 200) {
    throw new Error("黄果短剧播放接口 " + response.status);
  }
  const body = String(response.body || "");
  const start = body.indexOf("{");
  if (start < 0) throw new Error("黄果短剧播放接口返回的不是 JSON");
  const json = JSON.parse(body.slice(start));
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
    return category === "" || category === "all";
  },

  categories() {
    return [{ id: "all", name: "黄果短剧" }];
  },

  catalogPage(page, category) {
    page = Math.max(1, Math.min(100000, Math.floor(page) || 1));
    const json = getJson("/api/videos?page=" + page);
    const rows = (json.data && json.data.items) || [];
    const pages = (json.data && json.data.pagination && json.data.pagination.pages) || page;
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
    const url = String(streams.main || streams.hevc || "");
    if (!/^https?:\/\//i.test(url)) throw new Error("黄果短剧没拿到播放地址");
    return host.prepareWebMedia({ url: url.replace(/\\\//g, "/"), referer }, channel);
  },
};
