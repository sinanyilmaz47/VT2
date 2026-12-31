#!/usr/bin/env node
/* HTTP katmanı testi (çalışan sunucuya karşı):  PANEL_SIFRE=... node test/api-test.js [http://localhost:3000]
   Açık uçlar, panel oturumu, her hazır eylem, yetkisiz erişim ve girdi doğrulama denenir. Demo verisini sıfırlar. */
const taban = process.argv[2] || 'http://localhost:3000';
const sifre = process.env.PANEL_SIFRE;
let cerez = '', gecen = 0, kalan = 0;
async function istek(yol, govde, baslik = {}) {
  const r = await fetch(taban + yol, { method: govde === undefined ? 'GET' : 'POST', redirect: 'manual',
    headers: { ...(govde === undefined ? {} : { 'Content-Type': 'application/json' }), ...(cerez ? { Cookie: cerez } : {}),
               ...(process.env.PROXY_ANAHTARI ? { 'X-VT2-Anahtar': process.env.PROXY_ANAHTARI } : {}), ...baslik },
    body: govde === undefined ? undefined : (typeof govde === 'string' ? govde : JSON.stringify(govde)) });
  let veri = null; const metin = await r.text(); try { veri = JSON.parse(metin); } catch { veri = metin; }
  return { durum: r.status, veri, basliklar: r.headers };
}
async function test(ad, fn) { try { await fn(); gecen++; console.log('  ✓ ' + ad); } catch (e) { kalan++; console.log('  ✗ ' + ad + '\n      ' + e.message); } }
function esit(a, b, ne) { if (a !== b) throw new Error(`${ne || 'değer'}: beklenen ${JSON.stringify(b)}, gelen ${JSON.stringify(a)}`); }
const calistir = (eylem, parametreler = {}) => istek('/api/panel/calistir', { eylem, parametreler });

