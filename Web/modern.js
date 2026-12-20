// 新しい版の X（2026-12-20 から）の作り替え（仕様 8.4）。印を付けるだけで、見た目は style.css が決める

/** 投稿 1 つ。行には、会話の投稿がいくつも入ることがある */
function dressNewPost(post) {
  const opened = !post.hasAttribute('data-href');
  mark(post, 'post');
  post.toggleAttribute('data-app-opened', opened);
  const sheet = post.firstElementChild;
  if (sheet?.matches('a[tabindex="-1"]')) mark(sheet, 'sheet');
  const spot = one('spot', post), by = one('userName', post), caret = one('postMenuButton', post);
  mark(spot, 'spot');
  all('context', post).forEach(e => mark(e, 'context'));
  const who = post.querySelector('[data-anchor-to-hovered-child]');
  mark(who, 'who');
  mark(who?.querySelector('a:has(img), a')?.parentElement, 'face2');
  mark(by, 'by');
  if (who && !opened) {
    mark(who.parentElement, 'lead');
    mark(who.parentElement.parentElement, 'title-row');
  }
  mark(one('time', post), 'time');
  mark(caret, 'caret');
  mark(caret?.parentElement, 'caret-box');
  // 横に並ぶ、要約（Grok）のボタン
  if (opened) [...caret?.parentElement.querySelectorAll('button') ?? []].forEach(e => e !== caret && e.toggleAttribute('data-app-gone', true));
  all('postText', post).forEach(e => mark(e, 'text'));
  all('quote', post).forEach(e => mark(e, 'round'));
  const media = post.querySelector('[id$="-attachments"]');
  mark(media, 'media');
  if (!opened && !one('video', post) && media && one('photo', media)) mark(media, 'photos');
  const verbs = post.querySelector('[data-engagement-action="reply"]')?.parentElement;
  if (verbs && !broken.has('actions')) mark(verbs, opened ? 'verbs' : 'actions');
  // 開いた投稿の下に付く、X の返信欄（返信は手元の書き込み欄で書く）と、有料の分析への誘い
  if (opened) [...verbs?.parentElement.parentElement.children ?? []].forEach(e => {
    if (e.contains(verbs)) return;
    if (e.querySelector('form [data-composer]')) e.toggleAttribute('data-app-gone', true);
    else if (e.querySelector('a[data-slot="xds-button"][href$="/account_analytics"]')) e.toggleAttribute('data-app-gone', config.hideAds);
  });
  if (opened) mark(all('permalink', post).find(a => a.id && !around('quote', a))?.parentElement, 'stamp');
}

function dressNewRow(row, key) {
  if (key.startsWith('notification')) {
    const note = one('notice', row);
    mark(note, 'note');
    // 返信の行は投稿と同じ形で、最初の絵は認証バッジや「…」。ボタンがあとから届いたら、付けた印を外す
    if (one('reply', row)) row.querySelectorAll('[data-app-tile]').forEach(e => e.removeAttribute('data-app-tile'));
    else mark(note?.querySelector('article svg'), 'tile');
    mark(note?.querySelector('[data-measured]'), 'faces');
  } else if (key.startsWith('user-')) all('userCell', row).forEach(e => {
    mark(e, 'person2');
    mark(e.querySelector('a:has(img)'), 'face2');
    // 「フォローされています」。フォロワーの一覧では全員に付くので出さない
    const badge = [...e.querySelectorAll('a[tabindex="-1"]')].at(-1)?.nextElementSibling;
    mark(badge, 'badge');
    badge?.toggleAttribute('data-app-gone', /followers$/.test(location.pathname));
    e.querySelectorAll('button').forEach(b => {
      mark(b, 'chip');
      b.toggleAttribute('data-app-solid', FOLLOW.test(b.textContent.trim()));
      // 同じ文字の見えない箱が、幅をそろえるために重なっている
      [...b.parentElement.children].forEach(x => x !== b && mark(x, 'ghost'));
    });
  });
  // 検索結果にはさまる「関連していますか？」
  if (key.startsWith('relevanceprompt')) { mark(row.firstElementChild, 'query'); row.querySelectorAll('button').forEach(b => mark(b, 'chip')); }
  for (const e of all('trend', row)) {
    const tools = e.querySelector('button');
    // 言葉の箱は、「…」のすぐ前か、最初に 2 つ以上に分かれる箱
    let body = tools?.previousElementSibling ?? e.lastElementChild;
    while (body?.childElementCount === 1) body = body.firstElementChild;
    if (!body || e.hasAttribute('data-app-tap')) continue;
    mark(e, 'tap');
    if (e.firstElementChild.matches('a')) mark(e.firstElementChild, 'sheet');
    for (let up = body.parentElement; up && up !== e; up = up.parentElement) mark(up, 'body');
    mark(body, 'trend');
    mark(tools, 'tools');
    headOfList(e);
    const [about, word, count] = body.children, isNamed = TREND_KIND.test(about?.textContent ?? '');
    const isRanked = isNamed && /^\d+$/.test(about.firstElementChild?.textContent.trim());
    if (isRanked) { mark(about, 'melt'); mark(about.children[0], 'rank'); mark(about.children[1], 'kind'); }
    else if (isNamed) { mark(body, 'plain'); mark(about, 'kind'); }
    else { mark(body, 'news'); mark(about, 'word'); continue; }
    mark(word, 'word');
    mark(count, 'count');
  }
  for (const e of all('listLink', row)) { mark(e, 'shelf'); headOfList(e); e.querySelectorAll('button').forEach(b => mark(b, 'chip')); }
}
/** 一覧の上の、大きな見出し */
const headOfList = e => { const head = e.previousElementSibling; if (head && !head.querySelector('[role="link"]') && !head.matches('[role="link"], a')) mark(head, 'headline'); };

