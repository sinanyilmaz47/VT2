#!/usr/bin/env node
/* Gerçek veritabanı üzerinde uçtan uca test.
   Her procedure, trigger, fonksiyon ve view hem başarılı hem hatalı senaryoyla denenir.
   Uygulamanın kullandığı en az yetkili girişle (vt2_app) bağlanır.
   DİKKAT: Başta ve sonda demo verisini sıfırlar.   Çalıştırma:  npm test            */
const fs = require('fs');
const path = require('path');
const { sql, havuz } = require('../server/db');

const sonuclar = [];
let grup = '';
const yakin = (a, b) => Math.abs(Number(a) - Number(b)) < 0.005;

async function test(ad, fn) {
  try { await fn(); sonuclar.push({ grup, ad, gecti: true }); console.log('  \x1b[32m✓\x1b[0m ' + ad); }
  catch (e) { sonuclar.push({ grup, ad, gecti: false, hata: e.message }); console.log('  \x1b[31m✗\x1b[0m ' + ad + '\n      ' + e.message); }
}
function esit(gercek, beklenen, ne) {
  const ayni = typeof beklenen === 'number' ? yakin(gercek, beklenen) : gercek === beklenen;
  if (!ayni) throw new Error(`${ne || 'değer'}: beklenen ${JSON.stringify(beklenen)}, gelen ${JSON.stringify(gercek)}`);
}
async function q(metin, p = {}) {
  const r = (await havuz()).request();
  for (const [k, v] of Object.entries(p)) r.input(k, v);
  return (await r.query(metin)).recordset;
}
const tek = async (metin, p) => { const s = await q(metin, p); return s[0] ? Object.values(s[0])[0] : undefined; };
// Beklenen hata numarasıyla başarısız olmalı
async function hataBekle(numara, metin, p) {
  try { await q(metin, p); } catch (e) {
    if (e.number !== numara) throw new Error(`beklenen hata ${numara}, gelen ${e.number}: ${e.message}`);
    return e;
  }
  throw new Error(`hata ${numara} bekleniyordu ama işlem başarılı oldu`);
}
const say = (tablo) => tek(`SELECT COUNT(*) FROM dbo.${tablo}`);
const SATINAL = `EXEC dbo.sp_HizmetSatinAl @Ad=@Ad, @Soyad=@Soyad, @Eposta=@Eposta, @Telefon=@Telefon,
                 @PaketID=@PaketID, @AlanAdi=@AlanAdi, @DonemAy=@DonemAy, @SunucuID=@SunucuID`;
const al = (o) => q(SATINAL, { Ad: 'Test', Soyad: 'Kullanıcı', Eposta: 'test@example.org', Telefon: null,
                               PaketID: 1, AlanAdi: 'test.example', DonemAy: 12, SunucuID: null, ...o });

