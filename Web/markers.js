// X の要素の見つけ方（仕様 8章）。X のセレクターと文言は、このファイルにだけ書く。
// 確かめた日：checked の日付。null は本物でまだ見ていないもの
const MARKERS = {
  row: { now: 'li[data-key]', css: '[data-testid="cellInnerDiv"]', group: 'timeline', checked: '2026-12-19' },
  post: { now: 'li[data-key] [role="article"][data-href], li[data-key] > div > [data-navigation-stop]:has([data-engagement-action]):not([data-href]), li[data-key] > [data-navigation-stop]:has([data-engagement-action]):not([data-href])', css: 'article[data-testid="tweet"]', group: 'timeline', checked: '2026-12-19' },
  postText: { now: '[role="article"] [id$="-text"], [data-slot="embedded-tweet-frame"] [dir="auto"], [data-navigation-stop]:not([data-href]) [dir="auto"][lang]', css: '[data-testid="tweetText"]', group: 'text', checked: '2026-12-19' },
  reply: { now: '[data-engagement-action="reply"] button', css: '[data-testid="reply"]', group: 'actions', checked: '2026-12-19' },
  postMenuButton: { now: '[data-slot="xds-menu-trigger"][aria-label]:not([data-engagement-action], [data-engagement-action] *)', css: '[data-testid="caret"]', group: 'ads', checked: '2026-12-19' },
  placement: { css: '[data-testid="placementTracking"]', group: 'ads', checked: '2026-12-19' },
  avatar: { now: '[data-anchor-to-hovered-child] a[tabindex="-1"]:has(img)', css: '[data-testid="Tweet-User-Avatar"]', group: 'timeline', checked: '2026-12-19' },
  userName: { now: '[id$="-author"]', css: '[data-testid="User-Name"]', group: 'timeline', checked: '2026-12-19' },
  time: { now: 'a[id$="-time"]', css: 'time', group: 'timeline', checked: '2026-12-19' },
  quote: { now: '[data-slot="embedded-tweet-frame"]', css: 'div[role="link"]', checked: '2026-12-19' },
  card: { css: '[data-testid="card.wrapper"]', checked: '2026-12-19' },
  photo: { now: 'a[href*="/photo/"]', css: '[data-testid="tweetPhoto"]', checked: '2026-12-19' },
  video: { now: 'video', css: '[data-testid="videoPlayer"]', checked: '2026-12-19' },
  permalink: { now: 'a[href*="/status/"]', css: 'a[href*="/status/"]', checked: '2026-12-19' },
  // 新しい版では、ホームの左上のアイコンの説明文が「@利用者名」
  selfProfile: { now: 'main [data-top-chrome] button:not([data-top-chrome-follow], [data-top-chrome-follow] *) img[alt^="@"]', css: 'a[data-testid="AppTabBar_Profile_Link"]', group: 'nav', checked: '2026-12-19' },
  // 自分のアイコン。窓の幅で出る場所が変わる
  selfFace: { now: 'main [data-top-chrome] button:not([data-top-chrome-follow], [data-top-chrome-follow] *) img[alt^="@"]', css: '[data-testid="SideNav_AccountSwitcher_Button"] img, [data-testid="DashButton_ProfileIcon_Link"] img', checked: null },
  home: { now: 'nav a[href="/home"]', css: 'a[data-testid="AppTabBar_Home_Link"]', group: 'nav', checked: '2026-12-19' },
  search: { now: 'nav a[href="/explore"]', css: 'a[data-testid="AppTabBar_Explore_Link"]', group: 'nav', checked: '2026-12-19' },
  notifications: { now: 'nav a[href="/notifications"]', css: 'a[data-testid="AppTabBar_Notifications_Link"]', group: 'nav', checked: '2026-12-19' },
  chat: { css: 'nav a[href="/i/chat"]', group: 'nav', checked: '2026-12-20' },
  moreMenu: { css: '[data-testid="AppTabBar_More_Menu"]', group: 'nav', checked: '2026-12-19' },
  listsLink: { css: '[role="menu"] a[href$="/lists"], header[role="banner"] a[href$="/lists"]', group: 'nav', checked: '2026-12-19' },
  column: { now: 'main', css: '[data-testid="primaryColumn"]', checked: '2026-12-19' },
  composer: { css: '[data-testid="primaryColumn"] [data-testid="tweetTextarea_0"]', checked: '2026-12-19' },
  // 同じ頭の印が、見本の字（いまどうしてる？）の箱にも付いている
  draft: { now: '[role="dialog"][data-composer] textarea', css: '[data-testid^="tweetTextarea_"][contenteditable="true"]', checked: '2026-12-19' },
  draftBox: { css: '[data-testid^="tweetTextarea_"][data-testid$="_label"]', checked: '2026-12-19' },
  sendButton: { css: '[data-testid="tweetButton"]', checked: '2026-12-19' },
  drafts: { now: '[data-slot="xds-modal-header"] button:not(:has(svg))', css: '[data-testid="unsentButton"]', checked: '2026-12-19' },
  closeCompose: { now: '[data-slot="xds-modal-header"] button:has(svg[data-icon="icon-close-md"])', css: '[data-testid="app-bar-back"]', checked: '2026-12-19' },
  toolBar: { css: '[data-testid="toolBar"]', checked: '2026-12-19' },
  toolList: { css: '[data-testid="toolBar"] [role="tablist"]', checked: '2026-12-19' },
  tool: { css: '[data-testid="toolBar"] [role="presentation"]', checked: '2026-12-19' },
  // アイコンの入れ物。名前の後ろに利用者名が付く
  selfAvatar: { css: '[data-testid^="UserAvatar-Container-"]', checked: '2026-12-19' },
  attachments: { now: '[data-media-upload-dropzone] video, [data-media-upload-dropzone] img[src^="blob:"]', css: '[data-testid="attachments"]', checked: null },
  showMore: { css: '[data-testid="tweet-text-show-more-link"]', checked: '2026-12-19' },
  context: { now: '[id$="-social"]', css: '[data-testid="socialContext"]', checked: '2026-12-19' },
  menu: { css: '[role="menu"]', checked: '2026-12-19' },
  // リポストのボタンと、そのメニューの「リポスト」（済みなら取り消し）。「引用」は記号が違う（仕様 1.3）。古い版の印は本物で見ていない
  repost: { now: '[data-engagement-action="retweet"] button', css: '[data-testid="retweet"], [data-testid="unretweet"]', checked: '2026-12-21' },
  repostItem: { now: '[role="menuitem"]:has(use[href="#icon-repost"], svg[data-icon="icon-repost"])', css: '[data-testid="retweetConfirm"], [data-testid="unretweetConfirm"], [data-testid="unrepostConfirm"]', checked: '2026-12-21' },
  menuItem: { now: '[role="menu"] [role^="menuitem"]', css: '[role="menu"] [role="menuitem"]', checked: '2026-12-20' },
  back: { now: 'main button:has(> * > svg[data-icon="icon-chevron-left-md"], svg[data-icon="icon-chevron-left-md"])', css: '[data-testid="primaryColumn"] [data-testid="app-bar-back"]', checked: null },
  pill: { now: '[data-top-chrome-follow]', css: '[data-testid="pillLabel"]', checked: '2026-12-19' },
  homeTab: { now: 'main [role="tab"]', css: '[data-testid="primaryColumn"] [role="tab"]', group: 'homeTabs', checked: '2026-12-19' },
  tabStrip: { css: 'nav', checked: '2026-12-20' },
  tabList: { now: 'main [role="tablist"]', css: '[role="tablist"]', checked: '2026-12-20' },
  tabArrow: { css: 'nav [data-testid^="ScrollSnap-"] > button', checked: '2026-12-20' },
  searchForm: { css: 'form[role="search"]', checked: '2026-12-20' },
  // 投稿でない通知（いいね、リポストなど）と、その相手のアイコンの並び
  notice: { now: 'li[data-key^="notification"] [role="link"], li[data-key^="notification"] [data-navigation-stop]', css: '[data-testid="notification"]', checked: '2026-12-20' },
  // 通知の一覧の行と、行の先頭の絵（種類が分かる）
  noticeRow: { now: 'li[data-key^="notification"]', checked: '2026-12-20' },
  noticeMark: { now: 'svg[data-icon]', checked: '2026-12-20' },
  noticeFaces: { css: '[data-testid="notification"] [role="list"]', checked: '2026-12-20' },
  trend: { now: '[role="link"][data-href^="/search"], [role="link"][data-href^="/i/trending"], [role="link"][data-href^="https://x.com/search"]', css: '[data-testid="trend"]', checked: '2026-12-20' },
  banner: { css: 'div[role="button"]:has(img)', checked: '2026-12-20' },
  heading: { css: 'h2', checked: '2026-12-20' },
  // ここから 4 つは新しい版だけ。spot は、アイコンの後ろの同じ大きさの空き
  spot: { css: '[data-post-avatar]', checked: '2026-12-20' },
  coverPhoto: { css: 'a[href$="/header_photo"]', checked: '2026-12-20' },
  portrait: { css: 'a[href$="/photo"]', checked: '2026-12-20' },
  listLink: { css: '[role="link"][data-href^="/i/lists/"]', checked: '2026-12-20' },
  followCount: { css: 'a[href$="/following"]', checked: '2026-12-20' },
  // まだフォローしていない相手のボタン。塗りつぶしのまま残す
  followButton: { css: '[data-testid$="-follow"]', checked: '2026-12-20' },
  personButton: { css: '[data-testid="UserCell"] button', checked: '2026-12-20' },
  followsMe: { css: '[data-testid="userFollowIndicator"]', checked: '2026-12-20' },
  personCard: { now: '[data-base-ui-portal] [data-open][data-side] > [data-base-ui-focusable]', css: '[data-testid="HoverCard"]', checked: '2026-12-20' },
  listCell: { css: '[data-testid="listCell"]', checked: '2026-12-20' },
  replyBox: { css: '[data-testid="inline_reply_offscreen"]', checked: '2026-12-20' },
  prompt: { css: '[data-testid="inlinePrompt"]', checked: '2026-12-20' },
  toast: { css: '[data-testid="toast"]', checked: null },
  spinner: { now: 'main [role="status"] svg', css: '[role="progressbar"]', checked: '2026-12-20' },
  mediaCell: { css: '[role="listitem"]:has(a[href*="/photo/"], a[href*="/video/"])', checked: '2026-12-20' },
  suggestMore: { css: 'a[href^="/i/connect_people"]', checked: null },
  // 新しい版の書き込み欄の入れ物と、道具の 1 つずつ
  composeBox: { css: '[role="dialog"][data-composer]', checked: '2026-12-20' },
  // 書き込み欄で引用する投稿。入力欄の下に出る（返信先は上）。古い版は本物で見ていない
  quoteCard: { now: 'article', css: '[data-testid="tweet"], div[role="link"]', checked: '2026-12-21' },
  // 書き込み欄の見出しと本文の入れ物、勧誘の箱
  composePart: { css: '[data-slot]:not(button)', checked: '2026-12-21' },
  composeUpsellBox: { css: '[role]', checked: '2026-12-20' },
  composeCount: { css: '[role="progressbar"]', checked: '2026-12-20' },
  composeUpsell: { css: 'a[href^="/i/premium_sign_up"]', checked: '2026-12-20' },
  composeSpare: { css: '[data-truncator]', checked: '2026-12-20' },
  composeTool: { css: '[data-truncated-item]', checked: '2026-12-20' },
  // 検索の候補と、その上の「最新・すべて消去」
  options: { css: 'form[role="search"] [role="listbox"]', checked: '2026-12-20' },
  optionHead: { css: '[data-testid="typeaheadRecentSearchesHeader"]', checked: '2026-12-20' },
  sortItem: { now: '[role="menu"] [role="menuitemradio"]', css: '[role="menu"] [role="menuitem"]', group: 'homeTabs', checked: '2026-12-19' },
  sideNav: { now: 'nav:has(a[href="/home"])', css: 'header[role="banner"]', group: 'nav', checked: '2026-12-19' },
  sideColumn: { now: 'aside', css: '[data-testid="sidebarColumn"]', group: 'suggestions', checked: null },
  userCell: { now: 'li[data-key^="user-"] [role="link"]', css: '[data-testid="UserCell"]', group: 'suggestions', checked: '2026-12-20' },
  listName: { now: 'main h1', css: '[data-testid="primaryColumn"] h2[role="heading"]', checked: '2026-12-19' },
  searchField: { now: 'main form[role="search"] input', css: '[data-testid="primaryColumn"] input', checked: '2026-12-20' },
  dialog: { css: '[role="dialog"]', checked: null },
  // プレミアム（有料プラン）の勧誘のリンク。名前の横の「認証される」にも付いている
  upsellLink: { css: '[data-testid="primaryColumn"] a[href^="/i/premium_sign_up"]', checked: '2026-12-20' },
  profileName: { css: '[data-testid="UserName"]', checked: '2026-12-20' },
  // 書きかけで閉じるときの「ポストを保存しますか？」
  askSheet: { now: '[role="dialog"][data-nested]', css: '[data-testid="confirmationSheetDialog"]', checked: '2026-12-20' },
  askButton: { now: '[role="dialog"][data-nested] button', css: '[data-testid="confirmationSheetDialog"] button', checked: '2026-12-20' },
  // 写真の拡大の閉じるボタン
  viewerClose: { now: 'button:has([data-icon="icon-close-md"])', checked: '2026-12-20' },
  // メニューや絵文字の一覧など、X が画面に重ねて出すものの入れ物
  layers: { css: '#layers', checked: null },
  // 書き込み欄の上に開く、絵文字などの一覧
  floating: { css: '[role="listbox"], [role="grid"], [role="alertdialog"]', checked: '2026-12-20' },
};
// 2026-12-20 から届き始めた新しい版の X には data-testid がない。now があれば、新しい版ではそちらを使う（仕様 2章・8.4）
let modern = false;
const isNew = () => modern ||= !!document.querySelector('[data-app-frame], li[data-key]');
const cssOf = name => isNew() && MARKERS[name].now || MARKERS[name].css;
const one = (name, root = document) => root.querySelector(cssOf(name));
const all = (name, root = document) => [...root.querySelectorAll(cssOf(name))];
const around = (name, element) => element?.closest(cssOf(name)) ?? null;