/** プロフィールの上の部分 */
function applyNewProfile() {
  const cover = one('coverPhoto'), info = cover?.nextElementSibling;
  info?.querySelectorAll('a[href^="/i/premium_sign_up"]').forEach(e => e.toggleAttribute('data-app-upsell', config.hideAds));
  if (!info || info.hasAttribute('data-app-info')) return;
  mark(cover, 'cover');
  mark(info, 'info');
  const face = one('portrait', info), deeds = face?.parentElement;
  // 数の下の「メッセージ」「フォロー中」
  const talk = info.nextElementSibling;
  if (talk && !one('homeTab', talk)) { mark(talk, 'talk'); talk.querySelectorAll('button, a').forEach(b => { mark(b, 'chip'); b.toggleAttribute('data-app-solid', FOLLOW.test(b.textContent.trim())); [...b.parentElement.children].forEach(x => x !== b && !x.matches('button, a') && !x.querySelector('button, a') && mark(x, 'ghost')); }); }
  mark(face, 'face3');
  mark(deeds, 'deeds2');
  deeds?.querySelectorAll('a, button').forEach(e => e !== face && mark(e, 'deed'));
  mark(deeds?.nextElementSibling, 'names');
  mark(one('followCount', info)?.parentElement, 'stats2');
}

/** 名前かアイコンに置くと出る、人物の札。中身はあとから届くので、揃うまで触らない */
function dressNewCard(card) {
  const face = card.querySelector('a:has(img)')?.parentElement, row = face?.parentElement, top = row?.parentElement, body = top?.parentElement, counts = one('followCount', card)?.parentElement;
  if (!counts || !card.contains(body) || !body.contains(counts) || top.contains(counts)) return;
  mark(card, 'vcard2');
  mark(body, 'vbody');
  mark(body.previousElementSibling, 'vcover');
  mark(top, 'vtop');
  mark(row, 'vrow');
  mark(face, 'vface');
  mark(row.nextElementSibling, 'vnames');
  mark(counts, 'stats2');
  if (!top.nextElementSibling?.contains(counts)) mark(top.nextElementSibling, 'vabout');
  row.querySelectorAll('button').forEach(e => { mark(e, 'deed'); e.toggleAttribute('data-app-solid', FOLLOW.test(e.textContent.trim())); });
  // 下の「プロフィールの概要」（Grok）。投稿の要約のボタンと同じく出さない
  [...body.children].forEach(e => e !== top && !e.hasAttribute('data-app-vabout') && !e.contains(counts) && (e.matches('button') || e.querySelector('button:has(svg)')) && e.toggleAttribute('data-app-gone', true));
}

