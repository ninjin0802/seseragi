// 画面の判定、印を付ける、隠す、健康診断、アプリとのやりとり（仕様 5〜9章）
if (location.protocol !== 'https:' || location.hostname !== 'x.com' || location.port || window !== top) return;

const root = document.documentElement, sheet = new CSSStyleSheet();
// 投稿の行がない画面。DM は dressChat だけが触る
const IDLE = new Set(['raw', 'login', 'chat']);
const MUTING = new Set(['home', 'list', 'search', 'notifications', 'post']);
const RENEWING = new Set(['home', 'list', 'notifications']);
const WITH_POSTS = new Set(['home', 'list', 'search', 'post', 'profile']);
let config, mutes = [], version = 0, route = { page: '' }, broken = new Set(), timers = [];
let seen, cache, streak, pending, quiet = false, turning = false;

const last = {};
/** 同じ内容は続けて送らない */
function send(type, body = {}) {
  const text = JSON.stringify(body);
  if (last[type] === text) return;
  last[type] = text;
  return window.webkit.messageHandlers.app.postMessage({ type, ...body });
}
const onMuteError = (id, reason) => { delete last.ruleError; send('ruleError', { id, reason }); };

function clearMarks() {
  root.removeAttribute('data-app-on');
  root.removeAttribute('data-app-dark');
  root.removeAttribute('data-app-dressed');
  root.removeAttribute('data-app-bare');
  narrow();
  for (const name of ['hide', 'slim', 'gone', 'post', 'avatar', 'name', 'top', 'bottom', 'text', 'photos', 'actions', 'between', 'time', 'meta', 'dot', 'grow', 'opened', 'context', 'more', 'round', 'caret', 'line', 'column', 'bar', 'pill', 'quiet', 'upsell', 'popup', 'choice', 'below', 'above', 'aside', 'strip', 'tabs', 'tab', 'arrow', 'find', 'slot', 'field', 'tail',
    'note', 'tile', 'faces', 'quoted', 'tap', 'trend', 'melt', 'rank', 'kind', 'word', 'count', 'tools', 'heading', 'cover', 'about', 'portrait', 'deeds', 'title', 'myname', 'stats', 'solid', 'chip', 'person', 'album', 'news', 'plain', 'mini', 'stamp', 'verbs', 'sorts', 'vcard', 'toast', 'spin', 'badge', 'cell', 'editor', 'options', 'pick', 'caption',
    'sheet', 'spot', 'who', 'by', 'title-row', 'lead', 'caret-box', 'media', 'toprow', 'kindicon', 'body', 'person2', 'face2', 'counts', 'opening', 'headline', 'ghost', 'now', 'shelf', 'info', 'face3', 'deeds2', 'deed', 'names', 'stats2', 'stick', 'talk', 'vcard2', 'vcover', 'vbody', 'vtop', 'vrow', 'vface', 'vnames', 'vabout', 'viewer', 'stage', 'dockbar', 'deck', 'knob', 'replies', 'empty', 'query', 'guess', 'guesses']) {
    for (const e of document.querySelectorAll(`[data-app-${name}]`)) e.removeAttribute(`data-app-${name}`);
  }
}

// ---- 画面の種類 ----
function checkRoute() {
  if (turning) return false;
  let next = routeOf(location.pathname);
  // 重なった画面の間は、後ろの画面の種類を保つ。ログインの画面では DOM を見ない
  if ((next.page === 'raw' || next.page === 'people' && route.page === 'list') && !IDLE.has(route.page) && isOverlay(location.pathname) && one('row')) next = route;
  if (next.page === route.page && next.id === route.id) return false;
  route = next;
  timers.forEach(clearTimeout);
  timers = [];
  broken = new Set();
  cache = new WeakMap(); seen = new Map(); streak = 0;
  clearMarks();
  for (const type of ['listName', 'health', 'stats']) delete last[type]; // アプリは画面が変わると忘れるので、同じ内容でも送り直す
  send('route', route.page === 'list' ? { page: 'list', listId: route.id } : { page: route.page });
  if (route.page === 'chat') { root.setAttribute('data-app-on', 'chat'); chatFrom = performance.now(); dressChat(); }
  if (IDLE.has(route.page)) return true;
  root.setAttribute('data-app-on', route.page);
  timers = [setTimeout(guard(checkHealth), 3000), setTimeout(guard(() => checkHealth(true)), 15000)];
  return true;
}

// ---- DM（仕様 6.15） ----
const chatSheet = new CSSStyleSheet();
let chatFrom = 0, chatTimer, chatSeen = null;
const chatWatch = new MutationObserver(() => guard(dressChat)());
/** 見た目を足し、自分と相手の行を分ける。文は読まない。影の木ができる知らせは来ないので、出るまで見に行く */
function dressChat() {
  clearTimeout(chatTimer);
  if (route.page !== 'chat') { chatSeen = null; return chatWatch.disconnect(); }
  hideNav();
  sendTheme();
  const chat = chatRootOf(), late = performance.now() - chatFrom > 10000;
  root.toggleAttribute('data-app-dressed', !!chat || late);
  if (!chat) {
    if (late) send('health', { groups: { chat: 'broken' }, missing: ['chat'] });
    chatTimer = setTimeout(guard(dressChat), late ? 1000 : 60);
    return;
  }
  chatFrom = performance.now(); // X が組み直す間も、待つ時間を数え直す
  send('health', { groups: { chat: 'ok' }, missing: [] });
  if (!chat.adoptedStyleSheets.includes(chatSheet)) chat.adoptedStyleSheets = [...chat.adoptedStyleSheets, chatSheet];
  if (chat !== chatSeen) {
    chatSeen = chat;
    chatWatch.disconnect();
    chatWatch.observe(chat, { childList: true, subtree: true });
  }
  // X は行を使い回すので、毎回見直す
  for (const row of chatRowsOf(chat)) {
    const side = getComputedStyle(row).justifyContent === 'flex-end' ? 'own' : 'other';
    if (row.dataset.appSide !== side) row.dataset.appSide = side;
  }
}

// ---- 1行ずつ ----
/** 絵文字の画像は alt の文字として読む */
const textOf = post => all('postText', post).map(function read(node) {
  return node.nodeType === 3 ? node.data : node.nodeName === 'IMG' ? node.alt : [...node.childNodes].map(read).join('');
}).join('\n');

function hide(row, reason, slim = false) {
  row.toggleAttribute('data-app-hide', !!reason);
  if (reason && slim) row.setAttribute('data-app-slim', reason); else row.removeAttribute('data-app-slim');
}

const mark = (e, name) => e?.toggleAttribute(`data-app-${name}`, true);

