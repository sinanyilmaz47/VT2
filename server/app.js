// Hosting Otomasyonu — Express sunucusu
// Açık uçlar:   /api/paketler, /api/altyapi, /api/satin-al, /api/odeme
// Panel uçları: /api/panel/*  (parola ile giriş gerekir)
const path = require('path');
const crypto = require('crypto');
const express = require('express');
const { sql, havuz } = require('./db');
const { EYLEMLER, HARITA, parametreleriHazirla, bagla, gosterim, DONEMLER, YONTEMLER } = require('./eylemler');

const app = express();
const PORT = parseInt(process.env.PORT || '3000', 10);
const GUVENLI_CEREZ = process.env.GUVENLI_CEREZ === '1';
const OTURUM_ANAHTARI = process.env.OTURUM_ANAHTARI || crypto.randomBytes(32).toString('hex');
const OTURUM_SURESI = 8 * 60 * 60 * 1000;
const CEREZ = 'vt2_oturum';

app.disable('x-powered-by');
app.set('trust proxy', parseInt(process.env.GUVENILEN_PROXY || '0', 10) || false);

/* İsteğe bağlı: uygulama yalnız kendi ters vekilinden (nginx) gelen istekleri kabul etsin.
   PROXY_ANAHTARI tanımlıysa her istekte X-VT2-Anahtar başlığı bu değerle gelmelidir;
   böylece uygulamanın portuna doğrudan (TLS'siz) erişim işe yaramaz. Yerel kurulumda boş bırakılır. */
const PROXY_ANAHTARI = process.env.PROXY_ANAHTARI || '';
if (PROXY_ANAHTARI) {
  const beklenen = Buffer.from(PROXY_ANAHTARI);
  app.use((req, res, next) => {
    const gelen = Buffer.from(String(req.get('x-vt2-anahtar') || ''));
    if (gelen.length !== beklenen.length || !crypto.timingSafeEqual(gelen, beklenen)) return res.status(403).type('text/plain').send('Erisim yok');
    next();
  });
}

/* ------------------------------- Güvenlik başlıkları ------------------------------- */
app.use((req, res, next) => {
  res.set({
    'Content-Security-Policy': "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'",
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'same-origin',
  });
  next();
});
app.use(express.json({ limit: '10kb' }));

/* ------------------------------- Yardımcılar ------------------------------- */
// Bellek içi basit hız sınırı (IP + anahtar başına)
const sayaclar = new Map();
function hizSiniri(anahtar, adet, pencereMs) {
  return (req, res, next) => {
    const k = anahtar + '|' + req.ip, simdi = Date.now();
    let s = sayaclar.get(k);
    if (!s || s.bitis < simdi) { s = { n: 0, bitis: simdi + pencereMs }; sayaclar.set(k, s); }
    if (++s.n > adet) {
      res.set('Retry-After', String(Math.ceil((s.bitis - simdi) / 1000)));
      return res.status(429).json({ hata: 'Çok fazla istek gönderildi. Biraz sonra tekrar deneyin.' });
    }
    next();
  };
}
setInterval(() => { const t = Date.now(); for (const [k, s] of sayaclar) if (s.bitis < t) sayaclar.delete(k); }, 60000).unref();

// Durum değiştiren istekler: JSON gövde + aynı kaynaktan gelmeli (CSRF önlemi; çerez ayrıca SameSite=Strict)
function ayniKaynak(req, res, next) {
  if (!req.is('application/json')) return res.status(415).json({ hata: 'İstek gövdesi JSON olmalı.' });
  const kaynak = req.get('origin');
  if (kaynak) {
    let h; try { h = new URL(kaynak).host; } catch { h = null; }
    if (h !== req.get('host')) return res.status(403).json({ hata: 'İstek başka bir siteden geldi.' });
  }
  next();
}

const sar = (fn) => (req, res, next) => fn(req, res, next).catch(next);