// 広告でない投稿の動画の外側にも同じ印が付く。article の外側にあるものだけが広告
const isAd = post => isNew() ? !!around('row', post)?.dataset.key.startsWith('promoted') : !!around('placement', post.parentElement);
/** 投稿ではない行の広告。トレンドの中と、検索の一番上の大きな絵 */
const PROMOTED = /.によるプロモーション$|^Promoted by ./;
const isPromoted = row => [...row.querySelectorAll('span')].some(e => !e.childElementCount && PROMOTED.test(e.textContent.trim()));
/** 有料プランの勧誘。リンクでないボタンは、プロフィールの「まだ認証されていません」の箱にだけあるので、ほかでは文言を見ない */
const UPSELLS = ['認証を受ける', '認証される', 'Get verified'];
const upsells = onProfile => [...all('upsellLink'), ...onProfile ? [...one('column')?.querySelectorAll('button') ?? []].filter(e => UPSELLS.includes(e.textContent.trim())) : []]
  .filter(e => !around('post', e));
/** 勧誘の箱の全体。名前の横の小さなボタンは、それだけ */
const upsellBox = e => {
  const stop = around('profileName', e)
    ? parent => parent.textContent.trim() !== e.textContent.trim()
    : parent => ['profileName', 'homeTab', 'row', 'listName'].some(name => one(name, parent));
  return boxBelow(e, stop);
};
/** 通知の行の先頭の絵の名前と、その種類 */
const NOTICE_KINDS = { 'icon-repost-fill': 'repost', 'icon-heart-fill': 'like', 'icon-person-fill': 'follow' };
const actionsOf = post => one('reply', post)?.closest('[role="group"]');
const photosOf = post => one('video', post) ? null : one('photo', post)?.closest('div[aria-labelledby]');
// X が 12px ずつ空けている枠：投稿の上（リポストの表示などが入る）と、本文の列の下
const sideOf = post => one('avatar', post)?.parentElement;
const topGapOf = post => sideOf(post)?.parentElement.previousElementSibling?.firstElementChild?.firstElementChild;
// 名前や文は書いた人が決められるので、人・通知・話題の行のボタンは見ない。新しい版では行の名前で分かる
const newsButton = row => (isNew() ? row.dataset.key !== 'leading-row' : ['post', 'userCell', 'notice', 'trend'].some(name => one(name, row))) ? null : [...row.querySelectorAll('button')].find(b => /\d.*表示|Show.*\d/.test(b.textContent));
/** 「おすすめユーザー」の見出しと、その下の「さらに表示」 */
const SUGGEST_HEADS = ['おすすめユーザー', 'Who to follow'], LIST_HEADS = ['新しいリストを見つける', 'Discover new Lists'];
const FOLLOW = /^(フォロー|フォローバック|Follow|Follow back)$/;
const TREND_KIND = /トレンド|[Tt]rending/;
const headOf = row => one('heading', row)?.textContent.trim();
const isSuggestion = row => !!(one('userCell', row) || one('suggestMore', row)) || SUGGEST_HEADS.includes(headOf(row));
const isNews = row => row === one('row') && !!newsButton(row);
/** X が自分で取ってきて、一覧の先頭に置く「○ 件のポストを表示」 */
const newPosts = () => {
  const first = one('row');
  return first && newsButton(first);
};
/** 書き込み欄に、書きかけがあるか。文は返さない */
const hasDraft = () => !!one('attachments') || all('draft').some(e => (e.value ?? e.textContent).trim());
/** 書き込み欄で、スクロールしないと見えない分の高さ */
const missingHeight = () => {
  let sum = 0;
  for (let e = one('draft'); e; e = e.parentElement) {
    const over = e.scrollHeight - e.clientHeight;
    if (over > 1 && (e === document.documentElement || getComputedStyle(e).overflowY !== 'visible')) sum += over;
  }
  return sum;
};
// element を含み、親が stop に合う箱。列の外まで出たら見つからなかったことにする
const boxBelow = (element, stop) => {
  const column = one('column');
  for (let e = element; e && column?.contains(e.parentElement); e = e.parentElement) if (stop(e.parentElement)) return e;
  return null;
};
/** 上に貼りつく見出しの帯。新しい投稿の知らせは、この外にある */
const barOf = element => boxBelow(element, parent => getComputedStyle(parent).position === 'sticky');
/** ホームのタブの帯と並ぶ箱。一覧が空のときもあるので、行は目印にしない */
const blockOf = element => boxBelow(element, parent => !!one('homeTab', parent));
/** X の色（body に直接書かれている）が暗いか。まだ分からなければ null */
const isDark = () => {
  if (isNew()) return document.documentElement.dataset.theme ? document.documentElement.dataset.theme !== 'light' : null;
  const own = document.body?.style.backgroundColor.match(/\d+/g)?.slice(0, 3).map(Number);
  return own ? own[0] + own[1] + own[2] < 380 : null;
};
/** 投稿そのものへのリンク。引用の中のものは、引用された投稿を指すので使わない */
const linkOf = post => all('permalink', post).find(a => !post.contains(around('quote', a)));
/** アイコンの持ち主の利用者名 */
const ownerOf = avatar => isNew() ? avatar.pathname?.slice(1) : avatar.querySelector('a[href^="/"]')?.pathname.match(/^\/(\w{1,15})$/)?.[1] ?? one('selfAvatar', avatar)?.dataset.testid.match(/-(\w{1,15})$/)?.[1];
/** ページを読み直さずに、X の画面を切り替える。replace なら履歴を増やさない */
function visit(path, replace = false) {
  const state = { key: Math.random().toString(36).slice(2, 8), state: {} };
  history[replace ? 'replaceState' : 'pushState'](state, '', path);
  dispatchEvent(new PopStateEvent('popstate', { state }));
}
/** 自分の画面のパス */
const selfPath = () => isNew() ? one('selfProfile')?.alt.replace('@', '/') : one('selfProfile')?.getAttribute('href');
/** 自分のアイコン。name は自分の利用者名 */
const selfFace = name => one('selfFace') ?? document.querySelector(`[data-testid="UserAvatar-Container-${name}" i] img`);
const bottomGapOf = post => sideOf(post)?.nextElementSibling;