function applyRow(row) {
  if (isNew()) return applyNewRow(row);
  last.shown ?? send('shown');
  const post = one('post', row);
  if (!post) {
    const suggestion = config.hideSuggestions && ['home', 'list', 'post', 'profile'].includes(route.page) && isSuggestion(row);
    const ad = config.hideAds && (isPromoted(row) || one('upsellLink', row));
    // 自動で押すので見せない。出た瞬間に一覧が下がるのを防ぐ
    if (config.autoRefresh && RENEWING.has(route.page) && isNews(row)) return hide(row, 'news');
    dressRow(row);
    const banner = route.page === 'explore' && config.place === 'trends' && location.pathname === '/explore/tabs/trending' && !one('trend', row) && one('banner', row);
    const isTip = route.page === 'notifications' && one('prompt', row) && one('postMenuButton', row);
    return hide(row, ad ? 'ad' : suggestion ? 'suggestion' : banner || isTip ? 'banner' : null);
  }
  mark(post, 'post');
  mark(one('avatar', post), 'avatar');
  all('userName', post).forEach(e => mark(e, 'name'));
  for (const name of all('userName', post)) {
    // ID・点・時刻が並ぶ箱の、時刻の側
    let time = one('time', name);
    while (time && time.parentElement !== name && time.parentElement.children.length < 2) time = time.parentElement;
    mark(time, 'time');
    mark(name.parentElement, 'grow');
    mark(name.parentElement.parentElement, 'grow');
    mark(time?.parentElement, 'meta');
    mark(time?.previousElementSibling, 'dot');
  }
  mark(one('context', post), 'context');
  // 「返信先：○○さん」
  for (const text of all('postText', post)) {
    const before = text.parentElement.previousElementSibling;
    if (before && !one('userName', before)) mark(before, 'context');
  }
  all('showMore', post).forEach(e => mark(e, 'more'));
  mark(one('postMenuButton', post), 'caret');
  mark(row.firstElementChild, 'line');
  [...all('quote', post), ...all('card', post)].forEach(e => mark(e, 'round'));
  mark(topGapOf(post), 'top');
  mark(bottomGapOf(post), 'bottom');
  all('postText', post).forEach(e => mark(e, 'text'));
  photosOf(post)?.toggleAttribute('data-app-photos', true);
  const opened = route.page === 'post' && linkOf(post)?.pathname.split('/')[3] === route.id;
  post.toggleAttribute('data-app-opened', opened);
  const actions = !opened && !broken.has('actions') && actionsOf(post);
  if (opened) dressOpened(post);
  if (actions) {
    mark(actions, 'actions');
    for (let e = actions.parentElement; e && e !== post; e = e.parentElement) mark(e, 'between');
  }

  let reason = null;
  if (config.hideAds && !broken.has('ads') && isAd(post)) reason = 'ad';
  else if (MUTING.has(route.page) && !opened && mutes.length) {
    const text = textOf(post);
    let known = cache.get(post);
    if (known?.text !== text || known.version !== version) cache.set(post, known = { text, version, muted: isMuted(text, mutes, onMuteError) });
    if (known.muted) reason = 'mute';
  }
  // 続けて隠しすぎると X が続きを読み込み続けるので、31行目からは細い行で残す（仕様 7.4）
  const id = linkOf(post)?.pathname ?? textOf(post).slice(0, 80);
  let entry = seen.get(id);
  if (entry?.reason !== reason) {
    streak = reason ? streak + 1 : 0;
    seen.set(id, entry = { reason, slim: streak > 30 });
  }
  hide(row, reason, entry.slim);
}

/** 開いた投稿の、日時・ボタンの列・並び順（仕様 6.1） */
function dressOpened(post) {
  const verbs = actionsOf(post), times = all('time', post).filter(e => !around('userName', e) && !around('quote', e));
  one('replyBox')?.toggleAttribute('data-app-gone', true);
  mark(one('followButton', post), 'chip');
  mark(one('followButton', post), 'solid');
  if (!verbs) return;
  mark(verbs, 'verbs');
  const sorts = verbs.parentElement.nextElementSibling;
  mark(sorts, 'sorts');
  sorts?.parentElement.nextElementSibling?.toggleAttribute('data-app-gone', true);
  let stamp = times.at(-1);
  while (stamp && stamp !== post && !stamp.parentElement.contains(verbs)) stamp = stamp.parentElement;
  if (stamp !== post) mark(stamp, 'stamp');
}

/** 人の行と、リストの行 */
function dressCells(row) {
  for (const cell of all('userCell', row)) {
    mark(cell, 'person');
    all('selfAvatar', cell).forEach(e => mark(e, 'avatar'));
    all('personButton', cell).forEach(e => { mark(e, 'chip'); e.toggleAttribute('data-app-solid', e.matches(MARKERS.followButton.css)); });
  }
  const list = one('listCell', row);
  if (!list) return;
  mark(list, 'album');
  list.querySelectorAll('button').forEach(e => mark(e, 'chip'));
  all('selfAvatar', list).forEach(e => mark(e, 'mini'));
}

/** 投稿でない行：通知、トレンド、見出し（仕様 6.1） */
function dressRow(row) {
  const note = one('notice', row), trend = one('trend', row)?.firstElementChild;
  dressCells(row);
  all('mediaCell', row).forEach(e => mark(e, 'cell'));
  row.toggleAttribute('data-app-heading', !note && !trend && !!one('heading', row));
  if (note) {
    mark(row.firstElementChild, 'line');
    mark(note, 'note');
    mark(note.firstElementChild?.firstElementChild?.querySelector('svg'), 'tile');
    mark(one('noticeFaces', row), 'faces');
    all('postText', note).forEach(e => mark(e, 'quoted'));
  }
  if (!trend) return;
  mark(trend.parentElement, 'tap');
  mark(trend, 'trend');
  const parts = [...trend.children], tools = parts.at(-1)?.querySelector('button') ? parts.pop() : null, [about, word, count] = parts;
  mark(tools, 'tools');
  // ニュース：見出しと、顔ぶれ・分類・数が1つの箱に入っている
  if (!word) {
    mark(trend, 'news');
    all('selfAvatar', trend).forEach(e => mark(e, 'mini'));
    mark(about?.firstElementChild?.firstElementChild, 'word');
    return;
  }
  // 「順位・点・分類」か「分類」だけのものを、1行に組み直す。ほかは文字を詰めるだけ
  const isRanked = about.childElementCount === 3 && /^\d+$/.test(about.firstElementChild.textContent), isPlain = about.childElementCount === 1 && parts.length >= 2;
  const fits = parts.length <= 3 && (isRanked || isPlain);
  about.toggleAttribute('data-app-melt', fits);
  trend.toggleAttribute('data-app-plain', fits && isPlain);
  if (!fits) return;
  (isRanked ? ['rank', 'dot', 'kind'] : ['kind']).forEach((name, i) => mark(about.children[i], name));
  mark(word, 'word');
  mark(count, 'count');
}