(async () => {
  console.log('\nVT2 Hosting Otomasyonu — veritabanı testleri\n');
  await q('EXEC dbo.sp_DemoSifirla');

  grup = 'Fonksiyonlar'; console.log(grup);
  await test('fn_SunucuBosKapasite: dolu sunucuda 0', async () => esit(await tek('SELECT dbo.fn_SunucuBosKapasite(3)'), 0));
  await test('fn_SunucuBosKapasite: iptal hizmet yer tutmaz (ank-web-01: 12-2=10)', async () => esit(await tek('SELECT dbo.fn_SunucuBosKapasite(2)'), 10));
  await test('fn_SunucuBosKapasite: olmayan sunucu NULL', async () => esit(await tek('SELECT dbo.fn_SunucuBosKapasite(999)'), null));
  await test('fn_FaturaKalanBorc: kısmi ödenmiş fatura (610,98 - 300 = 310,98)', async () => esit(await tek('SELECT dbo.fn_FaturaKalanBorc(3)'), 310.98));
  await test('fn_FaturaKalanBorc: ödenmiş fatura 0, iptal fatura 0', async () => { esit(await tek('SELECT dbo.fn_FaturaKalanBorc(1)'), 0); esit(await tek('SELECT dbo.fn_FaturaKalanBorc(12)'), 0); });
  await test('fn_GecikmeGunu: 20 gün / 5 gün / vadesi gelmemiş 0 / ödenmiş 0', async () => {
    esit(await tek('SELECT dbo.fn_GecikmeGunu(4)'), 20); esit(await tek('SELECT dbo.fn_GecikmeGunu(6)'), 5);
    esit(await tek('SELECT dbo.fn_GecikmeGunu(3)'), 0); esit(await tek('SELECT dbo.fn_GecikmeGunu(1)'), 0); });
  await test('fn_DonemTutari: 1 ay indirimsiz, 12 ay %15, 24 ay %25', async () => {
    esit(await tek('SELECT dbo.fn_DonemTutari(2, 1)'), 79.90); esit(await tek('SELECT dbo.fn_DonemTutari(2, 12)'), 814.98);
    esit(await tek('SELECT dbo.fn_DonemTutari(2, 24)'), 1438.20); });
  await test('fn_MusteriHizmetleri: tablo döndürür (müşteri 1 → 2 hizmet)', async () => esit((await q('SELECT * FROM dbo.fn_MusteriHizmetleri(1)')).length, 2));

  grup = 'Viewlar'; console.log(grup);
  await test('vw_SunucuDoluluk: izm-web-01 "Dolu", fra-web-01 "Bakımda"', async () => {
    const s = await q('SELECT * FROM dbo.vw_SunucuDoluluk ORDER BY SunucuID');
    esit(s.length, 4); esit(s[2].Etiket, 'Dolu'); esit(s[2].DolulukYuzde, 100); esit(s[3].Etiket, 'Bakımda'); esit(s[0].Kullanilan, 6); });
  await test('vw_HizmetDetay: 12 hizmet, adlar birleşik', async () => {
    const s = await q('SELECT * FROM dbo.vw_HizmetDetay ORDER BY HizmetID'); esit(s.length, 12); esit(s[0].Musteri, 'Zeynep Aksoy'); esit(s[0].SunucuAdi, 'izm-web-01'); });
  await test('vw_FaturaOzet: ödenen/kalan/gecikme hesaplanır', async () => {
    const s = await q('SELECT * FROM dbo.vw_FaturaOzet ORDER BY FaturaID'); esit(s.length, 12);
    esit(s[2].Odenen, 300); esit(s[2].Kalan, 310.98); esit(s[2].Durum, 'Kısmi'); esit(s[6].Durum, 'Ödendi'); esit(s[3].GecikmeGunu, 20); });
  await test('vw_GecikmisFaturalar: 15 gün kuralı (4, 5, 11 askıya alınabilir; 6 alınamaz)', async () => {
    const s = await q('SELECT FaturaID, AskiyaAlinabilir FROM dbo.vw_GecikmisFaturalar ORDER BY FaturaID');
    esit(JSON.stringify(s.map((x) => [x.FaturaID, x.AskiyaAlinabilir ? 1 : 0])), JSON.stringify([[4, 1], [5, 1], [6, 0], [9, 0], [11, 1]])); });
  await test('vw_MusteriBorcDurumu: müşteri başına tek satır, borç toplamı', async () => {
    const s = await q('SELECT * FROM dbo.vw_MusteriBorcDurumu ORDER BY MusteriID'); esit(s.length, 8); esit(s[0].KalanBorc, 0); esit(s[2].KalanBorc, 310.98 + 414.98); });
  await test('vw_AylikTahsilat: ay bazında toplam = ödemelerin toplamı', async () => {
    esit(await tek('SELECT SUM(Tahsilat) FROM dbo.vw_AylikTahsilat'), Number(await tek('SELECT SUM(Tutar) FROM dbo.Odeme'))); });

  grup = 'Yetki ve kısıtlar'; console.log(grup);
  await test('Uygulama girişi tabloya doğrudan INSERT yapamaz (hata 229)', () => hataBekle(229, "INSERT INTO dbo.Odeme (FaturaID, Tutar, Yontem) VALUES (4, 1, N'Bakiye')"));
  await test('Uygulama girişi tabloyu doğrudan UPDATE/DELETE edemez (hata 229)', async () => {
    await hataBekle(229, "UPDATE dbo.Fatura SET Tutar = 1 WHERE FaturaID = 4"); await hataBekle(229, 'DELETE FROM dbo.Hizmet WHERE HizmetID = 1'); });
  await test('CHECK: geçersiz alan adı reddedilir (hata 547) ve müşteri kaydı da geri alınır', async () => {
    const once = await say('Musteri');
    await hataBekle(547, SATINAL, { Ad: 'Geri', Soyad: 'Alma', Eposta: 'gerialma@example.org', Telefon: null, PaketID: 1, AlanAdi: 'gecersiz alan!.example', DonemAy: 12, SunucuID: null });
    esit(await say('Musteri'), once, 'müşteri sayısı');
    esit(await tek("SELECT COUNT(*) FROM dbo.IslemLog WHERE IslemTuru = 'HATA' AND Kaynak = 'sp_HizmetSatinAl'") >= 1, true, 'hata logu'); });
  await test('CHECK: geçersiz e-posta reddedilir (hata 547)', () => hataBekle(547, SATINAL, { Ad: 'Ali', Soyad: 'Veli', Eposta: 'eposta-degil', Telefon: null, PaketID: 1, AlanAdi: 'x1.example', DonemAy: 12, SunucuID: null }));

  grup = 'Trigger: trg_Hizmet_KapasiteKontrol'; console.log(grup);
  await test('Dolu sunucuya doğrudan INSERT → 50010, satır eklenmez', async () => {
    const e = await hataBekle(50010, 'EXEC dbo.sp_Test_KontrolsuzHizmetEkle @SunucuID = 3'); esit(/Sunucu dolu: izm-web-01/.test(e.message), true, 'mesaj'); esit(await say('Hizmet'), 12); });
  await test('Bakımdaki sunucuya doğrudan INSERT → 50011', () => hataBekle(50011, 'EXEC dbo.sp_Test_KontrolsuzHizmetEkle @SunucuID = 4'));
  await test('Yeri olan sunucuya INSERT → trigger izin verir', async () => { await q('EXEC dbo.sp_Test_KontrolsuzHizmetEkle @SunucuID = 1'); esit(await say('Hizmet'), 13); });
  await test('Dolu sunucuya TAŞIMA (UPDATE) → 50010, hizmet eski sunucusunda kalır', async () => {
    await hataBekle(50010, 'EXEC dbo.sp_HizmetTasi @HizmetID = 4, @HedefSunucuID = 3'); esit(await tek('SELECT SunucuID FROM dbo.Hizmet WHERE HizmetID = 4'), 1); });

  grup = 'Trigger: trg_Odeme_Kontrol / trg_Fatura_Log'; console.log(grup);
  await test('Faturadan fazla doğrudan ödeme → 50020, ödeme eklenmez', async () => {
    const once = await say('Odeme'); await hataBekle(50020, 'EXEC dbo.sp_Test_KontrolsuzOdemeEkle @FaturaID = 3, @Tutar = 500'); esit(await say('Odeme'), once); });
  await test('İptal faturaya doğrudan ödeme → 50021', () => hataBekle(50021, 'EXEC dbo.sp_Test_KontrolsuzOdemeEkle @FaturaID = 12, @Tutar = 10'));
  await test('Geçerli ödemede fatura durumu otomatik güncellenir (Kısmi → Ödendi) ve loglanır', async () => {
    await q('EXEC dbo.sp_Test_KontrolsuzOdemeEkle @FaturaID = 3, @Tutar = 10.98'); esit(await tek('SELECT Durum FROM dbo.Fatura WHERE FaturaID = 3'), 'Kısmi');
    await q('EXEC dbo.sp_Test_KontrolsuzOdemeEkle @FaturaID = 3, @Tutar = 300'); esit(await tek('SELECT Durum FROM dbo.Fatura WHERE FaturaID = 3'), 'Ödendi');
    esit(await tek("SELECT COUNT(*) FROM dbo.IslemLog WHERE Kaynak = 'trg_Fatura_Log' AND KayitID = 3 AND EskiDeger = N'Kısmi' AND YeniDeger = N'Ödendi'"), 1, 'fatura logu');
    esit(await tek("SELECT COUNT(*) FROM dbo.IslemLog WHERE Kaynak = 'trg_Odeme_Kontrol' AND IslemTuru = 'INSERT'"), 2, 'ödeme logu'); });

  grup = 'Trigger: trg_IslemLog_Koruma'; console.log(grup);
  await test('Log satırı silinemez → 50030, satır sayısı azalmaz', async () => {
    const once = await say('IslemLog'); await hataBekle(50030, 'EXEC dbo.sp_Test_LogSilmeyiDene'); esit(await say('IslemLog') >= once, true); });

  grup = 'Procedure: sp_HizmetSatinAl'; console.log(grup);
  await test('Yeni müşteri + hizmet + fatura tek işlemde; en boş sunucu seçilir', async () => {
    const [r] = await al({ Eposta: 'YENI.Musteri@Example.org', AlanAdi: 'YENISITE-I.example' });
    esit(r.SunucuAdi, 'ist-web-01'); esit(r.Tutar, 39.90 * 12 * 0.85); esit(r.AlanAdi, 'yenisite-i.example', 'küçük harf (Latin kuralı)');
    esit(await tek("SELECT Eposta FROM dbo.Musteri WHERE MusteriID = @id", { id: r.MusteriID }), 'yeni.musteri@example.org');
    esit(await tek('SELECT Durum FROM dbo.Fatura WHERE FaturaID = @id', { id: r.FaturaID }), 'Ödenmedi'); });
  await test('Aynı e-posta ikinci kez alırsa yeni müşteri açılmaz', async () => {
    const once = await say('Musteri'); await al({ Eposta: 'yeni.musteri@example.org', AlanAdi: 'ikincisite.example', DonemAy: 1 }); esit(await say('Musteri'), once); });
  await test('Aynı alan adı ikinci kez satılamaz → 50103', () => hataBekle(50103, SATINAL, { Ad: 'A1', Soyad: 'B1', Eposta: 'a@example.org', Telefon: null, PaketID: 1, AlanAdi: 'ikincisite.example', DonemAy: 12, SunucuID: null }));
  await test('Geçersiz dönem → 50101; satışta olmayan paket → 50102', async () => {
    await hataBekle(50101, SATINAL, { Ad: 'A1', Soyad: 'B1', Eposta: 'a@example.org', Telefon: null, PaketID: 1, AlanAdi: 'd5.example', DonemAy: 5, SunucuID: null });
    await hataBekle(50102, SATINAL, { Ad: 'A1', Soyad: 'B1', Eposta: 'a@example.org', Telefon: null, PaketID: 7, AlanAdi: 'd7.example', DonemAy: 12, SunucuID: null }); });
  await test('KURAL: dolu sunucu seçilirse hizmet açılmaz → 50106, hiçbir satır kalmaz', async () => {
    const h = await say('Hizmet'), f = await say('Fatura'), m = await say('Musteri');
    await hataBekle(50106, SATINAL, { Ad: 'Dolu', Soyad: 'Deneme', Eposta: 'dolu@example.org', Telefon: null, PaketID: 1, AlanAdi: 'dolu.example', DonemAy: 12, SunucuID: 3 });
    esit(await say('Hizmet'), h); esit(await say('Fatura'), f); esit(await say('Musteri'), m); });

  grup = 'Procedure: sp_OdemeAl'; console.log(grup);
  await test('Parça ödeme: fatura Kısmi olur', async () => { const [r] = await q("EXEC dbo.sp_OdemeAl @FaturaID = 8, @Tutar = 10, @Yontem = N'Havale/EFT'"); esit(r.FaturaDurumu, 'Kısmi'); esit(r.KalanBorc, 29.90); });
  await test('KURAL: kalan borçtan fazla ödeme alınmaz → 50205, ödeme eklenmez', async () => {
    const once = await say('Odeme'); const e = await hataBekle(50205, 'EXEC dbo.sp_OdemeAl @FaturaID = 8, @Tutar = 100'); esit(/Kalan borç 29,90 TL/.test(e.message), true, 'mesaj'); esit(await say('Odeme'), once); });
  await test('Kalan tam ödenince fatura Ödendi; tekrar ödeme → 50204', async () => {
    const [r] = await q('EXEC dbo.sp_OdemeAl @FaturaID = 8, @Tutar = 29.90'); esit(r.FaturaDurumu, 'Ödendi'); esit(r.KalanBorc, 0); await hataBekle(50204, 'EXEC dbo.sp_OdemeAl @FaturaID = 8, @Tutar = 1'); });
  await test('Tutar 0 → 50201; olmayan fatura → 50202; iptal fatura → 50203', async () => {
    await hataBekle(50201, 'EXEC dbo.sp_OdemeAl @FaturaID = 4, @Tutar = 0'); await hataBekle(50202, 'EXEC dbo.sp_OdemeAl @FaturaID = 999, @Tutar = 5'); await hataBekle(50203, 'EXEC dbo.sp_OdemeAl @FaturaID = 12, @Tutar = 5'); });
  await test('Geçersiz ödeme yöntemi CHECK ile reddedilir (hata 547)', () => hataBekle(547, "EXEC dbo.sp_OdemeAl @FaturaID = 4, @Tutar = 5, @Yontem = N'Çek'"));
  await test('Askıdaki hizmetin borcu kapanınca hizmet yeniden Aktif olur', async () => {
    esit(await tek('SELECT Durum FROM dbo.Hizmet WHERE HizmetID = 9'), 'Askıda');
    const [r] = await q('EXEC dbo.sp_OdemeAl @FaturaID = 9, @Tutar = 814.98'); esit(r.HizmetDurumu, 'Aktif');
    esit(await tek("SELECT COUNT(*) FROM dbo.IslemLog WHERE Kaynak = 'trg_Hizmet_Log' AND KayitID = 9 AND EskiDeger = N'Askıda' AND YeniDeger = N'Aktif'"), 1, 'hizmet logu'); });

  grup = 'Procedure: sp_HizmetAskiyaAl / sp_GecikmisHizmetleriAskiyaAl'; console.log(grup);
  await test('KURAL: 5 gün gecikmiş hizmet askıya alınamaz → 50303', async () => {
    const e = await hataBekle(50303, 'EXEC dbo.sp_HizmetAskiyaAl @HizmetID = 6'); esit(/en uzun gecikme 5 gün/.test(e.message), true, 'mesaj'); esit(await tek('SELECT Durum FROM dbo.Hizmet WHERE HizmetID = 6'), 'Aktif'); });
  await test('Borcu olmayan hizmet askıya alınamaz → 50303', () => hataBekle(50303, 'EXEC dbo.sp_HizmetAskiyaAl @HizmetID = 1'));
  await test('KURAL: 20 gün gecikmiş hizmet askıya alınır', async () => { const [r] = await q('EXEC dbo.sp_HizmetAskiyaAl @HizmetID = 4'); esit(r.Durum, 'Askıda'); esit(r.GecikmeGunu, 20); });
  await test('Zaten askıdaki hizmet → 50302; olmayan hizmet → 50301', async () => { await hataBekle(50302, 'EXEC dbo.sp_HizmetAskiyaAl @HizmetID = 4'); await hataBekle(50301, 'EXEC dbo.sp_HizmetAskiyaAl @HizmetID = 999'); });
  await test('Toplu tarama (CURSOR): kalan uygun hizmetler (5 ve 11) askıya alınır, 6 alınmaz', async () => {
    const s = await q('EXEC dbo.sp_GecikmisHizmetleriAskiyaAl'); esit(JSON.stringify(s.map((x) => x.HizmetID)), '[5,11]');
    esit(await tek("SELECT COUNT(*) FROM dbo.Hizmet WHERE Durum = N'Askıda'"), 3); esit(await tek('SELECT Durum FROM dbo.Hizmet WHERE HizmetID = 6'), 'Aktif'); });
  await test('Toplu tarama ikinci kez: askıya alınacak hizmet yok', async () => { const s = await q('EXEC dbo.sp_GecikmisHizmetleriAskiyaAl'); esit(s.length, 1); esit(/yok/.test(s[0].Sonuc), true); });
  await test('Askıdaki hizmet: kısmi ödeme yetmez, borç bitince açılır', async () => {
    let [r] = await q('EXEC dbo.sp_OdemeAl @FaturaID = 11, @Tutar = 100'); esit(r.HizmetDurumu, 'Askıda');
    [r] = await q('EXEC dbo.sp_OdemeAl @FaturaID = 11, @Tutar = 314.98'); esit(r.HizmetDurumu, 'Aktif'); esit(r.FaturaDurumu, 'Ödendi'); });

  grup = 'Procedure: sp_HizmetYenile'; console.log(grup);
  await test('Yenileme: bitiş 12 ay uzar, yeni fatura kesilir', async () => {
    const once = await tek('SELECT BitisTarihi FROM dbo.Hizmet WHERE HizmetID = 1');
    const [r] = await q('EXEC dbo.sp_HizmetYenile @HizmetID = 1, @DonemAy = 12'); esit(r.Tutar, 814.98);
    esit(await tek('SELECT DATEDIFF(MONTH, @o, BitisTarihi) FROM dbo.Hizmet WHERE HizmetID = 1', { o: once }), 12); });
  await test('Ödenmemiş faturası varken yenilenemez → 50404', () => hataBekle(50404, 'EXEC dbo.sp_HizmetYenile @HizmetID = 1, @DonemAy = 12'));
  await test('İptal hizmet → 50403; geçersiz dönem → 50401; olmayan hizmet → 50402', async () => {
    await hataBekle(50403, 'EXEC dbo.sp_HizmetYenile @HizmetID = 12, @DonemAy = 12'); await hataBekle(50401, 'EXEC dbo.sp_HizmetYenile @HizmetID = 2, @DonemAy = 5'); await hataBekle(50402, 'EXEC dbo.sp_HizmetYenile @HizmetID = 999'); });

  grup = 'Procedure: sp_HizmetIptal / sp_HizmetTasi'; console.log(grup);
  await test('İptal: hizmet İptal olur, ödenmemiş faturası iptal edilir, sunucuda yer açılır', async () => {
    const bos = await tek('SELECT dbo.fn_SunucuBosKapasite(1)');
    const [r] = await q('EXEC dbo.sp_HizmetIptal @HizmetID = 6'); esit(r.Durum, 'İptal'); esit(r.IptalEdilenFatura, 1);
    esit(await tek('SELECT Durum FROM dbo.Fatura WHERE FaturaID = 6'), 'İptal'); esit(await tek('SELECT dbo.fn_SunucuBosKapasite(1)'), bos + 1); });
  await test('Zaten iptal → 50412; olmayan → 50411', async () => { await hataBekle(50412, 'EXEC dbo.sp_HizmetIptal @HizmetID = 6'); await hataBekle(50411, 'EXEC dbo.sp_HizmetIptal @HizmetID = 999'); });
  await test('İptal edilen alan adı yeniden satılabilir (filtreli benzersiz indeks)', async () => { const [r] = await al({ Eposta: 'yeni.musteri@example.org', AlanAdi: 'yildirimtur.example', DonemAy: 1 }); esit(r.AlanAdi, 'yildirimtur.example'); });
  await test('Dolu sunucuda yer açılınca taşıma başarılı olur', async () => {
    await q('EXEC dbo.sp_HizmetIptal @HizmetID = 2'); const [r] = await q('EXEC dbo.sp_HizmetTasi @HizmetID = 7, @HedefSunucuID = 3');
    esit(r.YeniSunucu, 'izm-web-01'); esit(r.HedefteKalanBosYer, 0);
    esit(await tek("SELECT COUNT(*) FROM dbo.IslemLog WHERE Kaynak = 'trg_Hizmet_Log' AND KayitID = 7 AND YeniDeger = 'izm-web-01'"), 1, 'taşıma logu'); });
  await test('Bakımdaki sunucuya taşıma → 50011 (trigger); aynı sunucu → 50424; olmayan hedef → 50423', async () => {
    await hataBekle(50011, 'EXEC dbo.sp_HizmetTasi @HizmetID = 7, @HedefSunucuID = 4'); await hataBekle(50424, 'EXEC dbo.sp_HizmetTasi @HizmetID = 7, @HedefSunucuID = 3');
    await hataBekle(50423, 'EXEC dbo.sp_HizmetTasi @HizmetID = 7, @HedefSunucuID = 99'); });

  grup = 'Procedure: sp_DestekTalebiAc / sp_DestekTalebiYanitla'; console.log(grup);
  let talep;
  await test('Talep açılır (durum Açık) ve loglanır', async () => {
    const [r] = await q("EXEC dbo.sp_DestekTalebiAc @MusteriID = 1, @HizmetID = 1, @Konu = N'Yedekten dönme', @Mesaj = N'Dünkü yedeği geri yükleyebilir misiniz?', @Oncelik = N'Yüksek'");
    talep = r.TalepID; esit(r.Durum, 'Açık'); esit(await tek("SELECT COUNT(*) FROM dbo.IslemLog WHERE Kaynak = 'sp_DestekTalebiAc' AND KayitID = @t", { t: talep }), 1); });
  await test('Başkasının hizmeti için talep → 50503; kısa metin → 50501; olmayan müşteri → 50502', async () => {
    await hataBekle(50503, "EXEC dbo.sp_DestekTalebiAc @MusteriID = 1, @HizmetID = 3, @Konu = N'Deneme', @Mesaj = N'Deneme mesajı'");
    await hataBekle(50501, "EXEC dbo.sp_DestekTalebiAc @MusteriID = 1, @Konu = N'x', @Mesaj = N'y'");
    await hataBekle(50502, "EXEC dbo.sp_DestekTalebiAc @MusteriID = 999, @Konu = N'Deneme', @Mesaj = N'Deneme mesajı'"); });
  await test('Yanıtla → Yanıtlandı; kapat → Kapalı + kapanış tarihi; kapalıya yanıt → 50513', async () => {
    let [r] = await q("EXEC dbo.sp_DestekTalebiYanitla @TalepID = @t, @Yanit = N'İnceliyoruz.'", { t: talep }); esit(r.Durum, 'Yanıtlandı'); esit(r.KapanisTarihi, null);
    [r] = await q("EXEC dbo.sp_DestekTalebiYanitla @TalepID = @t, @Yanit = N'Yedek geri yüklendi.', @Kapat = 1", { t: talep }); esit(r.Durum, 'Kapalı'); esit(r.KapanisTarihi !== null, true);
    await hataBekle(50513, "EXEC dbo.sp_DestekTalebiYanitla @TalepID = @t, @Yanit = N'Tekrar'", { t: talep });
    await hataBekle(50512, "EXEC dbo.sp_DestekTalebiYanitla @TalepID = 999, @Yanit = N'Tekrar'"); });

  grup = 'Eşzamanlılık ve sınır durumları'; console.log(grup);
  await test('Aynı faturaya aynı anda 6 tam ödeme: yalnız 1 tanesi kabul edilir', async () => {
    const kalan = Number(await tek('SELECT dbo.fn_FaturaKalanBorc(5)'));
    const s = await Promise.allSettled(Array.from({ length: 6 }, () => q('EXEC dbo.sp_OdemeAl @FaturaID = 5, @Tutar = @t', { t: kalan })));
    esit(s.filter((x) => x.status === 'fulfilled').length, 1, 'başarılı ödeme sayısı'); esit(await tek('SELECT dbo.fn_FaturaKalanBorc(5)'), 0); });
  await test('Son boş yere aynı anda 6 sipariş: yalnız 1 tanesi açılır', async () => {
    await q('EXEC dbo.sp_HizmetIptal @HizmetID = 3'); esit(await tek('SELECT dbo.fn_SunucuBosKapasite(3)'), 1);
    const s = await Promise.allSettled(Array.from({ length: 6 }, (_, i) => al({ Eposta: `yaris${i}@example.org`, AlanAdi: `yaris${i}.example`, SunucuID: 3 })));
    esit(s.filter((x) => x.status === 'fulfilled').length, 1, 'başarılı sipariş sayısı'); esit(await tek('SELECT dbo.fn_SunucuBosKapasite(3)'), 0); });
  await test('KURAL: tüm aktif sunucular dolunca satın alma → 50104', async () => {
    const bos = Number(await tek("SELECT SUM(Bos) FROM dbo.vw_SunucuDoluluk WHERE Durum = N'Aktif'"));
    for (let i = 0; i < bos; i++) await al({ Eposta: 'doldur@example.org', AlanAdi: `doldur${i}.example`, DonemAy: 1 });
    esit(await tek("SELECT SUM(Bos) FROM dbo.vw_SunucuDoluluk WHERE Durum = N'Aktif'"), 0);
    const e = await hataBekle(50104, SATINAL, { Ad: 'Son', Soyad: 'Sipariş', Eposta: 'son@example.org', Telefon: null, PaketID: 1, AlanAdi: 'son.example', DonemAy: 1, SunucuID: null });
    esit(/tüm aktif sunucular dolu/.test(e.message), true); });

  grup = 'Procedure: sp_DemoSifirla'; console.log(grup);
  await test('Sıfırlama: tablolar başlangıç sayılarına döner, sayaçlar 1’den başlar', async () => {
    const [r] = await q('EXEC dbo.sp_DemoSifirla');
    esit(JSON.stringify([r.Musteri, r.Paket, r.Sunucu, r.Hizmet, r.Fatura, r.Odeme, r.DestekTalebi]), '[8,7,4,12,12,7,4]');
    esit(await say('IslemLog'), 1); esit(await tek('SELECT MAX(HizmetID) FROM dbo.Hizmet'), 12); esit(await tek('SELECT MIN(MusteriID) FROM dbo.Musteri'), 1); });

  // ---- Özet ----
  const gecen = sonuclar.filter((s) => s.gecti).length;
  const kalan = sonuclar.length - gecen;
  console.log(`\nToplam ${sonuclar.length} test: \x1b[32m${gecen} geçti\x1b[0m` + (kalan ? `, \x1b[31m${kalan} kaldı\x1b[0m` : '') + '\n');

  const surum = (await tek('SELECT @@VERSION')).split('\n')[0].trim();
  let md = `# Test sonuçları\n\n- Tarih: ${new Date().toLocaleString('tr-TR', { timeZone: 'Europe/Istanbul' })}\n- Sunucu: ${surum}\n- Bağlanan giriş: \`${process.env.DB_USER}\` (en az yetkili uygulama girişi)\n- Sonuç: **${gecen} / ${sonuclar.length} test geçti**\n`;
  let g = '';
  for (const s of sonuclar) {
    if (s.grup !== g) { g = s.grup; md += `\n## ${g}\n\n| Sonuç | Test |\n|---|---|\n`; }
    md += `| ${s.gecti ? 'GEÇTİ' : '**KALDI**'} | ${s.ad}${s.gecti ? '' : ' — ' + s.hata.replace(/\|/g, '/')} |\n`;
  }
  fs.writeFileSync(path.join(__dirname, '..', 'docs', 'test-sonuclari.md'), md);
  fs.writeFileSync(path.join(__dirname, '..', 'docs', 'test-sonuclari.json'), JSON.stringify({ surum, gecen, toplam: sonuclar.length, sonuclar }, null, 1));
  process.exit(kalan ? 1 : 0);
})().catch((e) => { console.error('Test çalıştırılamadı: ' + e.message); process.exit(2); });
