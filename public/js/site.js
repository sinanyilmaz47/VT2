// Ana sayfa: paketler ve altyapı veritabanından gelir; satın alma ve ödeme procedure'ları çağırır
(function () {
  'use strict';
  var el = VT2.el, bosalt = VT2.bosalt, para = VT2.para, tarih = VT2.tarih, api = VT2.api;
  var DONEMLER = [1, 3, 6, 12, 24];
  var INDIRIM = { 6: '%5', 12: '%15', 24: '%25' };
  var durum = { paketler: [], donem: 12, kategori: 'Tümü' };

  var liste = document.getElementById('paket-liste');
  var pencere = document.getElementById('siparis');
  var govde = document.getElementById('siparis-govde');
  var pencereBaslik = document.getElementById('siparis-baslik');

  /* ---------------- Altyapı (vw_SunucuDoluluk) ---------------- */
  function altyapiYukle() {
    var kutu = document.getElementById('raf-liste');
    return api('/api/altyapi').then(function (v) {
      bosalt(kutu);
      var bos = 0;
      v.sunucular.forEach(function (s) {
        var sinif = s.Etiket === 'Dolu' ? 'dolu' : s.Etiket === 'Bakımda' ? 'bakim' : 'musait';
        if (sinif === 'musait') bos += s.Bos;
        var yuvalar = el('div', { class: 'yuvalar', 'aria-hidden': 'true' });
        for (var i = 0; i < s.Kapasite; i++) yuvalar.appendChild(el('span', { class: 'yuva' + (i < s.Kullanilan ? ' dolu' : '') }));
        kutu.appendChild(el('div', { class: 'sunucu ' + sinif },
          el('div', { class: 'sunucu-ust' },
            el('span', { class: 'sunucu-ad' }, s.SunucuAdi, el('span', { class: 'sunucu-yer' }, s.Lokasyon)),
            el('span', { class: 'sunucu-durum ' + sinif }, s.Etiket)),
          yuvalar,
          el('p', { class: 'sunucu-alt' }, s.Kullanilan + ' / ' + s.Kapasite + ' yer dolu' +
            (sinif === 'musait' ? ' · ' + s.Bos + ' boş' : sinif === 'dolu' ? ' · yeni hizmet açılmaz' : ' · yeni hizmet kabul etmiyor'))));
      });
      document.getElementById('say-sunucu').textContent = v.sunucular.length;
      document.getElementById('say-bos').textContent = bos;
    }).catch(function (h) {
      bosalt(kutu).appendChild(el('p', { class: 'raf-bos' }, 'Altyapı bilgisi alınamadı. ' + h.message));
    });
  }

  /* ---------------- Paketler ---------------- */
  function seciciCiz() {
    var k = bosalt(document.getElementById('kategori-secici'));
    var kategoriler = ['Tümü'];
    durum.paketler.forEach(function (p) { if (kategoriler.indexOf(p.kategori) < 0) kategoriler.push(p.kategori); });
    kategoriler.forEach(function (ad) {
      k.appendChild(el('button', { type: 'button', 'aria-pressed': String(durum.kategori === ad), onclick: function () { durum.kategori = ad; seciciCiz(); paketCiz(); } }, ad));
    });
    var d = bosalt(document.getElementById('donem-secici'));
    DONEMLER.forEach(function (ay) {
      d.appendChild(el('button', { type: 'button', 'aria-pressed': String(durum.donem === ay), onclick: function () { durum.donem = ay; seciciCiz(); paketCiz(); } },
        ay + ' ay', INDIRIM[ay] ? el('small', null, '−' + INDIRIM[ay]) : null));
    });
  }

  function paketCiz() {
    bosalt(liste);
    var gosterilen = durum.paketler.filter(function (p) { return durum.kategori === 'Tümü' || p.kategori === durum.kategori; });
    if (!gosterilen.length) { liste.appendChild(el('p', { class: 'yukleniyor' }, 'Bu kategoride satışta paket yok.')); return; }
    gosterilen.forEach(function (p) {
      var toplam = p.donemler[durum.donem], aylik = toplam / durum.donem, duz = p.aylikFiyat * durum.donem;
      liste.appendChild(el('article', { class: 'paket' + (p.oneCikan ? ' one-cikan' : '') },
        p.oneCikan ? el('span', { class: 'paket-rozet' }, 'Öne çıkan') : null,
        el('div', null, el('span', { class: 'paket-kategori' }, p.kategori), el('h3', null, p.ad)),
        el('div', null,
          el('p', { class: 'fiyat' }, el('strong', null, para(aylik).replace(' TL', '')), el('span', null, 'TL / ay')),
          el('p', { class: 'fiyat-alt' }, durum.donem === 1 ? 'Aylık ödeme' : [durum.donem + ' ay için toplam ' + para(toplam),
            duz - toplam > 0.005 ? [' · ', el('b', null, para(duz - toplam) + ' kazanç')] : null])),
        el('ul', { class: 'ozellik' },
          el('li', null, el('span', null, 'Disk alanı'), el('b', null, p.diskGB + ' GB')),
          el('li', null, el('span', null, 'Aylık trafik'), el('b', null, p.trafikGB === null ? 'Sınırsız' : p.trafikGB + ' GB')),
          el('li', null, el('span', null, 'Web sitesi'), el('b', null, p.siteSayisi)),
          el('li', null, el('span', null, 'E-posta hesabı'), el('b', null, p.epostaSayisi))),
        el('button', { class: 'dugme' + (p.oneCikan ? '' : ' ikincil'), type: 'button', onclick: function () { siparisAc(p); } }, 'Satın al')));
    });
  }

  function paketYukle() {
    bosalt(liste).appendChild(el('p', { class: 'yukleniyor' }, 'Paketler yükleniyor…'));
    return api('/api/paketler').then(function (v) {
      durum.paketler = v.paketler;
      document.getElementById('say-paket').textContent = v.paketler.length;
      seciciCiz(); paketCiz();
    }).catch(function (h) {
      bosalt(liste).appendChild(el('div', { class: 'liste-hata' }, el('p', null, 'Paketler yüklenemedi. ' + h.message),
        el('button', { class: 'dugme ikincil', type: 'button', onclick: paketYukle }, 'Tekrar dene')));
    });
  }

  /* ---------------- Sipariş penceresi ---------------- */
  function alan(etiket, girdi, ad) {
    return el('label', { class: 'alan', 'data-alan': ad }, el('span', null, etiket), girdi, el('span', { class: 'hata-metni gizli', role: 'alert' }));
  }
  function alanHatalari(form, hatalar) {
    form.querySelectorAll('[data-alan]').forEach(function (a) {
      var m = hatalar && hatalar[a.getAttribute('data-alan')], metin = a.querySelector('.hata-metni');
      a.classList.toggle('hatali', !!m); metin.classList.toggle('gizli', !m); metin.textContent = m || '';
    });
    var ilk = form.querySelector('.hatali input, .hatali select');
    if (ilk) ilk.focus();
  }

  function siparisAc(paket) {
    pencereBaslik.textContent = 'Sipariş: ' + paket.ad;
    var tutarYazi = el('strong');
    var donemSec = el('select', { name: 'donemAy' }, DONEMLER.map(function (ay) {
      return el('option', { value: ay, selected: ay === durum.donem }, ay + ' ay' + (INDIRIM[ay] ? ' (' + INDIRIM[ay] + ' indirim)' : ''));
    }));
    function tutarGuncelle() { tutarYazi.textContent = para(paket.donemler[donemSec.value]); }
    donemSec.addEventListener('change', tutarGuncelle); tutarGuncelle();

    var genelHata = el('div', { class: 'uyari-kutu hata gizli', role: 'alert' });
    var gonder = el('button', { class: 'dugme', type: 'submit' }, 'Siparişi tamamla');
    var form = el('form', { class: 'form', novalidate: true },
      el('div', { class: 'ozet-kutu' }, el('div', null, el('b', null, paket.ad), el('span', null, paket.kategori + ' · ' + paket.diskGB + ' GB disk')), tutarYazi),
      alan('Alan adı', el('input', { name: 'alanAdi', type: 'text', placeholder: 'ornek.com', autocomplete: 'off', autocapitalize: 'none', spellcheck: 'false', maxlength: 100, required: true }), 'alanAdi'),
      alan('Dönem', donemSec, 'donemAy'),
      el('div', { class: 'iki' },
        alan('Ad', el('input', { name: 'ad', type: 'text', autocomplete: 'given-name', maxlength: 50, required: true }), 'ad'),
        alan('Soyad', el('input', { name: 'soyad', type: 'text', autocomplete: 'family-name', maxlength: 50, required: true }), 'soyad')),
      el('div', { class: 'iki' },
        alan('E-posta', el('input', { name: 'eposta', type: 'email', autocomplete: 'email', maxlength: 120, required: true }), 'eposta'),
        alan('Telefon (isteğe bağlı)', el('input', { name: 'telefon', type: 'tel', autocomplete: 'tel', maxlength: 20 }), 'telefon')),
      genelHata,
      el('div', { class: 'form-alt' }, el('button', { class: 'dugme ikincil', type: 'button', onclick: function () { pencere.close(); } }, 'Vazgeç'), gonder));

    form.addEventListener('submit', function (o) {
      o.preventDefault();
      var v = {}; new FormData(form).forEach(function (d, k) { v[k] = d; });
      v.paketId = paket.id; v.donemAy = Number(v.donemAy);
      genelHata.classList.add('gizli'); alanHatalari(form, null);
      gonder.disabled = true; gonder.textContent = 'Sipariş oluşturuluyor…';
      api('/api/satin-al', v).then(function (s) { odemeAdimi(s); altyapiYukle(); }).catch(function (h) {
        gonder.disabled = false; gonder.textContent = 'Siparişi tamamla';
        if (h.veri && h.veri.alanlar) alanHatalari(form, h.veri.alanlar);
        else if (h.veri && h.veri.kod === 50103) alanHatalari(form, { alanAdi: h.message });
        else { genelHata.textContent = h.message; genelHata.classList.remove('gizli'); }
      });
    });

    bosalt(govde).appendChild(form);
    pencere.showModal();
    form.querySelector('input[name="alanAdi"]').focus();
  }

  function fis(s, ek) {
    return el('div', { class: 'fis' },
      el('div', null, el('span', null, 'Fatura no'), el('b', null, '#' + s.faturaNo)),
      el('div', null, el('span', null, 'Alan adı'), el('b', null, s.alanAdi)),
      el('div', null, el('span', null, 'Paket'), el('b', null, s.paket)),
      el('div', null, el('span', null, 'Sunucu konumu'), el('b', null, s.lokasyon)),
      el('div', null, el('span', null, 'Hizmet bitişi'), el('b', null, tarih(s.bitis))),
      el('div', null, el('span', null, 'Tutar'), el('b', null, para(s.tutar))),
      ek);
  }

  function odemeAdimi(s) {
    pencereBaslik.textContent = 'Hizmetiniz açıldı';
    var hata = el('div', { class: 'uyari-kutu hata gizli', role: 'alert' });
    var yontem = el('select', { name: 'yontem' }, ['Kredi Kartı', 'Havale/EFT', 'Bakiye'].map(function (y) { return el('option', { value: y }, y); }));
    var ode = el('button', { class: 'dugme', type: 'button' }, para(s.tutar) + ' öde');
    ode.addEventListener('click', function () {
      ode.disabled = true; ode.textContent = 'Ödeme alınıyor…'; hata.classList.add('gizli');
      api('/api/odeme', { odemeKodu: s.odemeKodu, yontem: yontem.value }).then(function (o) { bittiAdimi(s, o, yontem.value); }).catch(function (h) {
        ode.disabled = false; ode.textContent = para(s.tutar) + ' öde';
        hata.textContent = h.message; hata.classList.remove('gizli');
      });
    });
    bosalt(govde).appendChild(el('div', { class: 'form' },
      el('div', { class: 'uyari-kutu iyi' }, s.alanAdi + ' için hizmet açıldı ve faturanız kesildi.'),
      fis(s, el('div', null, el('span', null, 'Son ödeme tarihi'), el('b', null, tarih(s.sonOdeme)))),
      alan('Ödeme yöntemi', yontem, 'yontem'),
      el('p', { class: 'kucuk-not' }, 'Demo: kart bilgisi istenmez, gerçek para hareketi olmaz. Ödeme yalnız veritabanına kaydedilir.'),
      hata,
      el('div', { class: 'form-alt' }, el('button', { class: 'dugme ikincil', type: 'button', onclick: function () { pencere.close(); } }, 'Sonra öde'), ode)));
  }

  function bittiAdimi(s, o, yontem) {
    pencereBaslik.textContent = 'Ödeme alındı';
    bosalt(govde).appendChild(el('div', { class: 'form' },
      el('div', { class: 'uyari-kutu iyi' }, 'Ödemeniz kaydedildi. Fatura durumu: ' + o.faturaDurumu + '.'),
      fis(s, [el('div', null, el('span', null, 'Ödeme yöntemi'), el('b', null, yontem)),
              el('div', null, el('span', null, 'Kalan borç'), el('b', null, para(o.kalan)))]),
      el('div', { class: 'form-alt' }, el('button', { class: 'dugme', type: 'button', onclick: function () { pencere.close(); } }, 'Tamam'))));
  }

  document.getElementById('siparis-kapat').addEventListener('click', function () { pencere.close(); });
  pencere.addEventListener('click', function (o) { if (o.target === pencere) pencere.close(); });

  paketYukle();
  altyapiYukle();
})();
