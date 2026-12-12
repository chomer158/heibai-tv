/*
 * 91短剧：列表接口、详情页选集与播放接口都按站点当前公开页面解析。
 * 播放地址带时效签名，每次播放都重新请求指定分集，不缓存媒体地址。
 * 站点协议与 HentaiPark 的 drama91 插件一致（/api/list/fragment + /api/videos/<id>/episodes/<ep>/playback）。
 */
var siteBaseUrl = "https://91crdjai.com";
const PROXY_PAGE = "https://f.huajijiang.app/ds/page?u=";
const PROXY_RELAY = "https://f.huajijiang.app/ds/relay?u=";
const userAgent = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
const channel = "91短剧";

// 2026-12-12：站方有地址发布页（91aicrdj.github.io/publish.js），里面写着永久地址
// 和一组「随机子域名镜像」（thu.kqxejzhv.cc 这种）。主域名换掉时，这里能自己找回来。
const PUBLISH_PAGES = [
  "https://91aicrdj.github.io/publish.js",
  "https://91crdjai.pages.dev/publish.js",
];
const FOREVER_BASES = ["https://91crdjai.com", "https://aicrdj11.com"];
const MIRROR_BASES = ["kqxejzhv.cc", "sqopbobby.cc", "euwcxxfd.cc"];
const MIRROR_SUBS = ["thu", "pku", "fdu", "sjtu", "zju", "nju", "xmu"];

var siteResolved = false;

function siteCandidate(url) {
  return url.replace(/\/+$/, "");
}

function siteWorks(base) {
  try {
    const probe = host.fetch({
      method: "GET",
      url: base + "/duanju/",
      headers: { "User-Agent": userAgent },
      limit: 2 << 20,
      timeoutMs: 3500,
      followRedirects: true,
      anyStatus: true,
    });
    if (!probe || probe.status < 200 || probe.status >= 300 || !probe.body) return false;
    return pageLooksOk(String(probe.body));
  } catch (error) {
    return false;
  }
}

