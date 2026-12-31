// Ortak yardımcılar: tema, güvenli DOM üretimi, biçimlendirme, API çağrısı
(function () {
  'use strict';
  var kayitli = null;
  try { kayitli = localStorage.getItem('vt2-tema'); } catch (e) { /* özel modda kapalı olabilir */ }
  var koyu = kayitli ? kayitli === 'koyu' : window.matchMedia('(prefers-color-scheme: dark)').matches;
  document.documentElement.setAttribute('data-tema', koyu ? 'koyu' : 'acik');

  // el('div', {class:'x', onclick: fn}, 'metin', başkaEleman)  — veriler her zaman textContent olarak girer
  function el(etiket, ozellik) {
    var d = document.createElement(etiket), i, k;
    if (ozellik) for (k in ozellik) {
      var v = ozellik[k];
      if (v === null || v === undefined || v === false) continue;
      if (k.slice(0, 2) === 'on') d.addEventListener(k.slice(2), v);
      else if (k === 'class') d.className = v;
      else if (k === 'value') d.value = v;
      else if (k === 'checked' || k === 'disabled' || k === 'selected') d[k] = !!v;
      else d.setAttribute(k, v === true ? '' : v);
    }
    for (i = 2; i < arguments.length; i++) ekle(d, arguments[i]);
    return d;
  }
  function ekle(d, c) {
    if (c === null || c === undefined || c === false) return;
    if (Array.isArray(c)) c.forEach(function (x) { ekle(d, x); });
    else d.appendChild(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  function bosalt(d) { while (d.firstChild) d.removeChild(d.firstChild); return d; }

  var paraBicim = new Intl.NumberFormat('tr-TR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  function para(n) { return paraBicim.format(Number(n)) + ' TL'; }
  function tarih(s) { var p = String(s).slice(0, 10).split('-'); return p.length === 3 ? p[2] + '.' + p[1] + '.' + p[0] : s; }

  // JSON API çağrısı; hata durumunda { durum, veri } ile reddeder
  function api(yol, govde) {
    var secenek = { headers: { 'Accept': 'application/json' }, credentials: 'same-origin' };
    if (govde !== undefined) { secenek.method = 'POST'; secenek.headers['Content-Type'] = 'application/json'; secenek.body = JSON.stringify(govde); }
    return fetch(yol, secenek).then(function (y) {
      return y.json().catch(function () { return {}; }).then(function (veri) {
        if (!y.ok) { var h = new Error(veri.hata || 'İstek başarısız oldu (' + y.status + ').'); h.durum = y.status; h.veri = veri; throw h; }
        return veri;
      });
    }, function () { throw new Error('Sunucuya ulaşılamadı. Bağlantınızı kontrol edip tekrar deneyin.'); });
  }

  document.addEventListener('click', function (o) {
    var d = o.target.closest('[data-tema-degistir]');
    if (!d) return;
    var yeni = document.documentElement.getAttribute('data-tema') === 'koyu' ? 'acik' : 'koyu';
    document.documentElement.setAttribute('data-tema', yeni);
    try { localStorage.setItem('vt2-tema', yeni); } catch (e) { /* yok say */ }
  });

  window.VT2 = { el: el, bosalt: bosalt, para: para, tarih: tarih, api: api };
})();