// ---- 一覧のまわり ----
/** Mac の部品と役目が重なるものを隠す（仕様 6.1）。描かれる前に済ませる */
function applyChrome() {
  all('personCard').forEach(e => mark(e, 'theirs')); // 3 件の札と重なるときに隠す（仕様 6.11）
  if (isNew()) return applyNewChrome();
  const gone = e => e?.toggleAttribute('data-app-gone', true);
  // 箱を探すと画面の配置の計算が走って重い。画面が少し変わるたびに呼ばれるので、印が付いていれば探さない
  const fresh = (name, mark = 'gone') => { const e = one(name); return e && !e.closest(`[data-app-${mark}]`) ? e : null; };
  if (route.page === 'home' && !broken.has('homeTabs')) {
    gone(barOf(fresh('homeTab')));
    gone(blockOf(fresh('composer')));
  }
  // 題名は、左端の列か列の見出しで分かる
  if (route.page === 'notifications' || route.page === 'people') gone(boxBelow(fresh('listName'), parent => !!one('homeTab', parent)));
  if (!config.hideAds) document.querySelectorAll('[data-app-upsell]').forEach(e => e.removeAttribute('data-app-upsell'));
  else upsells(route.page === 'profile').forEach(e => e.closest('[data-app-upsell], [data-app-hide]') || upsellBox(e)?.toggleAttribute('data-app-upsell', true));
  applyExplore();
  const back = fresh('back');
  barOf(fresh('back', 'bar') ?? fresh('homeTab', 'bar'))?.toggleAttribute('data-app-bar', true);
  if (route.page === 'lists') applyLists();
  if (route.page === 'editor') mark(document.querySelector('main'), 'editor');
  all('toast').forEach(e => mark(e, 'toast'));
  // フォロワーの一覧では全員に付くので出さない
  all('followsMe').forEach(e => { mark(e, 'badge'); e.toggleAttribute('data-app-gone', /followers$/.test(location.pathname)); });
  all('spinner').forEach(e => mark(e, 'spin'));
  all('personCard').forEach(dressCard);
  applyTabs();
  applyField(gone);
  if (route.page === 'profile') applyProfile(gone, fresh);
  // 戻るボタンだけの箱は、幅ごとなくす
  if (back) gone(route.page === 'post' ? back.closest('[data-app-bar]') ?? back : back.parentElement.childElementCount === 1 ? back.parentElement : back);
  all('menu').forEach(dress);
  all('options').forEach(e => { mark(e, 'options'); mark(e.parentElement, 'pick'); all('selfAvatar', e).forEach(face => mark(face, 'avatar')); });
  mark(one('optionHead'), 'caption');
  if (quiet) all('menu').forEach(e => e.toggleAttribute('data-app-quiet', true));
  one('column')?.toggleAttribute('data-app-column', true);
  one('pill')?.closest('button')?.toggleAttribute('data-app-pill', true);
}

/** X のタブを小さな札の並びにする（仕様 6.1） */
function applyTabs() {
  for (const tab of all('homeTab')) {
    const strip = around('tabStrip', tab);
    if (!strip || tab.hasAttribute('data-app-tab')) continue;
    tab.toggleAttribute('data-app-tab', true);
    strip.toggleAttribute('data-app-strip', true);
    around('tabList', tab)?.toggleAttribute('data-app-tabs', true);
    all('tabArrow', strip).forEach(e => e.toggleAttribute('data-app-arrow', true));
  }
}

/** 検索欄を左右いっぱいの低い欄にする。X は戻るボタンの幅を左に空けているので、その箱を隠す（仕様 6.1） */
function applyField(gone) {
  const field = one('searchField'), form = around('searchForm', field);
  if (!form || field.closest('[data-app-find]')) return;
  const slot = boxBelow(form, parent => [...parent.querySelectorAll('button, a')].some(e => !form.contains(e)));
  if (!slot) return;
  slot.parentElement.toggleAttribute('data-app-find', true);
  slot.toggleAttribute('data-app-slot', true);
  boxBelow(field, parent => parent.parentElement === form)?.toggleAttribute('data-app-field', true);
  gone(slot.previousElementSibling);
  slot.nextElementSibling?.toggleAttribute('data-app-tail', true);
}

/** 「新しいリストを見つける」の見出しから、次の見出しまでを隠す */
function applyLists() {
  let isOffer = false;
  for (const row of all('row').sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)) {
    if (one('heading', row)) isOffer = LIST_HEADS.includes(headOf(row));
    hide(row, isOffer && config.hideSuggestions ? 'suggestion' : null);
  }
}

/** アイコンに乗せたときの人物の札（仕様 6.1） */
function dressCard(card) {
  if (!one('followCount', card) || card.hasAttribute('data-app-vcard')) return;
  mark(card, 'vcard');
  const [face, ...others] = all('selfAvatar', card);
  mark(face, 'portrait');
  others.forEach(e => mark(e, 'mini'));
  mark(one('followCount', card).parentElement.parentElement, 'stats');
  card.querySelectorAll('button').forEach(e => { mark(e, 'chip'); e.toggleAttribute('data-app-solid', e.matches(MARKERS.followButton.css)); });
}

/** プロフィールの上の部分（仕様 6.1） */
function applyProfile(gone, fresh) {
  gone(barOf(fresh('listName')));
  const title = one('profileName'), about = title?.parentElement;
  if (!about || about.hasAttribute('data-app-about')) return;
  const head = about.firstElementChild, portrait = one('selfAvatar', head);
  mark(about, 'about');
  mark(about.previousElementSibling, 'cover');
  mark(portrait, 'portrait');
  if (head !== title) mark(head, 'melt');
  if (head !== title && head.lastElementChild !== portrait) mark(head.lastElementChild, 'deeds');
  mark(one('followButton', head), 'solid');
  mark(one('followCount', about)?.parentElement.parentElement, 'stats');
  mark(title, 'title');
  // 名前の行：すぐ隣に「@利用者名」がある箱
  const isName = e => [...e.parentElement.children].some(other => other !== e && other.textContent.trim().startsWith('@'));
  mark([...title.querySelectorAll('div')].find(isName), 'myname');
}

/** 検索の列では検索欄だけ、トレンドの列では一覧だけを出す（仕様 6.3） */
function applyExplore() {
  const place = route.page === 'explore' ? config.place : '';
  for (const e of document.querySelectorAll('[data-app-aside]')) if (e.dataset.appAside !== place) e.removeAttribute('data-app-aside');
  const field = one('searchField');
  if (!field || !['search', 'trends'].includes(place)) return;
  const aside = (e, stop) => e && !e.closest('[data-app-aside]') && boxBelow(e, stop)?.setAttribute('data-app-aside', place);
  if (place === 'trends') return aside(field, parent => !!one('homeTab', parent));
  aside(one('homeTab'), parent => parent.contains(field));
  aside(all('row').at(-1), parent => parent.contains(field));
}