/** 写真と動画の拡大。写真の面と、下のボタンの列と、上の角のボタンを見分ける */
function dressViewer() {
  const boxes = VIEWING.test(location.pathname) ? [...document.querySelectorAll('[role="dialog"]')] : [];
  if (!boxes.length) hasGivenUp = false;
  const box = boxes.find(e => e.querySelector('[data-engagement-action="reply"]')) ?? boxes.find(e => e.hasAttribute('data-app-viewer')) ?? boxes[0];
  if (!box) return narrow();
  const bar = box.querySelector('[data-engagement-action="reply"]')?.closest('[role="group"]');
  let foot = bar;
  while (foot && foot.parentElement !== box && !foot.parentElement.querySelector('img, video')) foot = foot.parentElement;
  const parts = [...foot?.parentElement.children ?? []], stage = parts.find(e => e !== foot && e.querySelector('img, video'));
  if (hasGivenUp && !stage) return narrow();
  // 中身がまだでも、X の黒い画面が描かれる前に隠して、広げ始める
  mark(box, 'viewer');
  widen();
  if (!stage) return; // 写真がまだ届いていない
  mark(bar, 'deck');
  mark(foot, 'dockbar');
  mark(stage, 'stage');
  parts.forEach(e => e !== foot && e !== stage && e.querySelector('button') && mark(e, 'knob'));
  const side = foot.parentElement.nextElementSibling ?? foot.parentElement.parentElement.nextElementSibling;
  if (side && box.contains(side) && side.querySelector('section')) mark(side, 'replies');
}
/** 拡大の間、アプリはページを窓いっぱいに広げる。後ろの一覧は元の幅のまま留める。組み替わると、見ていた位置が動く */
let isWide = false, usual = 0, hasGivenUp = false;
function widen() {
  if (isWide) return;
  isWide = true;
  if (!root.hasAttribute('data-app-viewing')) {
    usual = innerWidth;
    root.style.setProperty('--app-list', `${one('column')?.getBoundingClientRect().width ?? innerWidth}px`);
    root.setAttribute('data-app-viewing', '');
    addEventListener('resize', () => root.toggleAttribute('data-app-wide', root.hasAttribute('data-app-viewing')), { once: true });
  }
  send('viewing', { on: true });
  reveal();
}
/** 広がる間に、X は写真の場所を何度も変える。80 ms 動かなくなってから、1 回だけ見せる。1.2 秒たったら、途中でも見せる */
function reveal() {
  const start = performance.now();
  let place = '', since = start;
  const look = guard(() => {
    if (!isWide) return;
    const now = performance.now(), shot = document.querySelector('[data-app-stage] :is(img, video)'), box = shot?.getBoundingClientRect();
    const next = box?.width && root.hasAttribute('data-app-wide') ? [box.x, box.y, box.width, box.height].join() : '';
    if (next !== place) { place = next; since = now; }
    if (place && now - since >= 80) return root.setAttribute('data-app-seen', '');
    if (now - start < 1200) return setTimeout(look, 16);
    if (document.querySelector('[data-app-deck]')) return root.setAttribute('data-app-seen', '');
    // 見分けられない作り。X の見た目のまま列の中で見せる
    hasGivenUp = true;
    document.querySelectorAll('[data-app-viewer]').forEach(e => e.removeAttribute('data-app-viewer'));
    narrow();
  });
  look();
}
/** 留めを外すのは、ページの幅が戻ってから */
function narrow() {
  if (!isWide) return;
  isWide = false;
  root.removeAttribute('data-app-seen');
  send('viewing', { on: false });
  const wide = innerWidth;
  const free = () => {
    if (isWide) return;
    // すぐ閉じると、広がったときの合図があとから届く。幅が変わるまで待つ
    if (innerWidth === wide && wide !== usual) return addEventListener('resize', free, { once: true });
    root.removeAttribute('data-app-viewing');
    root.removeAttribute('data-app-wide');
  };
  free();
}

/** 広告かどうかは、行の名前に書いてある */
const isNewAd = row => row.dataset.key.startsWith('promoted') || !!row.querySelector('svg[data-icon^="icon-promoted"]');

function applyNewRow(row) {
  last.shown ?? send('shown');
  const key = row.dataset.key ?? '', posts = all('post', row);
  posts.forEach(dressNewPost);
  dressNewRow(row, key);
  if (posts[0] && !posts[0].hasAttribute('data-app-opened')) for (let e = posts[0]; e !== row; e = e.parentElement) if (e.previousElementSibling && !one('reply', e.previousElementSibling)) mark(e.previousElementSibling, 'headline');
  if (config.autoRefresh && RENEWING.has(route.page) && isNews(row)) return hide(row, 'news');
  let reason = null, quiet = false;
  if (config.hideAds && !broken.has('ads') && isNewAd(row)) reason = 'ad';
  else if (config.hideSuggestions && /^(who-to-follow|list-to-follow)/.test(key)) reason = 'suggestion';
  else if (route.page === 'explore' && config.place === 'trends' && key.startsWith('frame-')) reason = 'banner';
  else if (MUTING.has(route.page)) {
    const muted = !mutes.length ? [] : posts.filter(post => {
      const text = textOf(post);
      let known = cache.get(post);
      if (known?.text !== text || known.version !== version) cache.set(post, known = { text, version, muted: !post.hasAttribute('data-app-opened') && isMuted(text, mutes, onMuteError) });
      return known.muted;
    });
    // 会話の一部だけなら、その投稿だけを消す
    if (posts.length && muted.length === posts.length) { reason = 'mute'; quiet = true; }
    else posts.forEach(post => post.toggleAttribute('data-app-gone', muted.includes(post)));
  }
  let entry = seen.get(key);
  if (entry?.reason !== reason) {
    streak = reason ? streak + 1 : 0;
    seen.set(key, entry = { reason, slim: streak > 30 });
  }
  hide(row, reason, entry.slim && (quiet || reason === 'ad'));
}