// 押したときに X 自身の動きを優先するもの。投稿そのもの（article）は含めない
const INTERACTIVE = 'a, button, input, textarea, select, video, [role="button"], [role="link"], [role="menuitem"], [contenteditable="true"], '
  + [MARKERS.photo.css, MARKERS.video.css].join(', ');

const HOME_TABS = { forYou: ['おすすめ', 'For you'], following: ['フォロー中', 'Following'] };
const SORTS = { recent: ['最新', 'Latest', 'Recent'], popular: ['人気', 'Popular', 'Top'] };
const ASKS = { save: ['保存', 'Save'], discard: ['破棄', 'Discard'] };
/** 「ポストを保存しますか？」のボタン。X はほかの確認にも同じ札を使うので、文言まで合うときだけ */
const askButton = name => all('askButton').find(e => ASKS[name]?.includes(e.textContent.trim()));
/** 新しい版のタブには、幅をそろえるための同じ文字がもう1つ入っている */
const tabName = tab => (tab.querySelector('span[aria-hidden="true"]') ?? tab).textContent.trim();
const homeTabs = () => {
  if (isNew()) return { forYou: document.querySelector('[data-pinned-timeline="for-you"]'), following: document.querySelector('[data-pinned-timeline="following"]') };
  const [first, second] = all('homeTab');
  const named = (e, names) => e && names.includes(e.textContent.trim()) ? e : null;
  return { forYou: named(first, HOME_TABS.forYou), following: named(second, HOME_TABS.following) };
};