/** X のメニューをアプリの見た目にする。ボタンやタブから開いたものは、そのすぐ下か上へ置く（仕様 6.5）。中の項目は押さない */
let opener = null;
function dress(menu) {
  pick(menu);
  // 新しい版のメニューは、X がボタンのすぐそばに置く
  if (isNew()) opener = null;
  all('menuItem').forEach(e => e.toggleAttribute('data-app-choice', true));
  if (menu.hasAttribute('data-app-popup')) return;
  menu.toggleAttribute('data-app-popup', true);
  const from = opener && performance.now() - opener.at < 2000 && opener.box;
  opener = null;
  if (!from) return;
  const isLow = from.bottom > innerHeight * .6, style = menu.style;
  // 左半分のボタンなら左端を、右半分なら右端をそろえる
  const isLeft = from.left + from.right < innerWidth, gap = isLeft ? from.left : innerWidth - from.right - 12;
  style.setProperty('--app-right', isLeft ? 'auto' : `${Math.max(8, Math.min(gap, innerWidth - 240))}px`);
  style.setProperty('--app-left', isLeft ? `${Math.max(8, gap)}px` : 'auto');
  style.setProperty('--app-edge', `${isLow ? innerHeight - from.top + 8 : from.bottom + 8}px`);
  menu.toggleAttribute(isLow ? 'data-app-above' : 'data-app-below', true);
}

/** 自分のアイコンを小さくしてアプリへ渡す。前と同じ画像なら何もしない（仕様 6.10） */
let asked;
async function sendFace(name) {
  const src = selfFace(name)?.src;
  if (!src?.startsWith('https://pbs.twimg.com/profile_images/') || src.length > 200 || src === config.face || src === asked) return;
  asked = src;
  const image = new Image(), canvas = document.createElement('canvas');
  image.crossOrigin = 'anonymous'; // これがないと、ページからも画素を読めない
  image.src = src;
  await image.decode();
  canvas.width = canvas.height = 96;
  canvas.getContext('2d').drawImage(image, 0, 0, 96, 96);
  send('face', { url: src, image: canvas.toDataURL('image/jpeg', .85).split(',')[1] });
}

/** 行き先が分かってから X のメニューを隠す（仕様 6.3） */
const hideNav = () => {
  const isKnown = !!(last.selfLinks || config.ownName);
  // 新しい版では、下のメニューと黒い投稿ボタンが同じ箱に入っている
  if (isNew()) all('sideNav').forEach(e => (e.matches('[data-bottom-bar]') ? e.parentElement : e).toggleAttribute('data-app-gone', isKnown));
  else one('sideNav')?.toggleAttribute('data-app-gone', isKnown);
};

/** 明るさは X の色（body に直接書かれている）で決め、塗るのは macOS の標準色 */
const sendTheme = () => {
  const dark = isDark();
  // 起動中の X は、設定と違う色を一瞬だけ出す
  if (dark === null || !one('column')) return;
  root.toggleAttribute('data-app-dark', dark);
  send('theme', { dark });
};

/** X の色だけが変わったとき（夜になった、など） */
const themeWatch = new MutationObserver(() => guard(() => { if (route.page === 'raw') dressRaw(); else if (!turning && (route.page === 'chat' || !IDLE.has(route.page))) sendTheme(); })());

function applyFrame() {
  clearTimeout(pending);
  pending = null;
  if (turning || IDLE.has(route.page) || !document.body) return; // 読み込みの始めは body がまだない
  const profile = selfPath();
  if (/^\/\w{1,15}$/.test(profile)) { send('selfLinks', { profile }); sendFace(profile.slice(1)).catch(() => {}); }
  hideNav();
  one('sideColumn')?.toggleAttribute('data-app-gone', config.hideSuggestions);
  if (route.page === 'home') {
    const tabs = homeTabs(), list = all('homeTab').slice(0, 20), index = list.findIndex(isOn);
    const on = Object.keys(tabs).find(name => isOn(tabs[name]));
    send('home', { tab: on ?? (index < 0 ? 'unknown' : 'other'), names: list.map(e => tabName(e).slice(0, 100)), index });
  }
  if (route.page === 'list') {
    const name = one('listName')?.textContent.trim().slice(0, 200);
    if (name) send('listName', { listId: route.id, name });
  }
  sendTheme();
  sift();
  const count = reason => [...seen.values()].filter(e => e.reason === reason).length;
  send('stats', { ads: count('ad'), mutes: count('mute') });
}
const isOn = tab => tab?.getAttribute('aria-selected') === 'true';

// ---- macOS の通知（仕様 6.16） ----
/** X が自分で調べている未読の数。読み上げ用の名前に入っている。開いてすぐは数が入っていないので、1 分待つ。組み直しの途中の数を送らないよう、2 回続けて同じときだけ送る */
let tallied = '', chats = 0;
function tally(wait = 60000) {
  const label = name => one(name)?.getAttribute('aria-label'), count = text => +(text.replace(/[,.\s]/g, '').match(/\d+/)?.[0] ?? 0);
  if (performance.now() < wait || !label('notifications')) return;
  if (label('chat')) chats = count(label('chat'));
  const now = { notices: count(label('notifications')), chats }, text = JSON.stringify(now);
  if (text === tallied) send('unread', now);
  tallied = text;
}
/** 通知の一覧の上に増えた行の、種類と相手の名前を送る。文も番号も送らない。見分けられる状態なら true（旧版、ほかのタブ、下を読んでいる、はじめて見る、なら false） */
const met = new Set();
function sift() {
  if (location.pathname !== '/notifications' || document.querySelector('li[data-key]')?.dataset.index !== '0') return false;
  const rows = [...document.querySelectorAll('li[data-key^="notification"]')], isFirst = !met.size, old = rows.findIndex(e => met.has(e.dataset.key));
  const fresh = (old < 0 ? rows : rows.slice(0, old)).slice(0, 50);
  rows.forEach(e => met.add(e.dataset.key));
  if (isFirst) return false;
  if (fresh.length) { delete last.notices; send('notices', { rows: fresh.filter(e => !e.hasAttribute('data-app-hide')).map(e => ({ kind: kindOf(e), name: nameIn(e) })) }); } // ミュートした分だけなら空
  return true;
}
/** いいねとフォローは先頭の絵で、返信とメンションは投稿そのものの形で見分ける */
const kindOf = row => one('reply', row) ? 'reply' : { 'icon-repost-fill': 'repost', 'icon-heart-fill': 'like', 'icon-person-fill': 'follow' }[row.querySelector('svg[data-icon]')?.dataset.icon] ?? 'other';
const tidyName = text => (text ?? '').replace(/\s+/g, ' ').trim().slice(0, 50);
/** 相手のプロフィールへのリンクだけを見る。投稿の文が名前に化けないように。名前が絵文字だけなら、隣の @ の名前になる */
const nameIn = row => tidyName([...row.querySelectorAll('a[href]')].find(e => /^\/\w+$/.test(e.pathname) && e.textContent.trim())?.textContent);
/** DM の一覧の上から count 件のうち、今（2 分以内に）届いた会話の相手。上に固定した会話を間違えて出さない。文は見ない */
function callers(count) {
  const chat = chatRootOf(), time = /^(今|たった今|now|\d+\s?(秒|分|時間|日|週間|か月|年|s|m|h|d|w|mo|y)|\d+月\d+日|\d{4}[\/年].*)$/, isNew = /^(今|たった今|now|\d+\s?(秒|s)|[12]\s?(分|m))$/;
  const rows = chat ? inboxOf(chat).map(leavesIn) : [], timeOf = leaves => leaves.slice(1).map(e => e.textContent.trim()).find(text => time.test(text)) ?? '';
  return rows.filter(leaves => isNew.test(timeOf(leaves))).slice(0, count).map(leaves => tidyName(leaves[0].textContent));
}