// SQL Server'dan gelen değeri ekranda gösterilecek metne çevirir
function bicimle(v, tip) {
  if (v === null || v === undefined) return null;
  if (v instanceof Date) {
    const iso = v.toISOString();
    return tip === sql.Date ? iso.slice(0, 10) : iso.slice(0, 19).replace('T', ' ');
  }
  if (typeof v === 'boolean') return v ? 1 : 0;
  if (typeof v === 'number' && (tip === sql.Decimal || tip === sql.Numeric || tip === sql.Money)) return v.toFixed(2);
  return v;
}
function tablo(rs) {
  if (!rs || !rs.columns) return { kolonlar: [], satirlar: [] };
  const kolonlar = Object.values(rs.columns).sort((a, b) => a.index - b.index);
  return { kolonlar: kolonlar.map((k) => k.name),
           satirlar: rs.map((s) => kolonlar.map((k) => bicimle(s[k.name], typeof k.type === 'function' ? k.type : k.type && k.type.type))) };
}

/* =============================== AÇIK UÇLAR =============================== */

// Paketler ve dönem fiyatları (fiyatlar veritabanındaki fn_DonemTutari fonksiyonundan)
app.get('/api/paketler', sar(async (req, res) => {
  const r = await (await havuz()).request().query(`
    SELECT p.PaketID, p.PaketAdi, p.Kategori, p.DiskGB, p.TrafikGB, p.SiteSayisi, p.EpostaSayisi, p.AylikFiyat, p.OneCikan,
           d.DonemAy, DonemTutari = dbo.fn_DonemTutari(p.PaketID, d.DonemAy)
    FROM dbo.Paket p
    CROSS JOIN (VALUES (1), (3), (6), (12), (24)) d (DonemAy)
    WHERE p.Aktif = 1
    ORDER BY p.AylikFiyat, d.DonemAy;`);
  const paketler = new Map();
  for (const s of r.recordset) {
    if (!paketler.has(s.PaketID)) {
      paketler.set(s.PaketID, { id: s.PaketID, ad: s.PaketAdi, kategori: s.Kategori, diskGB: s.DiskGB, trafikGB: s.TrafikGB,
                                siteSayisi: s.SiteSayisi, epostaSayisi: s.EpostaSayisi, aylikFiyat: s.AylikFiyat, oneCikan: !!s.OneCikan, donemler: {} });
    }
    paketler.get(s.PaketID).donemler[s.DonemAy] = s.DonemTutari;
  }
  res.json({ paketler: [...paketler.values()] });
}));

// Altyapı durumu (vw_SunucuDoluluk). IP adresi dışarı verilmez.
app.get('/api/altyapi', sar(async (req, res) => {
  const r = await (await havuz()).request().query(
    'SELECT SunucuAdi, Lokasyon, Kapasite, Kullanilan, Bos, DolulukYuzde, Etiket FROM dbo.vw_SunucuDoluluk ORDER BY SunucuID;');
  res.json({ sunucular: r.recordset });
}));

const ALAN_ADI = /^(?=.{4,100}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,24}$/;
const EPOSTA = /^[^\s@]{1,64}@[^\s@]+\.[^\s@]{2,}$/;
// Veritabanından gelen iş kuralı hataları (THROW 50000+) kullanıcıya aynen gösterilir; diğerleri gizlenir
function kullaniciHatasi(e) {
  if (e && e.number >= 50000) return e.message;
  if (e && e.number === 547) return 'Girilen bilgiler veritabanı kurallarına uymuyor. Lütfen alanları kontrol edin.';
  if (e && (e.number === 2601 || e.number === 2627)) return 'Bu kayıt zaten var.';
  return null;
}

