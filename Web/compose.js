// 書き込み欄の組み直し（仕様 6.4）。X の部品はそのまま使い、並べ方と見た目だけを変える
if (location.protocol !== 'https:' || location.hostname !== 'x.com' || window !== top) return;

const root = document.documentElement, sheet = new CSSStyleSheet();
sheet.replaceSync(CSS_TEXT);
document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
const mark = (e, name) => e?.toggleAttribute(`data-app-${name}`, true);

/** 新しい版の組み直し。X は投稿画面を、ホームの上に重なる札として出す */
function dressNew() {
  const box = one('composeBox'), draft = one('draft'), form = draft?.closest('form');
  root.toggleAttribute('data-app-fresh', !!form);
  if (!form) return 420;
  root.toggleAttribute('data-app-dark', !!isDark());
  const buttons = [...form.querySelectorAll('button')], send = buttons.findLast(e => !e.querySelector('svg')), tools = one('composeTool', form)?.parentElement;
  const quoted = one('spot', form)?.parentElement.parentElement;
  root.toggleAttribute('data-app-reply', !!quoted);
  mark(box, 'box'); mark(form, 'form'); mark(quoted, 'quoted');
  // 引用する投稿は入力欄の下（仕様 6.4）
  all('quoteCard', box).filter(e => one('draft', box)?.compareDocumentPosition(e) & Node.DOCUMENT_POSITION_FOLLOWING).forEach(e => mark(e, 'quotecard'));
  mark(one('closeCompose', box), 'closecompose');
  mark(one('drafts', box), 'drafts');
  mark(one('closeCompose', box)?.closest('[data-slot]:not(button)'), 'head');
  mark(form.closest('[data-slot]'), 'body');
  mark(send, 'sendbutton');
  mark(send?.parentElement, 'finish');
  // 書き始めると出る、次の投稿を足す「＋」
  [...send?.parentElement.querySelectorAll('button') ?? []].forEach(e => e !== send && mark(e, 'plus'));
  mark([...send?.parentElement.children ?? []].find(e => one('composeCount', e)), 'count');
  mark(one('composeUpsell', form)?.closest('[role]'), 'upsell');
  mark(tools, 'tools');
  // よく使う 3 つだけを並べ、残りは X の「もっと見る」に任せる。X は、どこで切っても使えるよう、1 つごとに「もっと見る」を用意している
  const items = all('composeTool', form), spares = all('composeSpare', form), more = items.length > 4 && spares[3]?.querySelector('button') ? spares[3] : null;
  for (const e of [...items, ...spares]) {
    const shown = e === more || items.includes(e) && (!more || items.indexOf(e) < 3);
    e.toggleAttribute('data-app-tool', shown);
    e.toggleAttribute('data-app-spare', !shown);
  }
  tools?.style.setProperty('--app-tools', more ? 4 : items.length);
  const menu = one('menu');
  mark(menu, 'menu');
  all('menuItem').forEach(e => mark(e, 'choice'));
  mark(tools?.parentElement, 'kit');
  mark(tools?.parentElement.parentElement, 'foot');
  let line = draft;
  while (line.parentElement && !line.parentElement.querySelector(':scope > img, :scope > * > img')) line = line.parentElement;
  mark(line.parentElement, 'line');
  mark([...line.parentElement.children].find(e => e !== line), 'face');
  // メニューや絵文字の一覧は、開いている間だけ場所を空ける
  const over = one('floating') || (all('dialog').length > 1 && !asks());
  const height = form.getBoundingClientRect().height + 22;
  return over ? Math.max(560, height) : menu ? Math.max(height, Math.min(560, height + menu.scrollHeight + 16)) : height;
}
/** 背景の色に合わせた、紙の色（仕様 6.14） */
const tint = new CSSStyleSheet();
function paint([light, night]) {
  tint.replaceSync(light ? `[data-app-fresh] { --app-light: ${light}; --app-night: ${night} }` : '');
  if (!document.adoptedStyleSheets.includes(tint)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, tint];
  return true;
}
/** 組み直して、中身がちょうど収まる高さを返す。X の別の画面（下書き、予約など）は素のまま見せる */
function dress() {
  if (isNew()) return dressNew();
  const draft = one('draft'), button = one('sendButton');
  let head = button;
  while (head && !head.parentElement?.contains(draft)) head = head.parentElement;
  const box = head?.parentElement, body = draft && box && [...box.children].find(e => e.contains(draft));
  // ボタンが入力欄と同じ帯にある作りなら、崩さないよう手を付けない
  const ready = !!body && body !== head && !head.contains(one('toolBar'));
  root.toggleAttribute('data-app-compose', ready);
  if (!ready) return Math.max(420, innerHeight + missingHeight());
  root.toggleAttribute('data-app-dark', !!isDark());
  root.toggleAttribute('data-app-reply', !!one('post', body));
  mark(box, 'box'); mark(head, 'head'); mark(body, 'body');
  for (const name of ['sendButton', 'drafts', 'closeCompose']) {
    const e = one(name, head);
    mark(e, name.toLowerCase());
    for (let up = e?.parentElement; up && up !== box; up = up.parentElement) mark(up, 'loose');
  }
  all('draftBox').forEach(e => mark(e, 'draft'));
  all('selfAvatar', body).filter(e => !around('post', e)).forEach(e => mark(e, 'face'));
  const quoted = one('post', body);
  mark(quoted, 'quoted');
  if (quoted) {
    all('postText', quoted).forEach(e => mark(e, 'quotedtext'));
    for (const name of ['photo', 'video', 'card']) all(name, quoted).forEach(e => mark(e, 'quotedmedia'));
  }
  mark(one('toolBar'), 'tools');
  mark(one('toolList'), 'toollist');
  all('tool').forEach(e => mark(e, 'tool'));
  const height = body.lastElementChild.getBoundingClientRect().bottom - body.firstElementChild.getBoundingClientRect().top;
  // メニューや絵文字の一覧は、開いている間だけ場所を空ける
  const layers = one('layers');
  const over = !asks() && (one('menu') || one('dialog') || layers && !layers.contains(box) && [...layers.querySelectorAll('*')].some(e => e.offsetHeight > 60));
  return over ? Math.max(560, height) : height;
}
/** 書きかけで閉じようとしているか。X の確認画面は、描かれる前に隠す */
function asks() {
  const sheet = one('askSheet'), draft = one('draft');
  if (!sheet || !draft || !askButton('save') || !askButton('discard')) return false;
  let layer = sheet;
  while (layer.parentElement && !layer.parentElement.contains(draft)) layer = layer.parentElement;
  mark(layer, 'ask');
  return true;
}
new MutationObserver(asks).observe(document, { childList: true, subtree: true });
/** 利用者がポップアップで選んだものを、X のボタンで行う */
function answer(name) {
  if (!asks()) return false;
  askButton(name)?.click();
  return true;
}
/** 書き続ける。X の確認画面は Esc で閉じる */
function stay() {
  if (!asks()) return false;
  one('askSheet').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, bubbles: true, cancelable: true }));
  return true;
}
/** X の中で移る。前の入力欄が残っている間は、書けることにしない */
let left = null;
async function go(path) {
  if (isNew()) {
    const until = async (done, wait = 1500) => { for (const end = performance.now() + wait; !done() && performance.now() < end;) await new Promise(r => setTimeout(r, 10)); return done(); };
    // 新しい版は開いたままの札を使い回し、返信先を替えない。一度ホームへ戻して閉じてから開く
    const isReply = /in_reply_to=/.test(path), isQuote = /quote_tweet_id=/.test(path);
    // 返信先は入力欄の上に、引用は下に出る。それぞれの中にあるものは数えない
    const side = (name, bit) => all(name, one('composeBox') ?? undefined).some(e => one('draft')?.compareDocumentPosition(e) & bit);
    const replying = () => side('spot', Node.DOCUMENT_POSITION_PRECEDING), quoting = () => side('quoteCard', Node.DOCUMENT_POSITION_FOLLOWING);
    const shown = () => replying() || quoting();
    // 返信先と引用の番号は、札のどこにも出ない。別の相手へは、空の札で前のものが消えたのを見てから移る
    if ((isReply || isQuote) && one('composeBox') && shown() && !await go('/compose/post')) return false;
    const box = one('composeBox'), stale = box && shown();
    if (box) visit('/home');
    if (!await until(() => !one('composeBox'))) return false;
    // X は、閉じてから少したつまで前の返信先を覚えている【確認済：2026-12-20。100 ms で足りた】
    if (stale) await new Promise(r => setTimeout(r, 150));
    visit(path);
    // 返信先が違うまま書かせない。合わなければ、アプリが丸ごと読み直す
    // 引用の札は X が取りに行くので、遅い回線では返信先より時間がかかる
    return until(() => !!one('draft') && replying() === isReply && quoting() === isQuote, isQuote ? 6000 : 1500);
  }
  left = one('draft');
  visit(path);
  return true;
}
/** カーソルが見えていても、入力欄が選ばれていないことがある。そのまま打つと、変換の始まりが X に伝わらず、文字が二重になる */
function focus() {
  const draft = one('draft');
  if (draft && document.activeElement !== draft) draft.focus({ preventScroll: true });
  return !!draft;
}
document.addEventListener('selectionchange', () => { if (one('draft')?.contains(getSelection().anchorNode)) focus(); });
window.komado = { dress, paint, hasDraft, focus, go, asks, answer, stay, canWrite: () => !!one('draft') && one('draft') !== left };