// ---- 健康診断（仕様 9.2） ----
function checkHealth(final = false) {
  if (document.hidden || turning) { timers.push(setTimeout(guard(() => checkHealth(final)), 3000)); return; }
  const groups = {}, missing = [];
  const judge = (group, known, ...names) => {
    const absent = names.filter(name => !one(name));
    groups[group] = !absent.length ? 'ok' : known ? 'broken' : 'unknown';
    if (groups[group] === 'broken') missing.push(...absent);
  };
  const many = all('post').length >= 5;
  if (WITH_POSTS.has(route.page)) {
    // 投稿が1件もない画面もありうるので、いつも何かあるホームだけで断定する
    judge('timeline', final && route.page === 'home', 'row', 'post');
    judge('text', many, 'postText');
    judge('actions', many, 'reply');
    judge('ads', many, 'postMenuButton');
  }
  judge('nav', final && !config.ownName, 'selfProfile');
  if (route.page === 'home') {
    const tabs = homeTabs();
    groups.homeTabs = tabs.forYou && tabs.following ? 'ok' : final ? 'broken' : 'unknown';
    if (groups.homeTabs === 'broken') missing.push('homeTab');
  }
  broken = new Set(Object.keys(groups).filter(name => groups[name] === 'broken'));
  send('health', { groups, missing });
  if (broken.has('timeline')) clearMarks();
  else if (broken.has('actions')) for (const e of document.querySelectorAll('[data-app-actions]')) e.removeAttribute('data-app-actions');
}

// ---- 動かす ----
/** 例外が起きたら素に戻す */
const guard = work => (...args) => {
  try { return work(...args); } catch {
    disable();
    send('health', { groups: { timeline: 'broken' }, missing: ['script'] });
  }
};

/** 記事や設定など、並びを作り変えない画面。X のメニューを隠し、地の色と書体だけをそろえる（仕様 6.2） */
function dressRaw() {
  hideNav();
  root.toggleAttribute('data-app-bare', isNew());
  if (isNew()) root.toggleAttribute('data-app-dark', !!isDark());
}

const watcher = new MutationObserver(guard(records => {
  const moved = checkRoute();
  if (route.page === 'raw') dressRaw();
  if (route.page === 'chat') dressChat();
  if (IDLE.has(route.page)) return;
  // 読み込みが遅くて「壊れた」としただけなら、投稿が並んだ時点で元に戻す
  const healed = broken.has('timeline') && one('row') && one('post');
  if (healed) {
    broken.delete('timeline');
    root.setAttribute('data-app-on', route.page);
    timers.push(setTimeout(guard(() => checkHealth(true)), 1000));
  }
  if (broken.has('timeline')) return;
  // 描かれる前に付け直す。遅れると、隠したものが一瞬見えてちらつく
  if (moved || healed) { halt(); all('row').forEach(applyRow); applyFrame(); }
  else {
    const rows = new Set();
    for (const { target, addedNodes } of records) {
      const row = around('row', target);
      if (row) rows.add(row);
      else for (const node of addedNodes) if (node.nodeType === 1) {
        if (node.matches(cssOf('row'))) rows.add(node); else all('row', node).forEach(r => rows.add(r));
      }
    }
    rows.forEach(applyRow);
  }
  applyChrome();
  pending ??= setTimeout(guard(applyFrame), 200);
}));