app.post('/api/satin-al', hizSiniri('satinal', 8, 10 * 60 * 1000), ayniKaynak, sar(async (req, res) => {
  const g = req.body || {};
  const ad = String(g.ad || '').trim(), soyad = String(g.soyad || '').trim();
  const eposta = String(g.eposta || '').trim().toLowerCase();
  const telefon = String(g.telefon || '').trim();
  const alanAdi = String(g.alanAdi || '').trim().toLowerCase().replace(/^https?:\/\//, '').replace(/^www\./, '').replace(/\/.*$/, '');
  const paketId = Number(g.paketId), donemAy = Number(g.donemAy);

  const hatalar = {};
  if (ad.length < 2 || ad.length > 50) hatalar.ad = 'Adınızı yazın (en az 2 harf).';
  if (soyad.length < 2 || soyad.length > 50) hatalar.soyad = 'Soyadınızı yazın (en az 2 harf).';
  if (!EPOSTA.test(eposta) || eposta.length > 120) hatalar.eposta = 'Geçerli bir e-posta adresi yazın.';
  if (telefon && !/^[0-9 +()-]{7,20}$/.test(telefon)) hatalar.telefon = 'Telefon yalnız rakam, boşluk ve + ( ) - içerebilir.';
  if (!ALAN_ADI.test(alanAdi)) hatalar.alanAdi = 'Alan adını "ornek.com" biçiminde yazın (Türkçe karakter ve boşluk olmadan).';
  if (!Number.isInteger(paketId) || paketId < 1) hatalar.paketId = 'Bir paket seçin.';
  if (!DONEMLER.includes(donemAy)) hatalar.donemAy = 'Bir dönem seçin.';
  if (Object.keys(hatalar).length) return res.status(400).json({ hata: 'Formda düzeltilmesi gereken alanlar var.', alanlar: hatalar });

  try {
    const r = await (await havuz()).request()
      .input('Ad', sql.NVarChar(50), ad).input('Soyad', sql.NVarChar(50), soyad)
      .input('Eposta', sql.VarChar(120), eposta).input('Telefon', sql.VarChar(20), telefon || null)
      .input('PaketID', sql.Int, paketId).input('AlanAdi', sql.VarChar(100), alanAdi).input('DonemAy', sql.Int, donemAy)
      .execute('dbo.sp_HizmetSatinAl');
    const s = r.recordset[0];
    res.status(201).json({ faturaNo: s.FaturaID, alanAdi: s.AlanAdi, paket: s.PaketAdi, lokasyon: s.Lokasyon,
                           bitis: bicimle(s.BitisTarihi, sql.Date), tutar: s.Tutar, sonOdeme: bicimle(s.SonOdemeTarihi, sql.Date),
                           odemeKodu: s.OdemeKodu });
  } catch (e) {
    const m = kullaniciHatasi(e);
    if (!m) throw e;
    res.status(e.number === 50103 ? 409 : 422).json({ hata: m, kod: e.number });
  }
}));

// Ödeme: sıralı fatura numarasıyla değil, yalnız satın alana verilen tahmin edilemez kodla yapılır
app.post('/api/odeme', hizSiniri('odeme', 20, 10 * 60 * 1000), ayniKaynak, sar(async (req, res) => {
  const g = req.body || {};
  const kod = String(g.odemeKodu || '');
  const yontem = String(g.yontem || '');
  if (!/^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(kod)) return res.status(400).json({ hata: 'Ödeme kodu geçersiz.' });
  if (!YONTEMLER.includes(yontem)) return res.status(400).json({ hata: 'Bir ödeme yöntemi seçin.' });

  const h = await havuz();
  const f = (await h.request().input('Kod', sql.UniqueIdentifier, kod)
    .query('SELECT FaturaID, Kalan = dbo.fn_FaturaKalanBorc(FaturaID) FROM dbo.Fatura WHERE OdemeKodu = @Kod;')).recordset[0];
  if (!f) return res.status(404).json({ hata: 'Bu koda ait fatura bulunamadı.' });
  try {
    const r = await h.request().input('FaturaID', sql.Int, f.FaturaID).input('Tutar', sql.Decimal(10, 2), f.Kalan)
      .input('Yontem', sql.NVarChar(20), yontem).execute('dbo.sp_OdemeAl');
    const s = r.recordset[0];
    res.json({ faturaNo: s.FaturaID, odenen: s.Odenen, kalan: s.KalanBorc, faturaDurumu: s.FaturaDurumu });
  } catch (e) {
    const m = kullaniciHatasi(e);
    if (!m) throw e;
    res.status(422).json({ hata: m, kod: e.number });
  }
}));

/* =============================== PANEL: OTURUM =============================== */

function sifreDogru(sifre) {
  const kayit = (process.env.PANEL_SIFRE_OZET || '').split(':');
  if (kayit.length !== 3 || kayit[0] !== 'scrypt') return false;
  const beklenen = Buffer.from(kayit[2], 'hex');
  const gelen = crypto.scryptSync(String(sifre), Buffer.from(kayit[1], 'hex'), beklenen.length);
  return crypto.timingSafeEqual(beklenen, gelen);
}
const imzala = (veri) => crypto.createHmac('sha256', OTURUM_ANAHTARI).update(veri).digest('base64url');
function oturumUret() {
  const veri = `${Date.now() + OTURUM_SURESI}.${crypto.randomBytes(9).toString('base64url')}`;
  return `${veri}.${imzala(veri)}`;
}
function oturumGecerli(req) {
  const m = (req.headers.cookie || '').match(new RegExp('(?:^|;\\s*)' + CEREZ + '=([^;]+)'));
  if (!m) return false;
  const parca = m[1].split('.');
  if (parca.length !== 3) return false;
  const veri = parca[0] + '.' + parca[1];
  const a = Buffer.from(imzala(veri)), b = Buffer.from(parca[2]);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return false;
  return Number(parca[0]) > Date.now();
}
function cerezYaz(res, deger, omurMs) {
  res.append('Set-Cookie', `${CEREZ}=${deger}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${Math.floor(omurMs / 1000)}${GUVENLI_CEREZ ? '; Secure' : ''}`);
}
function girisGerekli(req, res, next) {
  if (!oturumGecerli(req)) return res.status(401).json({ hata: 'Oturum yok ya da süresi doldu. Yeniden giriş yapın.' });
  next();
}

// Yanlış parola denemeleri: IP başına 15 dakikada 8
const hataliGiris = new Map();
app.post('/api/panel/giris', ayniKaynak, sar(async (req, res) => {
  const simdi = Date.now();
  let s = hataliGiris.get(req.ip);
  if (s && s.bitis < simdi) { hataliGiris.delete(req.ip); s = null; }
  if (s && s.n >= 8) return res.status(429).json({ hata: 'Çok fazla hatalı deneme. 15 dakika sonra tekrar deneyin.' });
  if (!sifreDogru((req.body || {}).sifre || '')) {
    if (!s) { s = { n: 0, bitis: simdi + 15 * 60 * 1000 }; hataliGiris.set(req.ip, s); }
    s.n++;
    return res.status(401).json({ hata: 'Parola yanlış.' });
  }
  hataliGiris.delete(req.ip);
  cerezYaz(res, oturumUret(), OTURUM_SURESI);
  res.json({ tamam: true });
}));
app.post('/api/panel/cikis', ayniKaynak, (req, res) => { cerezYaz(res, 'x', 0); res.json({ tamam: true }); });
app.get('/api/panel/ben', (req, res) => res.json({ giris: oturumGecerli(req) }));

/* =============================== PANEL: VERİ =============================== */
const panel = express.Router();
panel.use(girisGerekli, hizSiniri('panel', 240, 60 * 1000));
app.use('/api/panel', panel);

// Yalnız bu listedeki tablo ve viewlar okunabilir (ad istemciden gelse de sorguya bu listeden girer)
const TABLOLAR = { Musteri: 'MusteriID', Paket: 'PaketID', Sunucu: 'SunucuID', Hizmet: 'HizmetID', Fatura: 'FaturaID',
                   Odeme: 'OdemeID', DestekTalebi: 'TalepID', IslemLog: 'LogID' };
const VIEWLAR = ['vw_SunucuDoluluk', 'vw_HizmetDetay', 'vw_FaturaOzet', 'vw_GecikmisFaturalar', 'vw_MusteriBorcDurumu', 'vw_AylikTahsilat'];
const GIZLI_KOLON = { Fatura: ['OdemeKodu'] };

async function tabloOku(h, ad) {
  const pk = TABLOLAR[ad];
  const sira = ad === 'IslemLog' ? `${pk} DESC` : pk;
  const rs = (await h.request().query(`SELECT TOP (300) * FROM dbo.${ad} ORDER BY ${sira};`)).recordset;
  const t = tablo(rs);
  for (const g of GIZLI_KOLON[ad] || []) {
    const i = t.kolonlar.indexOf(g);
    if (i >= 0) { t.kolonlar.splice(i, 1); t.satirlar.forEach((s) => s.splice(i, 1)); }
  }
  return t;
}

panel.get('/eylemler', (req, res) => {
  res.json({ eylemler: EYLEMLER.map((e) => ({ id: e.id, grup: e.grup, baslik: e.baslik, nesne: e.nesne, aciklama: e.aciklama, kural: !!e.kural,
                                              sql: e.sql, icSql: e.icSql || null, params: e.params, tablolar: e.tablolar })) });
});

// Açılır listeler için güncel kayıtlar
// (AlanAdi kolonu Latin harmanlamalı olduğu için Türkçe harmanlamalı kolonlarla birleştirilirken COLLATE gerekir)
panel.get('/secenekler', sar(async (req, res) => {
  const h = await havuz();
  const [m, p, s, hz, f, t] = await Promise.all([
    h.request().query("SELECT deger = MusteriID, etiket = CONCAT('#', MusteriID, N' ', Ad, N' ', Soyad) FROM dbo.Musteri ORDER BY MusteriID;"),
    h.request().query("SELECT deger = PaketID, etiket = CONCAT('#', PaketID, N' ', PaketAdi, N' — ', FORMAT(AylikFiyat, 'N2', 'tr-TR'), N' TL/ay', CASE WHEN Aktif = 0 THEN N' (satışta değil)' ELSE N'' END) FROM dbo.Paket ORDER BY PaketID;"),
    h.request().query("SELECT deger = SunucuID, etiket = CONCAT('#', SunucuID, N' ', SunucuAdi, N' — ', Kullanilan, N'/', Kapasite, N' ', Etiket) FROM dbo.vw_SunucuDoluluk ORDER BY SunucuID;"),
    h.request().query(`SELECT deger = h.HizmetID, etiket = CONCAT('#', h.HizmetID, N' ', h.AlanAdi COLLATE DATABASE_DEFAULT, N' — ', h.Durum,
                         CASE WHEN g.Gun > 0 THEN CONCAT(N', ', g.Gun, N' gün gecikmiş') ELSE N'' END)
                       FROM dbo.Hizmet h
                       OUTER APPLY (SELECT Gun = MAX(GecikmeGunu) FROM dbo.vw_GecikmisFaturalar v WHERE v.HizmetID = h.HizmetID) g
                       ORDER BY h.HizmetID;`),
    h.request().query(`SELECT deger = FaturaID, etiket = CONCAT('#', FaturaID, N' ', AlanAdi COLLATE DATABASE_DEFAULT, N' — ', Durum, N', kalan ', FORMAT(Kalan, 'N2', 'tr-TR'), N' TL',
                         CASE WHEN GecikmeGunu > 0 THEN CONCAT(N', ', GecikmeGunu, N' gün gecikmiş') ELSE N'' END)
                       FROM dbo.vw_FaturaOzet ORDER BY FaturaID;`),
    h.request().query("SELECT deger = TalepID, etiket = CONCAT('#', TalepID, N' ', Konu, N' — ', Durum) FROM dbo.DestekTalebi ORDER BY TalepID;"),
  ]);
  res.json({ musteriler: m.recordset, paketler: p.recordset, sunucular: s.recordset, hizmetler: hz.recordset, faturalar: f.recordset, talepler: t.recordset });
}));

// Hazır eylemi çalıştır: önce/sonra tablo görüntüsü, sonuç kümeleri, yeni log satırları
panel.post('/calistir', ayniKaynak, sar(async (req, res) => {
  const eylem = HARITA.get(String((req.body || {}).eylem || ''));
  if (!eylem) return res.status(404).json({ hata: 'Böyle bir eylem yok.' });

  let hazir;
  try { hazir = parametreleriHazirla(eylem, (req.body || {}).parametreler); }
  catch (e) { if (e.girdiHatasi) return res.status(400).json({ hata: e.message }); throw e; }

  const h = await havuz();
  const tablolar = eylem.tablolar.filter((t) => TABLOLAR[t]);
  const once = {};
  for (const t of tablolar) once[t] = await tabloOku(h, t);
  const sonLog = (await h.request().query('SELECT n = ISNULL(MAX(LogID), 0) FROM dbo.IslemLog;')).recordset[0].n;

  const cevap = { eylem: eylem.id, nesne: eylem.nesne, sql: eylem.sql, icSql: eylem.icSql || null, parametreler: gosterim(hazir),
                  basarili: true, hata: null, sonuclar: [], mesajlar: [], tablolar: [], loglar: null, sureMs: 0 };
  const istek = bagla(h.request(), hazir);
  istek.on('info', (m) => cevap.mesajlar.push(m.message));
  const t0 = process.hrtime.bigint();
  try {
    const r = await istek.query(eylem.sql);              // metin sabit, değerler parametre
    cevap.sonuclar = (r.recordsets || []).map(tablo);
  } catch (e) {
    if (typeof e.number !== 'number') throw e;           // bağlantı vb. beklenmeyen hata
    cevap.basarili = false;
    cevap.hata = { numara: e.number, mesaj: e.message, nesne: e.procName || null, satir: e.lineNumber || null,
                   isKurali: e.number >= 50000 };
  }
  cevap.sureMs = Number((process.hrtime.bigint() - t0) / 1000000n);

  // Sıfırlamada kimlikler yeniden başladığı için log karşılaştırması baştan alınır
  const logTaban = eylem.id === 'demo-sifirla' ? 0 : sonLog;
  for (const t of tablolar) cevap.tablolar.push({ ad: t, anahtar: TABLOLAR[t], once: once[t], sonra: await tabloOku(h, t) });
  cevap.loglar = tablo((await h.request().input('n', sql.Int, logTaban)
    .query('SELECT LogID, Tarih, Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, EskiDeger, YeniDeger FROM dbo.IslemLog WHERE LogID > @n ORDER BY LogID;')).recordset);
  res.json(cevap);
}));

panel.get('/tablolar', (req, res) => res.json({ tablolar: Object.keys(TABLOLAR), viewlar: VIEWLAR }));
panel.get('/tablo/:ad', sar(async (req, res) => {
  const ad = req.params.ad;
  const h = await havuz();
  if (TABLOLAR[ad]) return res.json({ ad, tur: 'Tablo', ...(await tabloOku(h, ad)) });
  if (VIEWLAR.includes(ad)) return res.json({ ad, tur: 'View', ...tablo((await h.request().query(`SELECT TOP (300) * FROM dbo.${ad};`)).recordset) });
  res.status(404).json({ hata: 'Böyle bir tablo ya da view yok.' });
}));

// Procedure / trigger / fonksiyon / view kaynak kodları (sys.sql_modules)
panel.get('/nesneler', sar(async (req, res) => {
  const r = await (await havuz()).request().query(`
    SELECT Ad = o.name,
           Tur = CASE o.type WHEN 'P' THEN 'Procedure' WHEN 'TR' THEN 'Trigger' WHEN 'V' THEN 'View' ELSE 'Fonksiyon' END,
           Tablo = OBJECT_NAME(o.parent_object_id), Kod = m.definition
    FROM sys.objects o JOIN sys.sql_modules m ON m.object_id = o.object_id
    WHERE o.is_ms_shipped = 0 AND o.type IN ('P', 'TR', 'V', 'FN', 'IF', 'TF')
    ORDER BY CASE o.type WHEN 'P' THEN 1 WHEN 'TR' THEN 2 WHEN 'V' THEN 4 ELSE 3 END, o.name;`);
  res.json({ nesneler: r.recordset });
}));

// Şema özeti: kolonlar, anahtarlar, kısıtlar, indeksler
panel.get('/sema', sar(async (req, res) => {
  const h = await havuz();
  const [k, c, i] = await Promise.all([
    h.request().query(`
      SELECT Tablo = t.name, Kolon = c.name,
             Tip = CONCAT(UPPER(ty.name COLLATE Latin1_General_CI_AS), CASE WHEN ty.name IN ('varchar','char') THEN CONCAT('(', c.max_length, ')')
                                                WHEN ty.name IN ('nvarchar','nchar') THEN CONCAT('(', c.max_length / 2, ')')
                                                WHEN ty.name IN ('decimal','numeric') THEN CONCAT('(', c.precision, ',', c.scale, ')') ELSE '' END),
             Bos = c.is_nullable, Kimlik = c.is_identity,
             PK = CASE WHEN EXISTS (SELECT 1 FROM sys.indexes ix JOIN sys.index_columns ic ON ic.object_id = ix.object_id AND ic.index_id = ix.index_id
                                    WHERE ix.object_id = t.object_id AND ix.is_primary_key = 1 AND ic.column_id = c.column_id) THEN 1 ELSE 0 END,
             FK = (SELECT TOP 1 CONCAT(OBJECT_NAME(fk.referenced_object_id), '.', COL_NAME(fk.referenced_object_id, fk.referenced_column_id))
                   FROM sys.foreign_key_columns fk WHERE fk.parent_object_id = t.object_id AND fk.parent_column_id = c.column_id)
      FROM sys.tables t JOIN sys.columns c ON c.object_id = t.object_id JOIN sys.types ty ON ty.user_type_id = c.user_type_id
      WHERE t.is_ms_shipped = 0 ORDER BY t.create_date, t.object_id, c.column_id;`),
    h.request().query(`
      SELECT Tablo = OBJECT_NAME(parent_object_id), Ad = name, Tur = 'CHECK', Tanim = definition FROM sys.check_constraints
      UNION ALL SELECT OBJECT_NAME(parent_object_id), name, 'DEFAULT', CONCAT(COL_NAME(parent_object_id, parent_column_id), ' = ', definition) FROM sys.default_constraints
      ORDER BY 1, 3, 2;`),
    h.request().query(`
      SELECT Tablo = OBJECT_NAME(ix.object_id), Ad = ix.name,
             Tur = CONCAT(CASE WHEN ix.is_primary_key = 1 THEN 'PRIMARY KEY ' WHEN ix.is_unique = 1 THEN 'UNIQUE ' ELSE '' END, ix.type_desc COLLATE DATABASE_DEFAULT),
             Kolonlar = STUFF((SELECT ', ' + COL_NAME(ic.object_id, ic.column_id) FROM sys.index_columns ic
                               WHERE ic.object_id = ix.object_id AND ic.index_id = ix.index_id AND ic.is_included_column = 0 ORDER BY ic.key_ordinal FOR XML PATH('')), 1, 2, ''),
             Dahil = STUFF((SELECT ', ' + COL_NAME(ic.object_id, ic.column_id) FROM sys.index_columns ic
                            WHERE ic.object_id = ix.object_id AND ic.index_id = ix.index_id AND ic.is_included_column = 1 FOR XML PATH('')), 1, 2, ''),
             Filtre = ix.filter_definition
      FROM sys.indexes ix JOIN sys.tables t ON t.object_id = ix.object_id
      WHERE t.is_ms_shipped = 0 AND ix.type > 0 ORDER BY 1, ix.is_primary_key DESC, 2;`),
  ]);
  res.json({ kolonlar: k.recordset, kisitlar: c.recordset, indeksler: i.recordset });
}));

panel.get('/ozet', sar(async (req, res) => {
  const r = await (await havuz()).request().query(`
    SELECT Musteri = (SELECT COUNT(*) FROM dbo.Musteri),
           AktifHizmet = (SELECT COUNT(*) FROM dbo.Hizmet WHERE Durum = N'Aktif'),
           AskidaHizmet = (SELECT COUNT(*) FROM dbo.Hizmet WHERE Durum = N'Askıda'),
           AcikFatura = (SELECT COUNT(*) FROM dbo.Fatura WHERE Durum IN (N'Ödenmedi', N'Kısmi')),
           AcikBorc = (SELECT ISNULL(SUM(Kalan), 0) FROM dbo.vw_FaturaOzet),
           AskiyaUygun = (SELECT COUNT(DISTINCT HizmetID) FROM dbo.vw_GecikmisFaturalar WHERE AskiyaAlinabilir = 1),
           AcikTalep = (SELECT COUNT(*) FROM dbo.DestekTalebi WHERE Durum = N'Açık'),
           LogSatiri = (SELECT COUNT(*) FROM dbo.IslemLog);`);
  res.json(r.recordset[0]);
}));

/* =============================== Statik dosyalar =============================== */
app.use(express.static(path.join(__dirname, '..', 'public'), { extensions: ['html'], maxAge: 0, etag: true,
  setHeaders: (res) => res.set('Cache-Control', 'no-cache') }));
app.use('/api', (req, res) => res.status(404).json({ hata: 'Böyle bir adres yok.' }));
app.use((req, res) => res.status(404).sendFile(path.join(__dirname, '..', 'public', '404.html')));

// Hata yakalayıcı: ayrıntı sunucu günlüğüne yazılır, kullanıcıya iç bilgi gösterilmez
app.use((err, req, res, next) => {
  if (err.type === 'entity.parse.failed') return res.status(400).json({ hata: 'İstek gövdesi geçerli JSON değil.' });
  if (err.type === 'entity.too.large') return res.status(413).json({ hata: 'İstek çok büyük.' });
  console.error(new Date().toISOString(), req.method, req.path, err.message);
  res.status(500).json({ hata: 'Sunucuda beklenmeyen bir hata oluştu. Veritabanı bağlantısını kontrol edin.' });
});

if (require.main === module) {
  app.listen(PORT, process.env.DINLEME_ADRESI || '0.0.0.0', () => console.log(`Hosting otomasyonu çalışıyor: http://localhost:${PORT}`));
}
module.exports = app;