// 利用者名ではない、1つ目のパス
const NOT_NAMES = new Set(['home', 'explore', 'search', 'hashtag', 'notifications', 'settings', 'messages', 'i', 'login', 'logout', 'signup',
  'account', 'compose', 'jobs', 'tos', 'privacy', 'about', 'download', 'share', 'intent', 'who_to_follow', 'follower_requests', 'bookmarks', 'lists', 'communities', 'premium', 'oauth', 'en', 'ja']);
const PEOPLE_TABS = new Set(['following', 'followers', 'verified_followers', 'followers_you_follow']), ACTIVITY_TABS = new Set(['retweets', 'quotes', 'likes']), LIST_TABS = new Set(['members', 'followers']);

/** 画面の種類（仕様 6.2）。login では何もせず、raw では色と書体だけをそろえる */
function routeOf(path) {
  const p = path.split('/').filter(Boolean), [a, b, c] = p;
  if (!a || ['login', 'logout', 'signup', 'account'].includes(a) || (a === 'i' && b === 'flow')) return { page: 'login' };
  if (a === 'home' && !b) return { page: 'home' };
  if (a === 'i' && b === 'lists' && /^\d{1,20}$/.test(c) && p.length === 3) return { page: 'list', id: c };
  if (a === 'search' || a === 'hashtag' || (a === 'i' && b === 'trending' && /^\d{1,20}$/.test(c))) return { page: 'search' };
  if (a === 'notifications') return { page: 'notifications' };
  if (a === 'explore') return { page: 'explore' };
  if (a === 'i' && b === 'chat') return { page: 'chat' };
  if (path === '/settings/profile') return { page: 'editor' };
  // 投稿や人の並ぶ画面
  if (a === 'communities' || a === 'i' && ['bookmarks', 'history', 'communities', 'topics', 'events'].includes(b)) return { page: 'people' };
  if (a === 'i' && b === 'lists' && /^\d{1,20}$/.test(c) && LIST_TABS.has(p[3]) && p.length === 4) return { page: 'people' };
  if (NOT_NAMES.has(a) || !/^\w{1,15}$/.test(a)) return { page: 'raw' };
  if (b === 'status' && /^\d{1,20}$/.test(c) && p.length === 3) return { page: 'post', id: c };
  if ((PEOPLE_TABS.has(b) && p.length === 2) || (b === 'status' && /^\d{1,20}$/.test(c) && ACTIVITY_TABS.has(p[3]) && p.length === 4)) return { page: 'people' };
  if (b === 'lists' && p.length === 2) return { page: 'lists' };
  // X はタブを増やすことがある（「すべて」の /all など）。知らない名前でも、プロフィールの中なら同じに扱う
  if (!b || (/^[a-z][a-z_-]*$/.test(b) && p.length === 2)) return { page: 'profile' };
  return { page: 'raw' };
}
/** DM の画面の根。X は影の木の中に組む */
const chatRootOf = () => [...document.querySelectorAll('main *')].find(e => e.shadowRoot?.querySelector('[data-xchat-root]'))?.shadowRoot;
const chatRowsOf = chat => chat.querySelectorAll('[data-dm-message-row]');
/** DM の一覧の会話。新しい順に並ぶ。決まった枠の中に、名前、時刻、文の順で入っている */
const inboxOf = chat => [...chat.querySelectorAll('[data-testid^="dm-conversation-item-"]')];
const leavesIn = row => [...row.querySelectorAll('[id^="_xchat-embed"] *')].filter(e => !e.children.length && e.textContent.trim());
/** 写真と動画の拡大の住所。投稿の番号が入っている */
const VIEWING = /\/status\/(\d{1,20})\/(?:photo|video)\/\d+\/?$/;
// 元の一覧の上に重なって出る画面（写真の拡大、投稿欄）
const isOverlay = path => /^\/compose\//.test(path) || /\/(photo|video)\/\d+\/?$/.test(path) || !!one('dialog');
