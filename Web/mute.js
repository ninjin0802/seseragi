// ミュートの判定（仕様 10章）。DOM に触らない。アプリの「試す」でも同じものを使う
const normalized = text => text.normalize('NFKC').toLowerCase();

/** 使えるルールだけを、判定できる形にする。書き間違いは onError(id, 'invalid') */
function compileMutes(rules, onError = () => {}) {
  return rules.flatMap(rule => {
    try {
      const expires = rule.expiresAt ? Date.parse(rule.expiresAt) : Infinity;
      if (!rule.pattern || Number.isNaN(expires)) throw 0;
      if (rule.kind === 'regex') {
        const re = new RegExp(rule.pattern, 'iu');
        // かっこのまとまりの繰り返しは、短い文でも終わらなくなることがあるので断る。[ ] の中と、\ を付けた字は数えない
        if (/\)[*+{]/.test(rule.pattern.replace(/\\.|\[(?:\\.|[^\]\\])*\]/g, '_'))) throw 0;
        // shortcut: 正規表現は初めの 400 文字だけ。JavaScript は途中で止められず、重い式で画面が固まるため
        return [{ id: rule.id, expires, test: text => re.test(text.slice(0, 400)) }];
      }
      const word = normalized(rule.pattern);
      return [{ id: rule.id, expires, test: (_, plain) => plain.includes(word) }];
    } catch { onError(rule.id, 'invalid'); return []; }
  });
}

/** 合ったら true。50 ミリ秒を超えたルールは止めて onError(id, 'slow') */
function isMuted(text, mutes, onError = () => {}) {
  if (!text || !mutes.length) return false;
  const plain = normalized(text);
  for (const mute of mutes) {
    const start = Date.now();
    if (mute.stopped || mute.expires <= start) continue;
    const hit = mute.test(text, plain);
    if (Date.now() - start > 50) { mute.stopped = true; onError(mute.id, 'slow'); }
    if (hit) return true;
  }
  return false;
}
