// Veritabanı paneli. İstemci SQL göndermez: yalnız eylem kimliği + parametre değerleri gider.
(function () {
  'use strict';
  var el = VT2.el, bosalt = VT2.bosalt, api = VT2.api;
  var $ = function (id) { return document.getElementById(id); };
  var durum = { eylemler: [], secenekler: {}, secili: null, suzgec: 'Tümü', degerler: {}, nesneler: null, tablo: 'Musteri', nesne: null };

  /* ---------------- Oturum ---------------- */
  function ekran(giris) { $('giris-ekrani').classList.toggle('gizli', giris); $('panel').classList.toggle('gizli', !giris); }
  function oturumBitti(h) { if (h && h.durum === 401) { ekran(false); $('giris-sifre').focus(); return true; } return false; }

  $('giris-form').addEventListener('submit', function (o) {
    o.preventDefault();
    var dugme = $('giris-dugme'), hata = $('giris-hata');
    hata.classList.add('gizli'); dugme.disabled = true; dugme.textContent = 'Giriş yapılıyor…';
    api('/api/panel/giris', { sifre: $('giris-sifre').value }).then(function () {
      $('giris-sifre').value = ''; ekran(true); return baslat();
    }).catch(function (h) { hata.textContent = h.message; hata.classList.remove('gizli'); })
      .then(function () { dugme.disabled = false; dugme.textContent = 'Giriş yap'; });
  });
  $('cikis').addEventListener('click', function () { api('/api/panel/cikis', {}).then(function () { ekran(false); }, function () { ekran(false); }); });

  /* ---------------- SQL renklendirme (yalnız görüntü) ---------------- */
  var ANAHTAR = /^(SELECT|FROM|WHERE|AND|OR|NOT|IN|IS|NULL|AS|ON|JOIN|LEFT|RIGHT|INNER|OUTER|CROSS|APPLY|GROUP|ORDER|BY|DESC|ASC|TOP|INSERT|INTO|VALUES|UPDATE|SET|DELETE|EXEC|EXECUTE|CREATE|ALTER|PROCEDURE|FUNCTION|TRIGGER|VIEW|TABLE|RETURNS|RETURN|BEGIN|END|TRY|CATCH|TRANSACTION|COMMIT|ROLLBACK|THROW|IF|ELSE|WHILE|DECLARE|CASE|WHEN|THEN|EXISTS|UNION|ALL|DISTINCT|AFTER|INSTEAD|OF|FOR|WITH|OUTPUT|CURSOR|OPEN|CLOSE|FETCH|NEXT|DEALLOCATE|LOCAL|FAST_FORWARD|NOCOUNT|XACT_ABORT|TRUNCATE|OWNER|UPDLOCK|HOLDLOCK|INT|BIT|DATE|DECIMAL|NVARCHAR|VARCHAR|DATETIME2|PRIMARY|KEY|HAVING|LIKE|BETWEEN|COLLATE|CHAR)$/i;
  function sqlBlok(metin, uzun) {
    var pre = el('pre', { class: 'sql' + (uzun ? ' uzun' : ''), tabindex: '0' });
    var desen = /(--[^\n]*|\/\*[\s\S]*?\*\/)|(N?'(?:[^']|'')*')|(@@?[A-Za-z_][A-Za-z0-9_]*)|\b(\d+(?:\.\d+)?)\b|([A-Za-z_][A-Za-z0-9_]*)/g;
    var son = 0, m;
    while ((m = desen.exec(metin))) {
      if (m.index > son) pre.appendChild(document.createTextNode(metin.slice(son, m.index)));
      var sinif = m[1] ? 'c' : m[2] ? 's' : m[3] ? 'p' : m[4] ? 'n' : ANAHTAR.test(m[5]) ? 'k' : null;
      pre.appendChild(sinif ? el('span', { class: sinif }, m[0]) : document.createTextNode(m[0]));
      son = desen.lastIndex;
    }
    if (son < metin.length) pre.appendChild(document.createTextNode(metin.slice(son)));
    return pre;
  }

  /* ---------------- Tablo çizimi ve önce/sonra karşılaştırması ---------------- */
  function hucre(v) {
    if (v === null || v === undefined) return el('td', { class: 'bos' }, 'NULL');
    return el('td', { class: typeof v === 'number' ? 'sayi' : null, title: String(v).length > 40 ? String(v) : null }, String(v));
  }
  // isaret(satir) → { sinif, degisen: {kolonIndeksi: eskiDeger} }
  function tabloCiz(t, isaret, bosMetin) {
    if (!t.satirlar.length) return el('div', { class: 'tablo-sar' }, el('p', { class: 'tablo-bos' }, bosMetin || 'Satır yok.'));
    var govde = el('tbody');
    t.satirlar.forEach(function (s) {
      var i = isaret ? isaret(s) : null;
      var tr = el('tr', { class: i && i.sinif });
      s.forEach(function (v, k) {
        var td = hucre(v);
        if (i && i.degisen && Object.prototype.hasOwnProperty.call(i.degisen, k)) {
          td.classList.add('degisen');
          td.appendChild(el('small', null, 'önce: ' + (i.degisen[k] === null ? 'NULL' : i.degisen[k])));
        }
        tr.appendChild(td);
      });
      govde.appendChild(tr);
    });
    return el('div', { class: 'tablo-sar', tabindex: '0' },
      el('table', { class: 'veri' }, el('thead', null, el('tr', null, t.kolonlar.map(function (k) { return el('th', { scope: 'col' }, k); }))), govde));
  }

  function karsilastir(tb) {
    var ai = tb.sonra.kolonlar.indexOf(tb.anahtar);
    var onceHarita = {}, sonraHarita = {};
    tb.once.satirlar.forEach(function (s) { onceHarita[s[ai]] = s; });
    tb.sonra.satirlar.forEach(function (s) { sonraHarita[s[ai]] = s; });
    var say = { yeni: 0, degisen: 0, silinen: 0 }, fark = {};
    tb.sonra.satirlar.forEach(function (s) {
      var o = onceHarita[s[ai]];
      if (!o) { fark[s[ai]] = { sinif: 'yeni' }; say.yeni++; return; }
      var d = {}, var_ = false;
      s.forEach(function (v, k) { if (v !== o[k]) { d[k] = o[k]; var_ = true; } });
      if (var_) { fark[s[ai]] = { degisen: d }; say.degisen++; }
    });
    tb.once.satirlar.forEach(function (s) { if (!sonraHarita[s[ai]]) say.silinen++; });
    return { ai: ai, fark: fark, say: say, sonraHarita: sonraHarita, toplam: say.yeni + say.degisen + say.silinen };
  }

  function onceSonraBlok(tb) {
    var k = karsilastir(tb);
    var blok = el('div', { class: 'blok' });
    var ozet = k.toplam === 0 ? el('span', { class: 'rozet' }, 'değişiklik yok')
      : [k.say.yeni ? el('span', { class: 'rozet iyi' }, k.say.yeni + ' yeni satır') : null,
         k.say.degisen ? el('span', { class: 'rozet uyari' }, k.say.degisen + ' değişen satır') : null,
         k.say.silinen ? el('span', { class: 'rozet hata' }, k.say.silinen + ' silinen satır') : null];
    blok.appendChild(el('div', { class: 'blok-baslik' }, el('h3', { class: 'mono' }, 'dbo.' + tb.ad), ozet));

    var yalnizDegisen = k.toplam > 0 && tb.sonra.satirlar.length > 8;
    var govde = el('div');
    function ciz() {
      bosalt(govde);
      var ilgili = function (s) { return !yalnizDegisen || k.fark[s[k.ai]] || !k.sonraHarita[s[k.ai]]; };
      var once = { kolonlar: tb.once.kolonlar, satirlar: tb.once.satirlar.filter(function (s) { return !yalnizDegisen || k.fark[s[k.ai]] && k.fark[s[k.ai]].degisen || !k.sonraHarita[s[k.ai]]; }) };
      var sonra = { kolonlar: tb.sonra.kolonlar, satirlar: tb.sonra.satirlar.filter(ilgili) };
      govde.appendChild(el('div', { class: 'once-sonra' },
        el('div', null, el('h4', null, 'ÖNCE'), tabloCiz(once, function (s) { return k.sonraHarita[s[k.ai]] ? null : { sinif: 'silinen' }; },
          yalnizDegisen ? 'Değişen satırların önceki hali yok (yalnız yeni satır eklendi).' : 'Tablo boştu.')),
        el('div', null, el('h4', null, 'SONRA'), tabloCiz(sonra, function (s) { return k.fark[s[k.ai]] || null; }, 'Tablo boş.'))));
      if (k.toplam > 0 && tb.sonra.satirlar.length > 8) {
        govde.appendChild(el('button', { class: 'baglanti-dugme', type: 'button', onclick: function () { yalnizDegisen = !yalnizDegisen; ciz(); } },
          yalnizDegisen ? 'Tablonun tamamını göster (' + tb.sonra.satirlar.length + ' satır)' : 'Yalnız değişen satırları göster'));
      }
    }
    if (k.toplam === 0) {
      var acik = false, ic = el('div');
      govde.appendChild(el('p', { class: 'soluk' }, 'Önceki ve sonraki hali aynı: bu tabloda hiçbir satır değişmedi.'));
      govde.appendChild(el('button', { class: 'baglanti-dugme', type: 'button', onclick: function (o) {
        acik = !acik; bosalt(ic); o.target.textContent = acik ? 'Tabloyu gizle' : 'Tabloyu göster (' + tb.sonra.satirlar.length + ' satır)';
        if (acik) ic.appendChild(tabloCiz(tb.sonra));
      } }, 'Tabloyu göster (' + tb.sonra.satirlar.length + ' satır)'));
      govde.appendChild(ic);
    } else ciz();
    blok.appendChild(govde);
    return blok;
  }

  /* ---------------- İşlemler sekmesi ---------------- */
  var GRUPLAR = ['Procedure', 'Trigger', 'Fonksiyon', 'View'];
  function eylemListesi() {
    var s = bosalt($('suzgec'));
    ['Tümü'].concat(GRUPLAR).forEach(function (g) {
      s.appendChild(el('button', { class: 'hap', type: 'button', 'aria-pressed': String(durum.suzgec === g), onclick: function () { durum.suzgec = g; eylemListesi(); } }, g));
    });
    var kutu = bosalt($('eylemler'));
    GRUPLAR.forEach(function (g) {
      if (durum.suzgec !== 'Tümü' && durum.suzgec !== g) return;
      kutu.appendChild(el('p', { class: 'grup-baslik' }, g === 'Trigger' ? 'TRIGGER TESTLERİ' : g.toLocaleUpperCase('tr') + (g === 'View' ? 'LAR' : g === 'Fonksiyon' ? 'LAR' : "'LAR")));
      durum.eylemler.filter(function (e) { return e.grup === g; }).forEach(function (e) {
        kutu.appendChild(el('button', { class: 'eylem', type: 'button', 'aria-current': String(durum.secili === e.id), onclick: function () { eylemSec(e.id); } },
          el('b', null, e.baslik, e.kural ? el('span', { class: 'rozet uyari' }, 'kural') : null), el('span', { class: 'mono' }, e.nesne)));
      });
    });
  }

  function girdiOlustur(p, degerler) {
    var v = Object.prototype.hasOwnProperty.call(degerler, p.ad) ? degerler[p.ad] : p.varsayilan;
    var girdi;
    if (p.tip === 'bit') {
      girdi = el('input', { type: 'checkbox', name: p.ad, checked: !!v });
      return el('label', { class: 'onay' }, girdi, p.etiket);
    }
    if (p.kaynak || p.secenekler) {
      var liste = p.kaynak ? (durum.secenekler[p.kaynak] || []) : p.secenekler.map(function (x) { return { deger: x, etiket: p.ad === 'DonemAy' ? x + ' ay' : String(x) }; });
      girdi = el('select', { name: p.ad },
        p.bosOlabilir ? el('option', { value: '' }, '(seçilmedi — NULL)') : null,
        liste.map(function (o) { return el('option', { value: o.deger, selected: String(o.deger) === String(v) }, o.etiket); }));
    } else if (p.tip === 'nvarchar' && p.uzunluk > 200) {
      girdi = el('textarea', { name: p.ad, maxlength: p.uzunluk }); girdi.value = v === undefined ? '' : v;
    } else {
      girdi = el('input', { type: 'text', name: p.ad, maxlength: p.uzunluk || 12, value: v === undefined ? '' : v, inputmode: p.tip === 'para' ? 'decimal' : p.tip === 'int' ? 'numeric' : null, autocomplete: 'off', spellcheck: 'false' });
    }
    return el('label', { class: 'alan' + (p.uzunluk > 200 ? ' genis' : '') }, el('span', null, p.etiket + '  ', el('code', null, '@' + p.ad)), girdi);
  }

  function formDegerleri(form, e) {
    var v = {};
    e.params.forEach(function (p) { var g = form.elements[p.ad]; v[p.ad] = p.tip === 'bit' ? g.checked : g.value; });
    return v;
  }

  function eylemSec(id, koru) {
    var e = durum.eylemler.filter(function (x) { return x.id === id; })[0];
    if (!e) return;
    durum.secili = id; eylemListesi();
    var onceki = durum.degerler[id] || {};
    var form = el('form', { novalidate: true });
    var dugme = el('button', { class: 'dugme', type: 'submit' }, 'Çalıştır');
    var bilgi = el('span', { class: 'soluk' }, e.tablolar.length ? 'Önce/sonra izlenecek: ' + e.tablolar.join(', ') : 'Yalnız okur; tablo değiştirmez.');
    form.appendChild(el('div', { class: 'eylem-baslik' }, el('h2', null, e.baslik), el('span', { class: 'rozet bilgi mono' }, e.nesne), e.kural ? el('span', { class: 'rozet uyari' }, 'iş kuralı') : null));
    form.appendChild(el('p', { class: 'eylem-aciklama' }, e.aciklama));
    if (e.params.length) form.appendChild(el('div', { class: 'param-izgara' }, e.params.map(function (p) { return girdiOlustur(p, onceki); })));
    form.appendChild(el('div', { class: 'calistir-satir' }, dugme, bilgi));
    form.addEventListener('submit', function (o) {
      o.preventDefault();
      var degerler = formDegerleri(form, e);
      durum.degerler[id] = degerler;
      dugme.disabled = true; dugme.textContent = 'Çalışıyor…';
      api('/api/panel/calistir', { eylem: id, parametreler: degerler }).then(function (c) {
        sonucCiz(e, c);
        return Promise.all([secenekYukle(), ozetYukle()]).then(function () { eylemSec(id, true); });
      }).catch(function (h) {
        if (oturumBitti(h)) return;
        bosalt($('sonuc')).appendChild(el('div', { class: 'durum-kutu uyari', role: 'alert' }, el('b', null, 'İşlem çalıştırılamadı'), el('p', null, h.message)));
        dugme.disabled = false; dugme.textContent = 'Çalıştır';
      });
    });
    bosalt($('eylem-kart')).appendChild(form);
    if (!koru) bosalt($('sonuc'));
  }

  function sonucCiz(e, c) {
    var kart = el('div', { class: 'kart sonuc-kart' });

    // 1) Sonuç
    kart.appendChild(c.basarili
      ? el('div', { class: 'durum-kutu iyi', role: 'status' }, el('b', null, 'Başarılı'), el('p', null, 'Komut hatasız tamamlandı (' + c.sureMs + ' ms).'))
      : el('div', { class: 'durum-kutu hata', role: 'alert' },
          el('b', null, (c.hata.isKurali ? 'İş kuralı engelledi' : 'Veritabanı hatası') + ' — hata ' + c.hata.numara),
          el('p', null, c.hata.mesaj),
          el('p', { class: 'mono' }, (c.hata.nesne ? 'Hatayı fırlatan: ' + c.hata.nesne + (c.hata.satir ? ', satır ' + c.hata.satir : '') + ' · ' : '') + 'Transaction geri alındı (ROLLBACK).')));

    // 2) Çalışan SQL
    var sqlBolum = el('div', { class: 'blok' }, el('div', { class: 'blok-baslik' }, el('h3', null, 'Çalışan SQL'), el('span', { class: 'rozet' }, 'parametreli sorgu')), sqlBlok(c.sql));
    if (c.parametreler.length) {
      sqlBolum.appendChild(el('div', { class: 'param-tablo' }, tabloCiz({ kolonlar: ['Parametre', 'Tip', 'Gönderilen değer'], satirlar: c.parametreler.map(function (p) { return [p.ad, p.tip, p.deger]; }) })));
      sqlBolum.appendChild(el('p', { class: 'soluk' }, 'Değerler SQL metnine yapıştırılmaz; sürücü onları tipli parametre olarak ayrı gönderir (sp_executesql). Bu yüzden SQL injection mümkün değildir.'));
    }
    if (c.icSql) { sqlBolum.appendChild(el('p', { class: 'soluk' }, 'Test procedure\'ünün içinde çalışan komut:')); sqlBolum.appendChild(sqlBlok(c.icSql)); }
    kart.appendChild(sqlBolum);

    // 3) Dönen sonuç kümeleri
    if (c.sonuclar.length) {
      kart.appendChild(el('div', { class: 'blok' }, el('div', { class: 'blok-baslik' }, el('h3', null, 'Dönen sonuç'), el('span', { class: 'rozet' }, c.sonuclar[0].satirlar.length + ' satır')),
        c.sonuclar.map(function (t) { return tabloCiz(t, null, 'Sorgu satır döndürmedi.'); })));
    }
    if (c.mesajlar.length) kart.appendChild(el('div', { class: 'blok' }, el('h3', null, 'Sunucu mesajları'), sqlBlok(c.mesajlar.join('\n'))));

    // 4) Önce / sonra
    if (c.tablolar.length) {
      kart.appendChild(el('div', { class: 'blok' },
        el('div', { class: 'blok-baslik' }, el('h3', null, 'Tabloların önceki ve sonraki hali')),
        el('div', { class: 'aciklama-satir' }, el('span', null, el('i', { class: 'y' }), 'yeni satır'), el('span', null, el('i', { class: 'd' }), 'değişen hücre'), el('span', null, el('i', { class: 's' }), 'silinen satır')),
        c.tablolar.map(onceSonraBlok)));
    }

    // 5) Loglar
    kart.appendChild(el('div', { class: 'blok' },
      el('div', { class: 'blok-baslik' }, el('h3', null, 'Bu işlemin yazdığı loglar'), el('span', { class: 'rozet' }, c.loglar.satirlar.length + ' satır')),
      tabloCiz(c.loglar, function (s) { return s[3] === 'HATA' ? { sinif: 'silinen-degil hata-satir' } : null; }, 'Bu işlem log yazmadı (yalnız okuma).')));

    bosalt($('sonuc')).appendChild(kart);
    kart.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  /* ---------------- Veri yükleme ---------------- */
  function secenekYukle() { return api('/api/panel/secenekler').then(function (v) { durum.secenekler = v; }); }
  function ozetYukle() {
    return api('/api/panel/ozet').then(function (o) {
      var k = bosalt($('ozet'));
      [['Musteri', 'müşteri'], ['AktifHizmet', 'aktif hizmet'], ['AskidaHizmet', 'askıda hizmet'], ['AcikFatura', 'açık fatura'],
       ['AcikBorc', 'açık borç (TL)'], ['AskiyaUygun', 'askıya alınabilir', true], ['AcikTalep', 'açık destek talebi'], ['LogSatiri', 'log satırı']].forEach(function (x) {
        var deger = x[0] === 'AcikBorc' ? VT2.para(o[x[0]]).replace(' TL', '') : o[x[0]];
        k.appendChild(el('div', { class: x[2] && o[x[0]] > 0 ? 'dikkat' : null }, el('b', null, deger), el('span', null, x[1])));
      });
    });
  }

  /* ---------------- Tablolar sekmesi ---------------- */
  var tabloAdlari = null;
  function tabloSekmesi() {
    var hazir = tabloAdlari ? Promise.resolve(tabloAdlari) : api('/api/panel/tablolar').then(function (v) { tabloAdlari = v; return v; });
    return hazir.then(function (v) {
      var s = bosalt($('tablo-secici'));
      v.tablolar.concat(v.viewlar).forEach(function (ad) {
        s.appendChild(el('button', { class: 'hap mono', type: 'button', 'aria-pressed': String(durum.tablo === ad), onclick: function () { durum.tablo = ad; tabloSekmesi(); } }, ad));
      });
      return api('/api/panel/tablo/' + encodeURIComponent(durum.tablo));
    }).then(function (t) {
      bosalt($('tablo-govde')).appendChild(el('div', { class: 'blok' },
        el('div', { class: 'blok-baslik' }, el('h2', { class: 'mono' }, 'dbo.' + t.ad), el('span', { class: 'rozet bilgi' }, t.tur), el('span', { class: 'rozet' }, t.satirlar.length + ' satır')),
        sqlBlok('SELECT * FROM dbo.' + t.ad + ';'), tabloCiz(t)));
    }).catch(function (h) { if (!oturumBitti(h)) bosalt($('tablo-govde')).appendChild(el('div', { class: 'durum-kutu uyari' }, h.message)); });
  }

  /* ---------------- Kaynak kod sekmesi ---------------- */
  function kaynakSekmesi() {
    var hazir = durum.nesneler ? Promise.resolve() : api('/api/panel/nesneler').then(function (v) { durum.nesneler = v.nesneler; durum.nesne = v.nesneler[0].Ad; });
    return hazir.then(function () {
      var liste = bosalt($('nesne-liste')), tur = '';
      durum.nesneler.forEach(function (n) {
        if (n.Tur !== tur) { tur = n.Tur; liste.appendChild(el('p', { class: 'grup-baslik' }, tur.toLocaleUpperCase('tr'))); }
        liste.appendChild(el('button', { class: 'eylem', type: 'button', 'aria-current': String(durum.nesne === n.Ad), onclick: function () { durum.nesne = n.Ad; kaynakSekmesi(); } },
          el('b', { class: 'mono' }, n.Ad), n.Tablo ? el('span', { class: 'mono' }, 'tablo: ' + n.Tablo) : null));
      });
      var n = durum.nesneler.filter(function (x) { return x.Ad === durum.nesne; })[0];
      bosalt($('nesne-govde')).appendChild(el('div', { class: 'blok' },
        el('div', { class: 'blok-baslik' }, el('h2', { class: 'mono' }, 'dbo.' + n.Ad), el('span', { class: 'rozet bilgi' }, n.Tur), el('span', { class: 'soluk' }, 'sys.sql_modules içindeki tanım (salt okunur)')),
        sqlBlok(n.Kod.trim(), true)));
    }).catch(function (h) { if (!oturumBitti(h)) bosalt($('nesne-govde')).appendChild(el('div', { class: 'durum-kutu uyari' }, h.message)); });
  }

  /* ---------------- Şema sekmesi ---------------- */
  var semaYuklendi = false;
  function semaSekmesi() {
    if (semaYuklendi) return Promise.resolve();
    return Promise.all([fetch('/img/er.svg').then(function (y) { return y.text(); }), api('/api/panel/sema')]).then(function (v) {
      var svg = new DOMParser().parseFromString(v[0], 'image/svg+xml').documentElement;
      var stil = svg.querySelector('style'); if (stil) stil.remove();          // CSP satır içi stile izin vermez; kurallar panel.css'te
      bosalt($('er')).appendChild(document.importNode(svg, true));
      var s = v[1], izgara = el('div', { class: 'sema-izgara' }), adlar = [];
      s.kolonlar.forEach(function (k) { if (adlar.indexOf(k.Tablo) < 0) adlar.push(k.Tablo); });
      adlar.forEach(function (ad) {
        var kolonlar = s.kolonlar.filter(function (k) { return k.Tablo === ad; });
        var kisit = s.kisitlar.filter(function (k) { return k.Tablo === ad && k.Tur === 'CHECK'; });
        var indeks = s.indeksler.filter(function (k) { return k.Tablo === ad; });
        izgara.appendChild(el('div', { class: 'kart' }, el('h3', null, ad),
          tabloCiz({ kolonlar: ['Kolon', 'Tip', 'Boş', 'Anahtar'], satirlar: kolonlar.map(function (k) {
            return [k.Kolon, k.Tip + (k.Kimlik ? ' IDENTITY' : ''), k.Bos ? 'evet' : 'hayır', (k.PK ? 'PK ' : '') + (k.FK ? 'FK → ' + k.FK : '')]; }) }),
          el('div', { class: 'kisit' }, el('b', null, 'CHECK kısıtları (' + kisit.length + ')'), kisit.map(function (k) { return el('div', null, k.Ad + ' ', el('code', null, k.Tanim)); })),
          el('div', { class: 'kisit' }, el('b', null, 'İndeksler (' + indeks.length + ')'), indeks.map(function (k) {
            return el('div', null, k.Ad + ' ', el('code', null, k.Tur + ' (' + k.Kolonlar + ')' + (k.Dahil ? ' INCLUDE (' + k.Dahil + ')' : '') + (k.Filtre ? ' WHERE ' + k.Filtre : ''))); }))));
      });
      bosalt($('sema-govde')).appendChild(izgara);
      semaYuklendi = true;
    }).catch(function (h) { if (!oturumBitti(h)) bosalt($('sema-govde')).appendChild(el('div', { class: 'durum-kutu uyari' }, h.message)); });
  }

  /* ---------------- Loglar sekmesi ---------------- */
  function logSekmesi() {
    return api('/api/panel/tablo/IslemLog').then(function (t) { bosalt($('log-govde')).appendChild(tabloCiz(t, null, 'Log boş.')); })
      .catch(function (h) { if (!oturumBitti(h)) bosalt($('log-govde')).appendChild(el('div', { class: 'durum-kutu uyari' }, h.message)); });
  }
  $('log-yenile').addEventListener('click', logSekmesi);

  /* ---------------- Sekmeler ---------------- */
  var SEKME = { islemler: function () { return Promise.resolve(); }, tablolar: tabloSekmesi, kaynak: kaynakSekmesi, sema: semaSekmesi, loglar: logSekmesi };
  $('sekmeler').addEventListener('click', function (o) {
    var d = o.target.closest('button[data-sekme]'); if (!d) return;
    var ad = d.getAttribute('data-sekme');
    document.querySelectorAll('#sekmeler button').forEach(function (b) { b.setAttribute('aria-pressed', String(b === d)); });
    Object.keys(SEKME).forEach(function (k) { $('sekme-' + k).classList.toggle('gizli', k !== ad); });
    SEKME[ad]();
  });

  function baslat() {
    return Promise.all([api('/api/panel/eylemler'), secenekYukle(), ozetYukle()]).then(function (v) {
      durum.eylemler = v[0].eylemler;
      eylemSec(durum.secili || 'satin-al');
    }).catch(function (h) { if (!oturumBitti(h)) bosalt($('eylem-kart')).appendChild(el('div', { class: 'durum-kutu uyari', role: 'alert' }, el('b', null, 'Panel yüklenemedi'), el('p', null, h.message))); });
  }

  api('/api/panel/ben').then(function (v) { ekran(v.giris); if (v.giris) return baslat(); $('giris-sifre').focus(); })
    .catch(function () { ekran(false); });
})();
