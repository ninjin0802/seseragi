// アイコンにマウスを置いたときの、最近の投稿（仕様 6.11）。X のページが出したものから、自前の札を組み立てる。文はアプリに渡さない
if (location.protocol !== 'https:' || location.hostname !== 'x.com' || window !== top) return;

const root = document.documentElement, sheet = new CSSStyleSheet();
sheet.replaceSync(CSS_TEXT);
document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
const make = (kind, ...inside) => {
  const e = document.createElement('div');
  e.setAttribute(`data-app-${kind}`, '');
  e.append(...inside.filter(Boolean));
  return e;
};
const panel = make('peek');
root.append(panel);
const picture = src => { const e = new Image(); e.src = src; return e; };
let since = 0;

/** 同じページのまま、別の人へ移る */
function go(name) {
  if (!one('column')) return false;
  panel.replaceChildren();
  root.removeAttribute('data-app-ready');
  since = 0;
  visit('/' + name);
  return true;
}

function card(post) {
  const own = e => !post.contains(around('quote', e));
  const text = all('postText', post).find(own), link = linkOf(post);
  const shots = [...all('photo', post).filter(own).map(e => e.querySelector('img')?.src), (isNew() ? one('video', post) : one('video', post)?.querySelector('video'))?.poster].filter(Boolean).slice(0, 4);
  const rest = text || shots.length ? null : (one('card', post) ?? one('quote', post))?.textContent.trim().slice(0, 80) || '（文のない投稿）';
  const e = make('card', make('when', one('time', post)?.textContent ?? ''), text && make('says', text.cloneNode(true)), rest && make('says', rest),
    shots.length && make('shots', ...shots.map(picture)));
  // 札を押したら、その投稿を開く。文の中のリンクは、そのリンクを開く
  e.addEventListener('click', event => { if (!event.target.closest('a') && link) { const a = document.createElement('a'); a.href = link.href; a.click(); } });
  return e;
}

/** 札を組み立てて、その高さを返す。まだなら 0。最後の1回（last）では、あるだけで出す */
function show(name, last) {
  if (location.pathname.slice(1).toLowerCase() !== name.toLowerCase()) return 0;
  if (!panel.childElementCount) {
    // 固定とリポストには、上に小さな見出しが付いている。移った直後は、前の人の投稿が残っていることがある
    const by = post => (one('avatar', post) && ownerOf(one('avatar', post))) ?? name;
    const posts = all('post').filter(post => !isAd(post) && !one('context', post) && by(post).toLowerCase() === name.toLowerCase()).slice(0, 3);
    if (posts.length) since ||= performance.now();
    // 画像は、入れ物より遅れて届く
    const whole = posts.length === 3 && posts.every(post => [one('avatar', post), ...all('photo', post)].every(box => box?.querySelector('img')));
    if (!whole && !last && !(since && performance.now() - since > 1500)) return 0;
    root.toggleAttribute('data-app-dark', !!isDark());
    root.setAttribute('data-app-ready', '');
    const face = posts[0] && one('avatar', posts[0])?.querySelector('img')?.src, title = posts[0] && one('userName', posts[0])?.querySelector('a');
    panel.append(make('who', face && picture(face), make('title', title?.textContent || '@' + name), title && make('at', '@' + name)),
      ...posts.length ? posts.map(card) : [make('none', '出せる投稿がありません')]);
  }
  return panel.scrollHeight;
}
window.komado = { show, go };
