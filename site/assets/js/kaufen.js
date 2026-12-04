// Buy page (layouts/kaufen.html), as its own file so that the Content-Security-Policy
// in static/.htaccess needs no inline scripts: script-src 'self' https://cdn.paddle.com.
// paddle.js loads only when params.paddle.clientToken is set (data-token).
(() => {
  const root = document.getElementById('knx-shop');
  const state = document.getElementById('knx-shop-state');
  const list = document.getElementById('knx-shop-offers');
  const de = root.dataset.lang === 'de';
  const q = new URLSearchParams(location.hash.slice(1) || location.search);
  if (location.hash || location.search) history.replaceState(null, '', location.pathname);
  // Only an account ID as the app sends it; anything else is dropped, the purchase then
  // works like one without an account (licence by mail).
  if (q.get('user') && !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(q.get('user')) && !q.get('done')) q.delete('user');
  const say = (deText, enText) => { state.textContent = de ? deText : enText; };
  if (q.get('done')) return say(q.get('user') ? 'Danke! Tippe jetzt in der App auf „Käufe wiederherstellen“.' : 'Danke! Deine Lizenz kommt gleich per Mail. Falls nicht: Spam-Ordner prüfen oder an support@busclear.de schreiben.', q.get('user') ? 'Thank you! Now tap “Restore purchases” in the app.' : 'Thank you! Your license is on its way by email. If it does not arrive, check your spam folder or write to support@busclear.de.');
  if (!root.dataset.token) return say('Der Kauf für Windows ist bald verfügbar.', 'Buying for Windows is coming soon.');
  const script = document.createElement('script');
  script.src = 'https://cdn.paddle.com/paddle/v2/paddle.js';
  script.onerror = () => say('Die Kaufseite von Paddle lädt gerade nicht. Bitte später erneut versuchen.', 'Paddle’s checkout does not load right now. Please try again later.');
  script.onload = () => start(q, say);
  document.head.appendChild(script);
})();
function start(q, say) {
  const root = document.getElementById('knx-shop');
  const state = document.getElementById('knx-shop-state');
  const list = document.getElementById('knx-shop-offers');
  const de = root.dataset.lang === 'de';
  if (root.dataset.env === 'sandbox') Paddle.Environment.set('sandbox');
  Paddle.Initialize({ token: root.dataset.token });
  const period = { yearly: de ? 'pro Jahr' : 'per year', monthly: de ? 'pro Monat' : 'per month', lifetime: de ? 'einmalig' : 'one-time' };
  const open = (o) => Paddle.Checkout.open({
    items: [{ priceId: o.paddlePriceId, quantity: 1 }],
    customer: q.get('email') ? { email: q.get('email') } : undefined,
    // Marks the purchase as Busclear's (the webhook retries on an unknown price), the language
    // of the licence mail and, with an account, the account ID for RevenueCat.
    customData: { app: 'busclear', lang: root.dataset.lang, ...(q.get('user') ? { [root.dataset.key]: q.get('user') } : {}) },
    settings: { locale: de ? 'de' : 'en', successUrl: location.origin + location.pathname + (q.get('user') ? '?done=1&user=1' : '?done=1') },
  });
  fetch(root.dataset.offers).then((r) => r.json()).then((offers) => {
    const usable = offers.filter((o) => o.paddlePriceId);
    if (!usable.length) return say('Der Kauf für Windows ist bald verfügbar.', 'Buying for Windows is coming soon.');
    state.textContent = '';
    if (q.get('user')) {
      // The link decides who gets the purchase: say so before anything is paid.
      const account = document.getElementById('knx-shop-account');
      const id = q.get('user');
      const who = q.get('email') ? `${q.get('email')} (${de ? 'Konto' : 'account'} …${id.slice(-6)})` : `…${id.slice(-6)}`;
      account.textContent = de
        ? `Dieser Kauf wird dem Busclear-Konto ${who} gutgeschrieben. Öffne die Seite nur über „Plus und Pro“ in deiner App; kam der Link von jemand anderem, kaufe hier nicht.`
        : `This purchase is credited to the Busclear account ${who}. Only open this page from “Plus and Pro” in your app; if the link came from someone else, do not buy here.`;
      account.hidden = false;
    }
    for (const o of usable) {
      const li = document.createElement('li');
      const b = document.createElement('button');
      b.className = 'hz-button ' + (o.id === q.get('product') ? 'hz-button--primary' : 'hz-button--secondary');
      const name = o.id.startsWith('pro') ? 'Pro' : 'Plus';
      b.textContent = `${name} · ${de ? o.price : o.priceEn} ${period[o.period] ?? ''}`;
      b.onclick = () => open(o);
      li.appendChild(b);
      list.appendChild(li);
    }
    const chosen = usable.find((o) => o.id === q.get('product'));
    // Straight to the checkout only without an account: with one, the buyer first reads
    // the line above and chooses the offer.
    if (chosen && !q.get('user')) open(chosen);
  });
}