// 1回目のクリックで選び、2回目で X の元の動き（仕様 6.5）
let wasSelected = false, refresher, refreshed = 0, touched = -Infinity, driven = -Infinity, stirred = -Infinity, wheeled = -Infinity, following = true, stuck = 0, lastY = 0, slid = 0, slidAt = -Infinity;
/** 押したものが、それ自身の動きを持つか。新しい版で投稿の全面にかぶせてあるリンクは数えない */
const isBusy = target => { const hit = target.closest(INTERACTIVE); return !!hit && !hit.hasAttribute('data-app-sheet'); };
const postAt = event => IDLE.has(route.page) || event.button !== 0 ? null : event.target.closest?.('[data-app-post]');
/** 修飾キーなしの左ボタン。リポストのボタンを、クリックでリポスト、長押しと押し込みで引用にする（仕様 6.5） */
const isPlain = event => !IDLE.has(route.page) && !event.button && !event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey;
const repostAt = event => isPlain(event) ? around('repost', event.target) : null;
// X は押した時点でメニューを開くので、ページに渡さない
const onPointer = event => { if (repostAt(event)) event.stopPropagation(); };
const onDown = event => {
  glide = null;
  pressed = false;
  clearTimeout(holdTimer);
  const avatar = event.button === 0 && !event.ctrlKey && faceAt(event), repost = repostAt(event);
  if (avatar) holdTimer = setTimeout(() => peek(avatar), 500);
  if (repost) { event.stopPropagation(); holdTimer = setTimeout(() => quoteFrom(repost), 500); }
  touched = performance.now(); wasSelected = !!postAt(event)?.contains(document.activeElement);
};
const compose = (replyTo = '') => { delete last.compose; send('compose', { replyTo }); };
// 写真の拡大では、下のボタンも、横の列で開いている投稿も、番号は住所にある。開いた投稿は、自分へのリンクが引用より後ろにあるか、ないこともある
const idOf = post => (!post || post.matches('[data-app-viewer] [data-app-opened]') ? VIEWING.exec(location.pathname)?.[1] : post.hasAttribute('data-app-opened') && route.page === 'post' ? route.id : linkOf(post)?.pathname.split('/')[3]) ?? '';
/** 返信は、一覧の上の書き込み欄で書く（仕様 6.4） */
function reply(post) {
  const id = idOf(post);
  if (/^\d{1,20}$/.test(id)) compose(id);
  return !!id;
}
/** 引用も同じ欄で書く。ボタンもメニューも押さない（仕様 6.4） */
function quoteFrom(button) {
  if (pressed) return; // 長押しのあとの押し込みで、もう一度開かない
  pressed = true; // 指を離したときのクリックで、リポストしない
  const id = idOf(around('post', button));
  if (/^\d{1,20}$/.test(id)) { delete last.quote; send('quote', { id }); }
}
/** クリックでのリポスト。そのボタンから開いたメニューの「リポスト」を 1 回だけ押す。1 つに決まらなければ押さずに見せる（仕様 1.3） */
let wanted = null;
function pick(menu) {
  if (!wanted) return;
  const owner = menu.getAttribute('aria-labelledby');
  if (owner && wanted.owner && owner !== wanted.owner) return;
  const fresh = performance.now() - wanted.at < 1500, items = all('repostItem', menu);
  wanted = null;
  if (!fresh || items.length !== 1) return;
  menu.toggleAttribute('data-app-quiet', true);
  items[0].click();
  // X が閉じなかったら、見えないまま残さず見せる
  setTimeout(() => menu.isConnected && menu.removeAttribute('data-app-quiet'), 1000);
}
/** 拡大を閉じる。列の上に何かを出す前に、アプリが呼ぶ */
function shut() {
  const button = VIEWING.test(location.pathname) && document.querySelector('[data-app-knob] button:has([data-icon="icon-close-md"])');
  if (button) button.click();
  return !!button;
}
const onClick = event => {
  if (pressed) { pressed = false; event.stopPropagation(); event.preventDefault(); return; }
  // キーボードからのクリック（detail が 0）は、X のメニューのまま
  const repost = event.detail > 0 && repostAt(event);
  if (repost) {
    event.stopPropagation(); event.preventDefault();
    // ダブルクリックの 2 回目で取り消さない
    if (event.detail === 1) { wanted = { at: performance.now(), owner: repost.id }; repost.click(); }
    return;
  }
  const button = !IDLE.has(route.page) && event.button === 0 && around('reply', event.target);
  // 投稿の「…」だけは右クリックの場所に開くので、ここでは決めない
  const hit = !IDLE.has(route.page) && event.target.closest?.('button, [data-app-tab]'), owner = hit && around('post', hit), box = hit && hit.getBoundingClientRect();
  opener = box?.width && (!owner || actionsOf(owner)?.contains(hit)) ? { box, at: performance.now() } : null;
  if (button && reply(around('post', button))) { event.stopPropagation(); event.preventDefault(); return; }
  const post = postAt(event);
  if (!post || wasSelected || !one('reply', post) || event.metaKey || isBusy(event.target)) return;
  if (!getSelection().isCollapsed) return;
  if (!post.querySelector('[data-app-actions]')) return;
  event.stopPropagation();
  event.preventDefault();
  post.focus({ preventScroll: true });
};
// 右クリックで、X の「…」メニューを押した場所に開く（仕様 6.5）
const onMenu = event => {
  const post = IDLE.has(route.page) ? null : event.target.closest?.('[data-app-post]'), caret = post && one('postMenuButton', post);
  if (!caret || !getSelection().isCollapsed || isBusy(event.target)) return;
  event.preventDefault();
  // X の行には transform があり、固定の位置は使えない。元の位置からの差で動かす
  const box = caret.getBoundingClientRect();
  post.style.setProperty('--app-x', `${event.clientX - box.left}px`);
  post.style.setProperty('--app-y', `${event.clientY - box.top}px`);
  post.toggleAttribute('data-app-menu', true);
  caret.click();
  setTimeout(() => post.removeAttribute('data-app-menu'), 1000);
};
// アイコンを長押しするか、トラックパッドを押し込んだら、その人の最近の投稿を出してもらう（仕様 6.11）。置いただけのときは、X のプロフィールの札に任せる
let hovering = null, holdTimer, peeking = false, pressed = false;
const faceAt = event => { const avatar = IDLE.has(route.page) || !event.target.closest || event.target.closest('[data-app-viewer]') ? null : around('avatar', event.target); return avatar && ownerOf(avatar) ? avatar : null; };
function leave() {
  clearTimeout(holdTimer);
  hovering = null;
  if (peeking) { peeking = false; document.documentElement.removeAttribute('data-app-peeking'); delete last.peek; send('peek', { name: '' }); }
}
const onHover = event => {
  const avatar = faceAt(event);
  if (avatar === hovering) return;
  leave();
  hovering = avatar;
};
function peek(avatar) {
  clearTimeout(holdTimer);
  if (!avatar.isConnected) return leave();
  pressed = true; // 指を離したときのクリックで、プロフィールへ移らない
  if (peeking && hovering === avatar) return;
  const { left, top, width, height } = avatar.getBoundingClientRect();
  hovering = avatar;
  peeking = true;
  document.documentElement.setAttribute('data-app-peeking', '');
  delete last.peek;
  send('peek', { name: ownerOf(avatar), x: left, y: top, width, height });
}
const onUp = () => clearTimeout(holdTimer);
// macOS の「調べる」と、長押し中にリンクをつまんで運ぶ動きは止める
const onPress = event => { if (faceAt(event) || repostAt(event)) event.preventDefault(); };
const onDeepPress = event => {
  const avatar = faceAt(event), repost = repostAt(event);
  if (avatar) peek(avatar);
  if (repost) { clearTimeout(holdTimer); quoteFrom(repost); }
};
const onOut = event => { if (!event.relatedTarget) leave(); };
const onKey = event => {
  glide = null;
  wanted = null; // キーボードで開いたメニューは押さない
  touched = performance.now();
  const plain = !event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey && !event.isComposing;
  if (plain && !IDLE.has(route.page) && !one('dialog') && !event.target.closest?.('input, textarea, [contenteditable="true"]')) {
    const post = document.activeElement?.closest('[data-app-post]');
    if (event.key === 'n' || (event.key === 'r' && post)) {
      event.key === 'n' ? compose() : reply(post);
      event.stopImmediatePropagation(); event.preventDefault();
      return;
    }
  }
  if (event.key === 'Escape' && !one('dialog')) document.activeElement?.closest('[data-app-post]') && document.activeElement.blur();
};

/** 背景（仕様 6.14）。色は外枠が決めたものを使う */
const paints = new CSSStyleSheet();
const paint = () => {
  const [light, night] = config.paper ?? [];
  paints.replaceSync(light ? `:is([data-app-on], [data-app-bare]) { --app-light: ${light}; --app-night: ${night} }` : '');
  root.toggleAttribute('data-app-wall', !!config.wall);
};

function setConfig(next) {
  config = next;
  version++;
  mutes = compileMutes(config.mutes, onMuteError);
  paint();
  if (IDLE.has(route.page) || !route.page || broken.has('timeline')) return true;
  all('row').forEach(applyRow);
  applyChrome();
  applyFrame();
  return true;
}