/** 隠した見出しの帯。戻った直後は中身より先に描かれ、あとからタブ、一覧、検索欄が入ることがある */
let hat = null;
const CONTENT = '[role="tablist"], section, li, [role="status"]';
/** 中身の上にある X の帯。ホームでは全部、ほかではタブと検索欄を残して隠す */
function applyNewChrome() {
  const gone = (e, on = true) => e?.toggleAttribute('data-app-gone', on), page = route.page;
  mark(root, 'now');
  mark(one('column'), 'column');
  hideNav();
  for (const tab of all('homeTab')) if (!tab.hasAttribute('data-app-tab')) {
    mark(tab, 'tab');
    // 幅をそろえるための見えない文字と、青い下線
    tab.querySelectorAll('[data-tab-underline], span > span[aria-hidden="true"]').forEach(e => mark(e, 'ghost'));
    const list = around('tabList', tab);
    mark(list, 'tabs');
    mark(list?.parentElement, 'strip');
    // 上に貼りつく箱は、X の見出しの分だけ下に止まる
    for (let up = list; up && up !== one('column'); up = up.parentElement) if (getComputedStyle(up).position === 'sticky') mark(up, 'stick');
  }
  all('pill').forEach(e => mark(e, 'pill'));
  if (page === 'profile') applyNewProfile();
  all('personCard').forEach(dressNewCard);
  dressViewer();
  const field = one('searchField');
  if (hat?.querySelector(CONTENT) || hat?.contains(field)) { gone(hat, false); hat = null; }
  const bars = [...document.querySelectorAll('main [data-top-chrome]')];
  bars.forEach(e => mark(e, 'bar'));
  if (page === 'home' && !broken.has('homeTabs') || page === 'post') bars.forEach(e => gone(e));
  // 「戻る」かアイコンのある、いちばん上の段。検索欄があれば残す
  const button = one('back') ?? one('selfFace')?.closest('button');
  if (button && !button.closest('[data-app-gone], [data-app-toprow]')) {
    const top = boxBelow(button, parent => !!parent.querySelector(CONTENT)); // 中身がまだなら、隣に出てくるまで待つ
    if (top?.contains(field)) { mark(top, 'toprow'); gone(button); }
    else if (top && !['home', 'post'].includes(page)) { gone(top); hat = top; }
  }
  if (field) {
    const top = field.closest('[data-app-toprow]'), form = field.closest('form');
    mark(form, 'field');
    // 欄を左右いっぱいにする。左のアイコンや「戻る」と、右の歯車や「…」は、あとから届いたり替わったりするので、毎回見る
    const slot = top && (top.querySelector('[data-app-slot]') ?? boxBelow(form, parent => [...parent.querySelectorAll('button, a')].some(e => !form.contains(e))));
    if (slot) {
      const line = slot.parentElement;
      mark(slot, 'slot');
      mark(line, 'find');
      gone(slot.previousElementSibling);
      mark(slot.nextElementSibling ?? (line === top ? null : line.nextElementSibling), 'tail');
    }
    document.querySelectorAll('[role="listbox"] > [role="option"]').forEach(e => { mark(e, 'guess'); mark(e.parentElement.parentElement, 'guesses'); });
    if (page === 'explore') {
      gone(top, config.place === 'trends');
      one('column')?.toggleAttribute('data-app-empty', config.place === 'search');
      all('tabList').forEach(e => gone(e.parentElement, config.place === 'search'));
      one('column')?.querySelectorAll('section').forEach(e => gone(e, config.place === 'search'));
    }
  }
  all('menu').forEach(dress);
  if (quiet) all('menu').forEach(e => mark(e, 'quiet'));
}