function publishCandidates() {
  const list = [];
  for (let index = 0; index < PUBLISH_PAGES.length; index++) {
    let text = "";
    try {
      const reply = host.fetch({
        method: "GET",
        url: PUBLISH_PAGES[index],
        headers: { "User-Agent": userAgent },
        limit: 1 << 20,
        timeoutMs: 4500,
        followRedirects: true,
        anyStatus: true,
      });
      text = reply && reply.body ? String(reply.body) : "";
    } catch (error) {
      text = "";
    }
    if (!text) continue;
    const urls = text.match(/https?:\/\/[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\/?/g) || [];
    for (let i = 0; i < urls.length; i++) {
      const u = siteCandidate(urls[i]);
      if (/91crdjai\.com|aicrdj11\.com|aicrdj\.co|pages\.dev|github\.io/.test(u)) list.push(u);
    }
    const bases = text.match(/'[a-z0-9\-]{4,}\.(?:cc|com|net)'/g) || [];
    for (let i = 0; i < bases.length; i++) {
      const base = bases[i].replace(/'/g, "");
      list.push("https://" + MIRROR_SUBS[0] + "." + base);
    }
  }
  return list;
}

function resolveSiteBase() {
  if (siteResolved) return siteBaseUrl;
  siteResolved = true;
  const candidates = [];
  function push(url) {
    const u = siteCandidate(url);
    if (u && candidates.indexOf(u) < 0) candidates.push(u);
  }
  push(siteBaseUrl);
  for (let i = 0; i < FOREVER_BASES.length; i++) push(FOREVER_BASES[i]);
  const discovered = publishCandidates();
  for (let i = 0; i < discovered.length; i++) push(discovered[i]);
  for (let i = 0; i < MIRROR_BASES.length; i++) push("https://" + MIRROR_SUBS[0] + "." + MIRROR_BASES[i]);
  for (let i = 0; i < candidates.length; i++) {
    if (siteWorks(candidates[i])) {
      siteBaseUrl = candidates[i];
      return siteBaseUrl;
    }
  }
  return siteBaseUrl;
}


const CATEGORIES = [
  { id: "duanju", name: "成人短剧", route: "duanju" },
  { id: "manju", name: "成人漫剧", route: "dongman-sm" },
  { id: "zhenrenju", name: "真人剧", route: "zhibo-huifang" },
  { id: "shipin", name: "成人视频", route: "videos" },
];
const TYPE_NAMES = { duanju: "成人短剧", manju: "成人漫剧", zhenrenju: "真人剧", shipin: "成人视频" };

const workIdPattern = /^(duanju|manju|zhenrenju|shipin)\/[1-9]\d*$/;
const cardPathPattern = /^\/(duanju|manju|zhenrenju|shipin)\/([1-9]\d*)(?:-[^/?#]*)?\/$/;

function firstNonEmpty() {
  for (let index = 0; index < arguments.length; index++) {
    const value = arguments[index];
    if (typeof value === "string" && value.trim() !== "") {
      return value.trim();
    }
  }
  return "";
}

function htmlTree(body) {
  if (body.length > 4 << 20) {
    throw new Error("91短剧页面过大");
  }
  const root = host.parseHtml(body);
  const pending = [root];
  while (pending.length > 0) {
    const node = pending.pop();
    for (const child of node.children || []) {
      child.parent = node;
      pending.push(child);
    }
  }
  return root;
}

function htmlNodes(root, match) {
  const found = [];
  if (!root) {
    return found;
  }
  const pending = [root];
  while (pending.length > 0) {
    const node = pending.pop();
    if (match(node)) {
      found.push(node);
    }
    const children = node.children || [];
    for (let index = children.length - 1; index >= 0; index--) {
      pending.push(children[index]);
    }
  }
  return found;
}

function htmlAttr(node, name) {
  return node && node.attrs && typeof node.attrs[name] === "string" ? node.attrs[name] : "";
}

function htmlClass(node, name) {
  return htmlAttr(node, "class").split(/\s+/).includes(name);
}

function htmlFirstClass(root, name) {
  return htmlNodes(root, (node) => htmlClass(node, name))[0] || null;
}

function htmlText(root) {
  if (!root) {
    return "";
  }
  const parts = [];
  for (const node of htmlNodes(root, (node) => node.tag === undefined && typeof node.text === "string")) {
    if (node.parent && (node.parent.tag === "script" || node.parent.tag === "style")) {
      continue;
    }
    parts.push(node.text);
  }
  return parts.join(" ").split(/\s+/).filter((part) => part !== "").join(" ");
}

function tagged(name) {
  return (node) => node.tag === name;
}

function absolute(base, raw) {
  raw = String(raw || "").trim();
  if (raw === "" || raw.indexOf("data:") === 0) {
    return "";
  }
  try {
    const url = host.resolveUrl(base, raw);
    return url ? String(url).replace(/^http:/, "https:") : "";
  } catch (error) {
    return "";
  }
}

function pageLooksOk(body) {
  return body.indexOf('class="card"') >= 0 || body.indexOf('detail-title') >= 0;
}

function fetchPage(address) {
  let body = "";
  resolveSiteBase();
  const originMatch = address.match(/^https?:\/\/[^\/]+/);
  if (originMatch && originMatch[0] !== siteBaseUrl) {
    address = siteBaseUrl + address.slice(originMatch[0].length);
  }
  const pageUrl = address;
  // 2026-12-12：改成「先中转」。手机直连 91 经常要等到超时才回落，列表/详情会卡好几秒；
  // 服务器到站方是通的，先走中转反而更快更稳。中转失败再退回直连。
  try {
    const proxied = host.fetchText({
      url: PROXY_PAGE + encodeURIComponent(address),
      referer: "https://f.huajijiang.app/",
      userAgent: userAgent,
    });
    body = proxied && proxied.body ? String(proxied.body) : "";
  } catch (error) {
    body = "";
  }
  if (!pageLooksOk(body)) {
    try {
      const direct = host.fetchText({ url: address, referer: siteBaseUrl + "/", userAgent: userAgent });
      body = direct && direct.body ? String(direct.body) : "";
    } catch (error) {
      body = "";
    }
  }
  return { document: htmlTree(body), pageUrl: pageUrl };
}

function apiReply(text) {
  let reply;
  try {
    reply = JSON.parse(text);
  } catch (error) {
    throw new Error("91短剧接口返回格式无效");
  }
  if (reply === null || typeof reply !== "object" || Array.isArray(reply)) {
    throw new Error("91短剧接口返回格式无效");
  }
  if (reply.status === 1) {
    return reply.data === undefined ? null : reply.data;
  }
  // 新版播放接口直接回 {data:{...}}，不再带 status 字段。
  if (reply.status === undefined && reply.data !== undefined) {
    return reply.data;
  }
  throw new Error("91短剧接口返回失败：" + firstNonEmpty(reply.msg, "未知错误"));
}

function publicCall(method, path, body) {
  resolveSiteBase();
  const headers = {
    "User-Agent": userAgent,
    Accept: "application/json, text/plain, */*",
    Referer: siteBaseUrl + "/",
  };
  if (body !== undefined) {
    headers["Content-Type"] = "application/json";
    headers["Origin"] = siteBaseUrl;
  }
  // 2026-12-12：先走服务器中转（手机直连 91 多半要等超时才回落，接口一慢就是好几秒）；
  // 中转失败再用直连补一次，超时也压到 4 秒，不让用户干等。
  let response = null;
  try {
    response = host.fetch({
      method: method,
      url: PROXY_RELAY + encodeURIComponent(siteBaseUrl + path),
      headers: { "User-Agent": userAgent, Accept: "application/json, text/plain, */*", "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      limit: 8 << 20,
      timeoutMs: 12000,
      anyStatus: true,
    });
  } catch (error) {
    response = null;
  }
  if (!response || response.status < 200 || response.status >= 300) {
    try {
      response = host.fetch({
        method: method,
        url: siteBaseUrl + path,
        headers: headers,
        body: body === undefined ? undefined : JSON.stringify(body),
        limit: 8 << 20,
        timeoutMs: 4000,
        followRedirects: true,
        anyStatus: true,
      });
    } catch (error) {
      response = null;
    }
  }
  if (!response) {
    throw new Error("91短剧接口连接失败");
  }
  if (response.status < 200 || response.status >= 300) {
    throw new Error("91短剧接口请求失败：HTTP " + response.status);
  }
  return apiReply(response.body);
}

function normalizeMediaUrl(pageUrl, raw) {
  raw = String(raw || "").trim();
  if (raw === "") {
    return "";
  }
  let url = raw;
  try {
    url = host.resolveUrl(pageUrl, raw);
  } catch (error) {
    url = raw;
  }
  const lower = String(url).toLowerCase();
  if (lower.indexOf(".m3u8") < 0 && lower.indexOf(".mp4") < 0) {
    return "";
  }
  return String(url);
}

function findCategory(category) {
  const id = String(category || "").trim();
  if (id === "") {
    return CATEGORIES[0];
  }
  for (const entry of CATEGORIES) {
    if (entry.id === id) {
      return entry;
    }
  }
  throw new Error("91短剧分类无效");
}

function parseCard(anchor, pageUrl, category) {
  const match = cardPathPattern.exec(htmlAttr(anchor, "href"));
  if (!match) {
    return null;
  }
  const type = match[1];
  const numeric = match[2];
  const title = htmlText(htmlNodes(anchor, tagged("h3"))[0]);
  if (title === "") {
    return null;
  }
  const cover = absolute(pageUrl, htmlAttr(htmlFirstClass(anchor, "p-img"), "data-src") || htmlAttr(htmlFirstClass(anchor, "p-img"), "src"));
  if (cover === "") {
    return null;
  }
  const epsText = htmlText(htmlFirstClass(anchor, "eps-flag"));
  const epsMatch = /(\d+)\s*集/.exec(epsText);
  const score = parseFloat(htmlText(htmlFirstClass(anchor, "score")).replace("★", ""));
  const metaText = htmlText(htmlFirstClass(anchor, "meta"));
  const drama = {
    id: host.dramaId(type + "/" + numeric),
    source: host.source,
    sourceId: type + "/" + numeric,
    title: title,
    name: title,
    cover: cover,
    coverUrl: cover,
    channelName: channel,
    categoryName: category || TYPE_NAMES[type] || "",
    remark: epsText,
  };
  if (epsMatch) {
    drama.totalEpisode = String(Number(epsMatch[1]));
    drama.episodeCount = String(Number(epsMatch[1]));
  }
  if (score > 0) {
    drama.score = String(score);
  }
  const viewsMatch = /([0-9.]+\s*[万wW]?)\s*热度/.exec(metaText);
  if (viewsMatch) {
    drama.views = viewsMatch[1] + "热度";
  }
  return drama;
}

function parseCards(root, pageUrl, category) {
  const items = [];
  const seen = {};
  if (!root) {
    return items;
  }
  for (const anchor of htmlNodes(root, (node) => node.tag === "a" && htmlClass(node, "card"))) {
    const drama = parseCard(anchor, pageUrl, category);
    if (drama === null || seen[drama.sourceId]) {
      continue;
    }
    seen[drama.sourceId] = true;
    items.push(drama);
  }
  return items;
}

function pageInfo(document, page) {
  const pager = htmlNodes(document, (node) => htmlClass(node, "pager"))[0];
  if (!pager) {
    return { hasNext: false };
  }
  const pages = parseInt(htmlAttr(pager, "data-pages"), 10);
  return { hasNext: pages > 0 && page < pages };
}

function parseEpisodes(document, type, numeric) {
  const grid = htmlFirstClass(document, "ep-grid");
  const chapters = [];
  const seen = {};
  if (!grid) {
    return chapters;
  }
  const pattern = new RegExp("^/" + type + "/" + numeric + "(?:-[^/?#]*)?/([1-9]\\d*)/$");
  for (const anchor of htmlNodes(grid, tagged("a"))) {
    const match = pattern.exec(htmlAttr(anchor, "href"));
    if (!match) {
      continue;
    }
    const episode = match[1];
    if (seen[episode]) {
      continue;
    }
    seen[episode] = true;
    chapters.push({
      id: host.chapterId(type + "/" + numeric, "ep-" + episode),
      source: host.source,
      title: "第" + episode + "集",
      currentEpisode: Number(episode),
      pageUrl: siteBaseUrl + "/" + type + "/" + numeric + "/" + episode + "/",
    });
  }
  chapters.sort((left, right) => left.currentEpisode - right.currentEpisode);
  return chapters;
}

function chapterEpisode(chapter, fallback) {
  const current = chapter ? chapter.currentEpisode : undefined;
  if (Number.isInteger(current) && current > 0) {
    return current;
  }
  if (typeof current === "string") {
    const match = /(\d+)/.exec(current);
    if (match) {
      return parseInt(match[1], 10);
    }
  }
  const title = chapter && chapter.title ? String(chapter.title) : "";
  const titleMatch = /(\d+)/.exec(title);
  if (titleMatch) {
    return parseInt(titleMatch[1], 10);
  }
  return fallback > 0 ? fallback : 1;
}

function validCategory(category) {
  const id = String(category || "");
  if (id === "") {
    return true;
  }
  for (const entry of CATEGORIES) {
    if (entry.id === id) {
      return true;
    }
  }
  return false;
}

module.exports = {
  validCategory: validCategory,

  categories() {
    return CATEGORIES.map((entry) => ({ id: entry.id, name: entry.name }));
  },

  catalogPage(page, category) {
    page = Number(page);
    if (!(page >= 1)) {
      throw new Error("91短剧页码无效");
    }
    const entry = findCategory(category);
    // 2026-12 改版后 /api/list/fragment 只回广告 HTML；列表改从服务端渲染的分类页解析。
    // 分类页路径用 id（/duanju/、/manju/、/zhenrenju/、/shipin/），route 是旧接口的 key。
    const path = "/" + entry.id + "/" + (page > 1 ? "page/" + page + "/" : "");
    const fetched = fetchPage(siteBaseUrl + path);
    const main = htmlNodes(fetched.document, tagged("main"))[0] || fetched.document;
    const grid = htmlNodes(main, (node) => node.tag === "div" && htmlClass(node, "grid"))[0] || htmlFirstClass(main, "grid");
    if (!grid) {
      throw new Error("91短剧列表解析失败");
    }
    return {
      items: parseCards(grid, fetched.pageUrl, entry.name),
      hasMore: pageInfo(fetched.document, page).hasNext,
    };
  },

  search(page, query) {
    page = Number(page);
    if (!(page >= 1)) {
      throw new Error("91短剧页码无效");
    }
    query = String(query || "").trim();
    if (query === "") {
      return { items: [], hasMore: false };
    }
    const path = "/search/" + encodeURIComponent(query) + "/" + (page > 1 ? page + "/" : "");
    const fetched = fetchPage(siteBaseUrl + path);
    const main = htmlNodes(fetched.document, tagged("main"))[0] || fetched.document;
    const grid = htmlNodes(main, (node) => node.tag === "div" && htmlClass(node, "grid"))[0] || htmlFirstClass(main, "grid");
    return {
      items: parseCards(grid || main, fetched.pageUrl, ""),
      hasMore: pageInfo(fetched.document, page).hasNext,
    };
  },

  detail(sourceId) {
    sourceId = String(sourceId || "").trim();
    if (!workIdPattern.test(sourceId)) {
      throw new Error("91短剧剧集 ID 无效");
    }
    const parts = sourceId.split("/");
    const type = parts[0];
    const numeric = parts[1];
    const fetched = fetchPage(siteBaseUrl + "/" + sourceId + "/");
    const document = fetched.document;
    const title = htmlText(htmlFirstClass(document, "detail-title"));
    if (title === "") {
      throw new Error("91短剧详情解析失败");
    }
    const poster = htmlFirstClass(document, "d-poster");
    const cover = absolute(fetched.pageUrl, htmlAttr(htmlFirstClass(poster, "p-img"), "data-src") || htmlAttr(htmlFirstClass(poster, "p-img"), "src"));
    const intro = htmlNodes(document, (node) => htmlAttr(node, "id") === "viBody")[0];
    const description = htmlText(intro);
    const tags = [];
    const tagRoot = htmlFirstClass(document, "d-tags");
    if (tagRoot) {
      for (const anchor of htmlNodes(tagRoot, tagged("a"))) {
        const name = htmlText(anchor);
        if (name !== "" && tags.indexOf(name) < 0) {
          tags.push(name);
        }
      }
    }
    const meta = {};
    const dl = htmlFirstClass(document, "work-meta");
    if (dl) {
      for (const row of htmlNodes(dl, tagged("div"))) {
        const key = htmlText(htmlNodes(row, tagged("dt"))[0]);
        const value = htmlText(htmlNodes(row, tagged("dd"))[0]);
        if (key !== "" && value !== "") {
          meta[key] = value;
        }
      }
    }
    const chapters = parseEpisodes(document, type, numeric);
    const rating = parseFloat(htmlText(htmlFirstClass(document, "rv")).replace("★", ""));
    const drama = {
      id: host.dramaId(sourceId),
      source: host.source,
      sourceId: sourceId,
      title: title,
      name: title,
      desc: description,
      intro: description,
      cover: cover,
      coverUrl: cover,
      channelName: channel,
      categoryName: TYPE_NAMES[type] || "",
    };
    if (chapters.length) {
      drama.totalEpisode = String(chapters.length);
      drama.episodeCount = String(chapters.length);
    }
    if (meta["热度"]) {
      drama.views = meta["热度"] + "热度";
    }
    if (meta["发布"]) {
      drama.onlineDate = meta["发布"];
    }
    if (rating > 0) {
      drama.score = String(rating);
    }
    if (tags.length) {
      drama.tags = tags;
    }
    return { drama: drama, chapters: chapters };
  },

  resolveMedia(task) {
    const dramaId = String(task.dramaId || "").trim();
    const separator = dramaId.indexOf(":");
    const sourceId = separator < 0 ? "" : dramaId.slice(separator + 1).trim();
    if (!workIdPattern.test(sourceId)) {
      throw new Error("91短剧集信息无效");
    }
    const numeric = sourceId.split("/")[1];
    const episode = chapterEpisode(task.chapter, task.index);
    const data = publicCall("POST", "/api/videos/" + numeric + "/episodes/" + episode + "/playback", {});
    const streams = data && data.streams ? data.streams : null;
    const raw = streams ? firstNonEmpty(streams.main, streams.hevc) : "";
    const url = normalizeMediaUrl(siteBaseUrl + "/", raw);
    if (url === "") {
      throw new Error("91短剧播放地址无效");
    }
    return host.finishMedia({ url: url, referer: siteBaseUrl + "/" });
  },
};