/** いちばん上を見ているか。X は新着を上に積んで位置を保つので、ずれても利用者が動かしたのでなければ「上」のまま */
const halt = () => { glide = null; driven = performance.now(); leave(); };
const onWheel = () => { wheeled = performance.now(); halt(); };
const onScroll = () => {
  if (turning) return;
  const now = performance.now();
  // スクロールバーを引いたときは、ホイールの合図がない。下へ動き続けたら利用者とみなす。X が位置を直すときは数回で終わる
  slid = scrollY > lastY && now - slidAt < 200 ? slid + 1 : 0;
  slidAt = now;
  lastY = scrollY;
  const own = now - Math.max(driven, touched) < 1000 || slid > 10;
  if (own) driven = now;
  if (own || scrollY <= 20) following = scrollY <= 20;
  if (scrollY <= 2) stuck = 0;
};
/** 画面が動いて、マウスの下の物が変わっただけのときは数えない */
const onStir = event => { if (event.movementX || event.movementY) stirred = performance.now(); };
const place = y => scrollTo(0, y);
/** いちばん上へ流す。上には読み込み済みの投稿しかないので、通信は起きない。ばねのように静かに動き出し、長い尾を引いて止まる */
let glide = null;
const isFar = () => scrollY > innerHeight * 1.5, approach = () => place(innerHeight * .6);
function rise() {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { place(0); return true; }
  if (isFar()) approach(); // 遠いと X の行作りが追いつかず、途中が白くなる
  return flow();
}
function flow() {
  const me = glide = {}, length = Math.min(1800, 900 + scrollY / 4), rest = t => (1 + 9 * t) * Math.exp(-9 * t) * (1 - t ** 8);
  let start, left = 1, at = scrollY;
  const step = guard(now => {
    if (glide !== me) return;
    start ??= now;
    const next = rest(Math.min(1, (now - start) / length));
    // 途中で X が行の高さを直したら、そこから続ける
    if (Math.abs(scrollY - at) > 2) at = scrollY;
    at *= next / left;
    left = next;
    if (next <= 0 || at < .5) { glide = null; place(0); return; }
    place(at);
    requestAnimationFrame(step);
  });
  requestAnimationFrame(step);
  return true;
}
/** 新着が上に積まれていたら、すぐ流す */
const soon = wait => timers.push(setTimeout(guard(() => { if (following && !turning && !config.writing && scrollY > 2) rise(); }), wait));

/** いま見えている最初の投稿と、その高さ */
function anchor() {
  const post = all('post').find(e => linkOf(e) && e.getBoundingClientRect().bottom > 60);
  return post && { path: linkOf(post).pathname, top: post.getBoundingClientRect().top };
}
/** 取り直したあと、同じ投稿を同じ高さに戻す。X もあとから位置を直すので、落ち着くまで見る。見つからなければ、いちばん上を見せる */
async function settle(mark, stays) {
  const end = performance.now() + 750;
  for (let still = 0; stays();) {
    const post = mark && all('post').find(e => linkOf(e)?.pathname === mark.path), off = post ? post.getBoundingClientRect().top - mark.top : 0;
    still = post && Math.abs(off) < 1 ? still + 1 : 0;
    if (off) place(scrollY + off);
    if (still > 2) break;
    if (performance.now() >= end) { if (!post) place(0); break; }
    await pause(50);
  }
  if (stays() && isFar()) { approach(); await pause(150); }
}

/** 流れている動画と音。DM は影の木の中にある */
const playing = () => [document, chatRootOf()].flatMap(e => e ? [...e.querySelectorAll('video, audio')] : []).filter(e => !e.paused);
/** 利用者が使っている途中か：重なった画面、10 秒以内の操作、選んだ文字、音の出ている動画 */
const isBusyHere = () => !!(one('dialog') || one('menu') || hovering || one('personCard')) || performance.now() - touched < 10000 || !getSelection().isCollapsed || playing().some(e => !e.muted);
/** ms の間、だれもこの列を触っていない（仕様 6.17） */
// 開いた札や選んだ文字は見ない。片づけても変わらず、窓を離れると印が残ったままになる
const isResting = ms => !glide && performance.now() - Math.max(driven, touched, stirred) >= ms;
/** 片づけを待つ動画。窓が隠れていれば、音のないものは待たない（繰り返す短い動画は止まらない） */
const isPlaying = () => playing().some(e => !e.muted || !document.hidden);
const isFree = () => canPull() && !isBusyHere() && !glide && following;
/** 自動更新（仕様 6.4）。上へ戻すか、届いた新着の行を押す。どちらもなければ決めた間隔ごとに、アプリに読み直しを頼む */
function refresh(wait = (config.refreshSeconds ?? 30) * 1000 - 500) { // 5 秒ごとに見るので、わずかな遅れで次の回へずれないようにする
  const now = performance.now();
  if (route.page === 'notifications') wait = Math.max(wait, 60000); // 回数の上限を確かめていないので、控えめにする
  if (!config.autoRefresh || !RENEWING.has(route.page) || document.hidden || isBusyHere()) return false;
  // 下を読んでいる。手を止めて 1 分たつまでは、何も動かさない
  if (glide) return false;
  const isAway = !following, button = newPosts() === stale ? null : newPosts();
  if (isAway && (config.writing || now - Math.max(driven, touched, stirred) < 60000)) return false;
  // 少しだけずれて止まることもある。同じ所から動かなければ、更新のほうを続ける
  const isLow = isAway || !button && !config.writing && scrollY > 2 && scrollY !== stuck;
  if (isLow) {
    stuck = scrollY;
    // 遠くからは、アプリが写しを重ねて取り直し、上の近くから流す。隠して移すと、まっ白に見える
    if (!isFar()) return rise();
  }
  if (!isLow && !button && now - refreshed < wait) return false;
  // 新着の行を押すのも、アプリが写しを重ねてから。X が一覧を差し替える間、まっ白になる
  delete last.refresh;
  send('refresh', { quick: !!button || isLow });
  refreshed = now;
  return true;
}

function disable() {
  clearInterval(refresher);
  watcher.disconnect();
  timers.forEach(clearTimeout);
  clearTimeout(pending);
  removeEventListener('mousedown', onDown, true);
  removeEventListener('click', onClick, true);
  removeEventListener('contextmenu', onMenu, true);
  removeEventListener('keydown', onKey, true);
  removeEventListener('wheel', onWheel, true);
  removeEventListener('mouseover', onHover, true);
  removeEventListener('pointerover', onHover, true);
  removeEventListener('mouseout', onOut, true);
  removeEventListener('mouseup', onUp, true);
  removeEventListener('dragstart', onPress, true);
  removeEventListener('webkitmouseforcewillbegin', onPress, true);
  removeEventListener('webkitmouseforcedown', onDeepPress, true);
  removeEventListener('scroll', onScroll, true);
  removeEventListener('mousemove', onStir, true);
  document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== sheet && s !== paints);
  clearTimeout(chatTimer);
  chatWatch.disconnect();
  themeWatch.disconnect();
  const chat = chatRootOf();
  if (chat) chat.adoptedStyleSheets = chat.adoptedStyleSheets.filter(s => s !== chatSheet);
  clearMarks();
  return true;
}

// ---- アプリから呼ばれる。どれも利用者がアプリのボタンを押した直後の1回だけ（仕様 1.3） ----
// 待つ長さは、回数ではなく時計で決める。窓が隠れると WebKit が待ちを 1 秒刻みに延ばすので、回数では 10 倍以上になる（仕様 14.4）
const pause = ms => new Promise(done => setTimeout(done, ms));
async function until(look) {
  for (const end = performance.now() + 4000; ;) {
    const found = look();
    if (found || performance.now() >= end) return found || null;
    await pause(100);
  }
}

/** X の起動が終わっていなければ、何もしない */
function open(path) {
  if (!one('column')) return false;
  visit(path);
  return true;
}

/** 引っ張って更新してよいか */
const canPull = () => scrollY <= 20 && !turning && !IDLE.has(route.page) && !one('dialog') && !one('menu');