(async () => {
  if (!sifre) { console.error('PANEL_SIFRE ortam değişkeni gerekli.'); process.exit(2); }
  console.log('\nHTTP testleri: ' + taban + '\n\nYetkisiz erişim');
  for (const yol of ['/api/panel/eylemler', '/api/panel/secenekler', '/api/panel/tablo/Musteri', '/api/panel/nesneler', '/api/panel/sema', '/api/panel/ozet', '/api/panel/tablolar'])
    await test('Girişsiz GET ' + yol + ' → 401', async () => esit((await istek(yol)).durum, 401));
  await test('Girişsiz POST /api/panel/calistir → 401', async () => esit((await calistir('demo-sifirla')).durum, 401));
  await test('Sahte oturum çerezi → 401', async () => esit((await istek('/api/panel/ozet', undefined, { Cookie: 'vt2_oturum=99999999999999.abc.def' })).durum, 401));
  await test('Yanlış parola → 401, çerez verilmez', async () => { const r = await istek('/api/panel/giris', { sifre: 'yanlis' }); esit(r.durum, 401); esit(r.basliklar.get('set-cookie'), null); });
  await test('.env ve kaynak dosyalar dışarı açık değil → 404', async () => { for (const y of ['/.env', '/server/app.js', '/package.json', '/sql/01_tablolar.sql', '/../.env']) esit((await istek(y)).durum, 404, y); });
  await test('Güvenlik başlıkları (CSP, nosniff, frame)', async () => { const r = await istek('/'); esit(/script-src 'self'/.test(r.basliklar.get('content-security-policy')), true); esit(r.basliklar.get('x-content-type-options'), 'nosniff'); esit(r.basliklar.get('x-frame-options'), 'DENY'); });

  console.log('\nPanel oturumu');
  await test('Doğru parola → oturum çerezi (HttpOnly, SameSite=Strict)', async () => {
    const r = await istek('/api/panel/giris', { sifre }); esit(r.durum, 200); const c = r.basliklar.get('set-cookie');
    esit(/HttpOnly/.test(c) && /SameSite=Strict/.test(c), true, 'çerez bayrakları'); cerez = c.split(';')[0]; });
  await test('Girişli GET: panelin bütün okuma uçları 200 döner, listeler dolu', async () => {
    for (const y of ['/api/panel/eylemler', '/api/panel/tablolar', '/api/panel/ozet', '/api/panel/nesneler', '/api/panel/sema']) esit((await istek(y)).durum, 200, y);
    const s = await istek('/api/panel/secenekler'); esit(s.durum, 200, 'secenekler');
    for (const k of ['musteriler', 'paketler', 'sunucular', 'hizmetler', 'faturalar', 'talepler']) esit(s.veri[k].length > 0, true, k);
    const t = (await istek('/api/panel/tablolar')).veri;
    for (const ad of t.tablolar.concat(t.viewlar)) esit((await istek('/api/panel/tablo/' + ad)).durum, 200, ad); });
  await test('Başka siteden gelen POST (Origin farklı) → 403', async () => esit((await istek('/api/panel/calistir', { eylem: 'demo-sifirla' }, { Origin: 'https://kotu.example' })).durum, 403));
  await test('JSON olmayan gövde → 415', async () => esit((await istek('/api/panel/calistir', 'eylem=demo-sifirla', { 'Content-Type': 'application/x-www-form-urlencoded' })).durum, 415));
  await test('Olmayan eylem → 404; listede olmayan tablo → 404', async () => { esit((await calistir('yok')).durum, 404); esit((await istek('/api/panel/tablo/sys.objects')).durum, 404); esit((await istek('/api/panel/tablo/Musteri;DROP TABLE x')).durum, 404); });
  await test('SQL injection denemesi parametrede veri olarak kalır', async () => {
    await calistir('demo-sifirla');
    const r = await calistir('satin-al', { Ad: "Robert'); DROP TABLE dbo.Odeme;--", Soyad: 'Tables', Eposta: 'bobby@example.org', PaketID: 1, AlanAdi: 'bobby.example', DonemAy: 1 });
    esit(r.veri.basarili, true); esit((await istek('/api/panel/tablo/Odeme')).veri.satirlar.length, 7, 'Odeme satırı');
    const m = (await istek('/api/panel/tablo/Musteri')).veri; esit(m.satirlar[m.satirlar.length - 1][1], "Robert'); DROP TABLE dbo.Odeme;--"); });
  await test('Geçersiz parametre tipi → 400 (veritabanına gitmez)', async () => { esit((await calistir('odeme-al', { FaturaID: '4 OR 1=1', Tutar: '5', Yontem: 'Bakiye' })).durum, 400); esit((await calistir('odeme-al', { FaturaID: 4, Tutar: 'abc', Yontem: 'Bakiye' })).durum, 400); esit((await calistir('odeme-al', { FaturaID: 4, Tutar: '5', Yontem: 'Çek' })).durum, 400); });
  await test('Fatura tablosunda OdemeKodu panelde gösterilmez', async () => esit((await istek('/api/panel/tablo/Fatura')).veri.kolonlar.includes('OdemeKodu'), false));

  console.log('\nHazır eylemler (her biri)');
  await calistir('demo-sifirla');
  const eylemler = (await istek('/api/panel/eylemler')).veri.eylemler;
  const beklenen = { 'satin-al-dolu': 50106, 'fazla-odeme': 50205, 'trg-kapasite': 50010, 'trg-odeme': 50020, 'trg-log': 50030 };
  for (const e of eylemler) {
    if (e.id === 'demo-sifirla') continue;
    if (beklenen[e.id]) await calistir('demo-sifirla');   // kural testleri başlangıç verisiyle denenir (önceki eylemler yer açmış olabilir)
    const p = {}; e.params.forEach((x) => { if (x.varsayilan !== undefined) p[x.ad] = x.varsayilan; });
    await test(`${e.grup}: ${e.baslik} [${e.nesne}]` + (beklenen[e.id] ? ` → hata ${beklenen[e.id]}` : ''), async () => {
      const r = await calistir(e.id, p); esit(r.durum, 200, 'HTTP');
      if (beklenen[e.id]) { esit(r.veri.basarili, false, 'başarı'); esit(r.veri.hata.numara, beklenen[e.id], 'hata no');
        for (const t of r.veri.tablolar) if (t.ad !== 'IslemLog') esit(JSON.stringify(t.once), JSON.stringify(t.sonra), t.ad + ' önce=sonra');
        esit(r.veri.loglar.satirlar.some((s) => s[3] === 'HATA'), true, 'hata logu'); }
      else { if (!r.veri.basarili) throw new Error('hata ' + r.veri.hata.numara + ': ' + r.veri.hata.mesaj); esit(r.veri.sonuclar.length >= 1, true, 'sonuç kümesi');
        if (e.tablolar.length) esit(r.veri.tablolar.some((t) => JSON.stringify(t.once) !== JSON.stringify(t.sonra)), true, 'tablo değişti'); }
    });
  }
  await test('Demo sıfırlama eylemi', async () => { const r = await calistir('demo-sifirla'); esit(r.veri.basarili, true); esit(r.veri.loglar.satirlar.length, 1); });
  await test('Kaynak kod: 14 procedure, 5 trigger, 5 fonksiyon, 6 view', async () => { const n = (await istek('/api/panel/nesneler')).veri.nesneler; const s = (t) => n.filter((x) => x.Tur === t).length;
    esit([s('Procedure'), s('Trigger'), s('Fonksiyon'), s('View')].join(','), '14,5,5,6'); });
  await test('Şema: 8 tablo, kısıt ve indeks listesi', async () => { const s = (await istek('/api/panel/sema')).veri; esit(new Set(s.kolonlar.map((k) => k.Tablo)).size, 8); esit(s.indeksler.length >= 20, true); });

  console.log('\nAçık uçlar (ana sayfa)');
  await test('GET /api/paketler: 6 satıştaki paket, 5 dönem fiyatı', async () => { const p = (await istek('/api/paketler')).veri.paketler; esit(p.length, 6); esit(Object.keys(p[0].donemler).length, 5); esit(p.some((x) => /eski/.test(x.ad)), false); });
  await test('GET /api/altyapi: IP adresi dışarı verilmez', async () => { const r = await istek('/api/altyapi'); esit(r.veri.sunucular.length, 4); esit(/192\.0\.2|IPAdresi/.test(JSON.stringify(r.veri)), false); });
  let siparis;
  await test('POST /api/satin-al: eksik/yanlış alanlar → 400 ve alan bazında mesaj', async () => { const r = await istek('/api/satin-al', { ad: 'A', eposta: 'x', alanAdi: 'türkçe alan', paketId: 1, donemAy: 7 }); esit(r.durum, 400); esit(Object.keys(r.veri.alanlar).sort().join(','), 'ad,alanAdi,donemAy,eposta,soyad'); });
  await test('POST /api/satin-al: sipariş → 201, fatura ve ödeme kodu', async () => { const r = await istek('/api/satin-al', { ad: 'Derya', soyad: 'Aydın', eposta: 'derya@example.org', telefon: '0555 000 02 02', paketId: 2, alanAdi: 'https://www.DeryaAydin.example/', donemAy: 12 });
    esit(r.durum, 201); siparis = r.veri; esit(siparis.alanAdi, 'deryaaydin.example'); esit(siparis.tutar, 814.98); esit(/^[0-9A-F-]{36}$/i.test(siparis.odemeKodu), true); });
  await test('Aynı alan adı ikinci kez → 409', async () => esit((await istek('/api/satin-al', { ad: 'Derya', soyad: 'Aydın', eposta: 'derya@example.org', paketId: 2, alanAdi: 'deryaaydin.example', donemAy: 12 })).durum, 409));
  await test('POST /api/odeme: geçersiz / bilinmeyen kod → 400 / 404', async () => { esit((await istek('/api/odeme', { odemeKodu: '13', yontem: 'Bakiye' })).durum, 400); esit((await istek('/api/odeme', { odemeKodu: '00000000-0000-0000-0000-000000000000', yontem: 'Bakiye' })).durum, 404); });
  await test('POST /api/odeme: doğru kodla ödeme → Ödendi; ikinci kez → 422', async () => { let r = await istek('/api/odeme', { odemeKodu: siparis.odemeKodu, yontem: 'Kredi Kartı' }); esit(r.durum, 200); esit(r.veri.faturaDurumu, 'Ödendi'); esit(r.veri.kalan, 0);
    r = await istek('/api/odeme', { odemeKodu: siparis.odemeKodu, yontem: 'Kredi Kartı' }); esit(r.durum, 422); });
  await test('Bozuk JSON → 400; büyük gövde → 413', async () => { esit((await istek('/api/satin-al', '{bozuk')).durum, 400); esit((await istek('/api/satin-al', JSON.stringify({ ad: 'x'.repeat(20000) }))).durum, 413); });
  await test('Çıkış sonrası panel yeniden 401', async () => { const r = await istek('/api/panel/cikis', {}); cerez = r.basliklar.get('set-cookie').split(';')[0]; esit((await istek('/api/panel/ozet')).durum, 401); });

  // temizle: tekrar girip demo verisini başa al
  const g = await istek('/api/panel/giris', { sifre }); cerez = g.basliklar.get('set-cookie').split(';')[0]; await calistir('demo-sifirla');
  console.log(`\nToplam ${gecen + kalan} test: ${gecen} geçti` + (kalan ? `, ${kalan} kaldı` : '') + '\n');
  process.exit(kalan ? 1 : 0);
})().catch((e) => { console.error('Test çalıştırılamadı: ' + e.message); process.exit(2); });