/** 見えている画像と動画が描けるまで待つ。写しを外したあとに明るさが飛ばないように。1.2 秒たつか、利用者が触ったらやめる */
async function drawn(stays) {
  const from = performance.now(), isNear = e => { const r = e.getBoundingClientRect(); return r.height && r.bottom > 0 && r.top < innerHeight; };
  const isDone = () => [...one('column')?.querySelectorAll('img, video') ?? []].filter(isNear).every(e => e.tagName === 'VIDEO' ? e.readyState > 1 || !e.currentSrc : e.complete);
  while (stays() && !isDone() && performance.now() - from < 1200 && Math.max(wheeled, touched) < from) await pause(50);
  await pause(60);
}

/** 一覧を取り直す（仕様 6.4）。もう届いていれば、X の新着の行を押すだけ。なければ画面を切り替える。X は、しばらくして別の画面から戻ると、新しい投稿を取りに行く */
/** 押しても消えなかった新着の行。押し続けると、ずっと写しのままになる */
let stale = null;
/** quick なら通信しない：新着の行を押すか、上の近くへ移るだけ */
async function renew(quick = false) {
  // 新しい版の設定は一覧の上に重なるだけなので、何もない画面を通る。どちらも通信は起きない
  const here = location.pathname + location.search, away = isNew() ? '/i/blank' : '/settings/about', mark = anchor();
  if (turning) return true; // もう取り直している。失敗と答えると、アプリが丸ごと読み直す
  if (!one('column')) return false;
  const from = location.pathname, stays = () => location.pathname === from, start = performance.now(), hasMoved = () => quick && Math.max(wheeled, touched, driven) > start;
  const button = newPosts() === stale ? null : newPosts();
  turning = true;
  glide = null;
  try {
    if (button || quick) {
      if (button) {
        button.click();
        await until(() => !stays() || newPosts() !== button);
        stale = newPosts() === button ? button : null;
      }
      if (!stays()) return true;
      // X がいちばん上へ飛ばしても、見えていた投稿に戻してから流す
      await settle(mark, () => stays() && !hasMoved());
      await drawn(() => stays() && !hasMoved());
      if (!stays()) return true;
      // その間に利用者が送り始めたら、引き戻さない
      following = !hasMoved() || scrollY <= 20;
      if (following) soon(350);
      return true;
    }
    visit(away, true);
    const left = await until(() => location.pathname !== away || !one('row'));
    if (location.pathname !== away) return true; // その間に利用者が別の画面へ移った
    if (!left) return false;
    visit(here, true);
    const back = await until(() => !stays() || one('row'));
    if (!stays()) return true;
    if (!back) return false;
    await settle(mark, stays);
    if (!stays()) return true;
    following = true;
    await drawn(stays);
    soon(350); // アプリが写しを外してから
    return true;
  } finally { turning = false; }
}

function navigate(target) {
  if (target === 'trends') {
    const from = performance.now();
    if (!open('/explore/tabs/trending')) return false;
    // この移り方では、X は前の画面の位置を引き継ぐ。一覧が出たあとにも動かすので、4 秒の間、利用者が触るまで先頭に留める
    place(0);
    until(() => {
      if (Math.max(wheeled, touched) > from || !location.pathname.startsWith('/explore')) return true;
      if (scrollY) place(0);
    });
    return true;
  }
  if (isNew() && target === 'profile') return !!config.ownName && open('/' + config.ownName);
  const link = { home: 'home', notifications: 'notifications', search: 'search', chat: 'chat', profile: 'selfProfile' }[target];
  const element = link && one(link);
  if (!element) return false;
  element.click();
  return true;
}

/** リスト一覧は、URL を直接読み込むと X が起動画面のまま止まるので、必ず X のメニューからたどる（仕様 6.3） */
/** アプリのボタンから X のメニューをたどる間、そのメニューを見せない */
const quietly = work => async (...args) => {
  quiet = true;
  let done = false;
  try { return done = await work(...args); } finally {
    quiet = false;
    // うまくいかなければ、見えないまま開いているメニューを閉じる
    if (!done) all('menu').forEach(e => { e.removeAttribute('data-app-quiet'); e.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); });
  }
};
async function openLists() {
  if (isNew()) return !!config.ownName && open(`/${config.ownName}/lists`);
  const own = one('selfProfile')?.getAttribute('href');
  if (!own) return false;
  const arrived = () => location.pathname === own + '/lists';
  if (arrived()) return true;
  if (!one('listsLink')) one('moreMenu')?.click();
  const link = await until(() => one('listsLink'));
  link?.click();
  return !!link && !!await until(arrived);
}

function selectTab(index) {
  const tab = all('homeTab')[index];
  if (tab && !isOn(tab)) tab.click();
  return !!tab;
}

/** 多くて4回押す：ホーム → タブ → 並び順のメニュー → 並び順。うまくいかなくても押し直さない */
async function selectHome(name, sort) {
  if (route.page !== 'home' && !navigate('home')) return false;
  const tab = await until(() => homeTabs()[name]);
  if (!tab) return false;
  if (!isOn(tab)) tab.click();
  if (!await until(() => isOn(homeTabs()[name]))) return false;
  if (!sort) return true;
  homeTabs()[name].click();
  const item = await until(() => all('sortItem').find(e => SORTS[sort].includes(e.textContent.trim())));
  item?.click();
  return !!item;
}

window.komado = { shut, tally, sift: guard(sift), callers, isResting, isPlaying, isFree, setConfig: guard(setConfig), paint: guard(paper => { config.paper = paper; paint(); return true; }), navigate, open, canPull, hold: on => { config.writing = on; return true; }, renew, refresh, selectTab, openLists: quietly(openLists), selectHome: quietly(selectHome), disable };
Promise.resolve(send('hello')).then(guard(reply => {
  if (!reply) return;
  sheet.replaceSync(reply.css);
  chatSheet.replaceSync(reply.chat);
  document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet, paints];
  addEventListener('pointerdown', onPointer, true);
  addEventListener('mousedown', onDown, true);
  addEventListener('click', onClick, true);
  addEventListener('contextmenu', onMenu, true);
  addEventListener('keydown', onKey, true);
  addEventListener('wheel', onWheel, { capture: true, passive: true });
  addEventListener('scroll', onScroll, true);
  addEventListener('mousemove', onStir, { capture: true, passive: true });
  addEventListener('mouseover', onHover, true);
  addEventListener('pointerover', onHover, true);
  addEventListener('mouseout', onOut, true);
  addEventListener('mouseup', onUp, true);
  addEventListener('dragstart', onPress, true);
  addEventListener('webkitmouseforcewillbegin', onPress, true);
  addEventListener('webkitmouseforcedown', onDeepPress, true);
  setConfig(reply.config);
  refresher = setInterval(guard(() => { tally(); refresh(); }), 5000);
  watcher.observe(document, { childList: true, subtree: true });
  themeWatch.observe(root, { attributes: true, attributeFilter: ['data-theme'] });
  checkRoute();
  if (route.page === 'raw') dressRaw();
  if (!IDLE.has(route.page)) { all('row').forEach(applyRow); applyChrome(); applyFrame(); }
}));
