// Veritabanı panelindeki hazır butonlar.
// Panelden SQL metni GELMEZ: istemci yalnız eylem kimliğini ve parametre değerlerini yollar.
// SQL metinleri burada sabittir, değerler sorguya parametre (@ad) olarak bağlanır.
const { sql } = require('./db');

const DONEMLER = [1, 3, 6, 12, 24];
const YONTEMLER = ['Kredi Kartı', 'Havale/EFT', 'Bakiye'];
const ONCELIKLER = ['Düşük', 'Normal', 'Yüksek'];

// Parametre tipleri → mssql tipi + doğrulama
const TIPLER = {
  int:      { sql: () => sql.Int,              oku: (v) => { if (!/^-?\d{1,9}$/.test(String(v))) throw new Error('tam sayı olmalı'); return parseInt(v, 10); }, yaz: (v) => String(v) },
  para:     { sql: () => sql.Decimal(10, 2),   oku: (v) => { const s = String(v).replace(',', '.'); if (!/^-?\d{1,7}(\.\d{1,2})?$/.test(s)) throw new Error('tutar olmalı (ör. 150.50)'); return Number(s); }, yaz: (v) => Number(v).toFixed(2) },
  bit:      { sql: () => sql.Bit,              oku: (v) => (v === true || v === 1 || v === '1' || v === 'true'), yaz: (v) => (v ? '1' : '0') },
  nvarchar: { sql: (p) => sql.NVarChar(p.uzunluk), oku: (v, p) => { const s = String(v); if (s.length > p.uzunluk) throw new Error(`en fazla ${p.uzunluk} karakter`); return s; }, yaz: (v) => "N'" + String(v).replace(/'/g, "''") + "'" },
  varchar:  { sql: (p) => sql.VarChar(p.uzunluk),  oku: (v, p) => { const s = String(v); if (s.length > p.uzunluk) throw new Error(`en fazla ${p.uzunluk} karakter`); return s; }, yaz: (v) => "'" + String(v).replace(/'/g, "''") + "'" },
};

const P = {
  musteri:  (o = {}) => ({ ad: 'MusteriID', etiket: 'Müşteri', tip: 'int', kaynak: 'musteriler', ...o }),
  paket:    (o = {}) => ({ ad: 'PaketID', etiket: 'Paket', tip: 'int', kaynak: 'paketler', ...o }),
  sunucu:   (o = {}) => ({ ad: 'SunucuID', etiket: 'Sunucu', tip: 'int', kaynak: 'sunucular', ...o }),
  hizmet:   (o = {}) => ({ ad: 'HizmetID', etiket: 'Hizmet', tip: 'int', kaynak: 'hizmetler', ...o }),
  fatura:   (o = {}) => ({ ad: 'FaturaID', etiket: 'Fatura', tip: 'int', kaynak: 'faturalar', ...o }),
  donem:    (o = {}) => ({ ad: 'DonemAy', etiket: 'Dönem (ay)', tip: 'int', secenekler: DONEMLER, varsayilan: 12, ...o }),
};

const EYLEMLER = [
  /* ------------------------------ Procedure'lar ------------------------------ */
  { id: 'satin-al', grup: 'Procedure', baslik: 'Hizmet satın al', nesne: 'sp_HizmetSatinAl',
    aciklama: 'Tek transaction: müşteri yoksa oluşturulur, en boş aktif sunucu seçilir, hizmet açılır, ilk fatura kesilir.',
    sql: 'EXEC dbo.sp_HizmetSatinAl @Ad = @Ad, @Soyad = @Soyad, @Eposta = @Eposta, @PaketID = @PaketID, @AlanAdi = @AlanAdi, @DonemAy = @DonemAy;',
    params: [
      { ad: 'Ad', etiket: 'Ad', tip: 'nvarchar', uzunluk: 50, varsayilan: 'Deniz' },
      { ad: 'Soyad', etiket: 'Soyad', tip: 'nvarchar', uzunluk: 50, varsayilan: 'Arslan' },
      { ad: 'Eposta', etiket: 'E-posta', tip: 'varchar', uzunluk: 120, varsayilan: 'deniz.arslan@example.com' },
      P.paket({ varsayilan: 2 }),
      { ad: 'AlanAdi', etiket: 'Alan adı', tip: 'varchar', uzunluk: 100, varsayilan: 'arslanmimarlik.example' },
      P.donem(),
    ], tablolar: ['Musteri', 'Hizmet', 'Fatura'] },

  { id: 'satin-al-dolu', grup: 'Procedure', baslik: 'Dolu sunucuya hizmet açmayı dene', nesne: 'sp_HizmetSatinAl', kural: true,
    aciklama: 'KURAL 1 — Dolu sunucuya hizmet açılmaz. Sunucu elle seçilir; doluysa procedure 50106 hatası verir ve hiçbir satır eklenmez.',
    sql: 'EXEC dbo.sp_HizmetSatinAl @Ad = @Ad, @Soyad = @Soyad, @Eposta = @Eposta, @PaketID = @PaketID, @AlanAdi = @AlanAdi, @DonemAy = @DonemAy, @SunucuID = @SunucuID;',
    params: [
      { ad: 'Ad', etiket: 'Ad', tip: 'nvarchar', uzunluk: 50, varsayilan: 'Selin' },
      { ad: 'Soyad', etiket: 'Soyad', tip: 'nvarchar', uzunluk: 50, varsayilan: 'Korkmaz' },
      { ad: 'Eposta', etiket: 'E-posta', tip: 'varchar', uzunluk: 120, varsayilan: 'selin.korkmaz@example.com' },
      P.paket({ varsayilan: 1 }),
      { ad: 'AlanAdi', etiket: 'Alan adı', tip: 'varchar', uzunluk: 100, varsayilan: 'korkmazcicek.example' },
      P.donem(),
      P.sunucu({ varsayilan: 3 }),
    ], tablolar: ['Musteri', 'Hizmet', 'Fatura'] },

  { id: 'odeme-al', grup: 'Procedure', baslik: 'Ödeme al', nesne: 'sp_OdemeAl',
    aciklama: 'Faturaya tam ya da parça ödeme alır. Fatura durumunu trigger günceller; borcu biten askıdaki hizmet yeniden açılır.',
    sql: 'EXEC dbo.sp_OdemeAl @FaturaID = @FaturaID, @Tutar = @Tutar, @Yontem = @Yontem;',
    params: [ P.fatura({ varsayilan: 8 }), { ad: 'Tutar', etiket: 'Tutar (TL)', tip: 'para', varsayilan: '20.00' },
              { ad: 'Yontem', etiket: 'Yöntem', tip: 'nvarchar', uzunluk: 20, secenekler: YONTEMLER, varsayilan: 'Kredi Kartı' } ],
    tablolar: ['Odeme', 'Fatura', 'Hizmet'] },

  { id: 'fazla-odeme', grup: 'Procedure', baslik: 'Faturadan fazla ödeme dene', nesne: 'sp_OdemeAl', kural: true,
    aciklama: 'KURAL 2 — Faturadan fazla ödeme alınmaz. Kalan borçtan büyük tutar gönderilir; procedure 50205 hatası verir, ödeme eklenmez.',
    sql: 'EXEC dbo.sp_OdemeAl @FaturaID = @FaturaID, @Tutar = @Tutar, @Yontem = @Yontem;',
    params: [ P.fatura({ varsayilan: 3 }), { ad: 'Tutar', etiket: 'Tutar (TL)', tip: 'para', varsayilan: '5000.00' },
              { ad: 'Yontem', etiket: 'Yöntem', tip: 'nvarchar', uzunluk: 20, secenekler: YONTEMLER, varsayilan: 'Havale/EFT' } ],
    tablolar: ['Odeme', 'Fatura'] },

  { id: 'askiya-al', grup: 'Procedure', baslik: 'Hizmeti askıya al', nesne: 'sp_HizmetAskiyaAl', kural: true,
    aciklama: 'KURAL 3 — Yalnız en az 15 gün gecikmiş faturası olan hizmet askıya alınabilir. 5 gün gecikmiş hizmeti seçerseniz 50303 hatası alırsınız.',
    sql: 'EXEC dbo.sp_HizmetAskiyaAl @HizmetID = @HizmetID;',
    params: [ P.hizmet({ varsayilan: 4 }) ], tablolar: ['Hizmet'] },

  { id: 'toplu-aski', grup: 'Procedure', baslik: 'Gecikmiş hizmetleri toplu askıya al', nesne: 'sp_GecikmisHizmetleriAskiyaAl', kural: true,
    aciklama: 'KURAL 3 — CURSOR ile 15 günü geçen bütün hizmetleri gezer, her biri için sp_HizmetAskiyaAl çağırır. Gecikmesi 15 günden az olanlara dokunmaz.',
    sql: 'EXEC dbo.sp_GecikmisHizmetleriAskiyaAl;', params: [], tablolar: ['Hizmet'] },

  { id: 'yenile', grup: 'Procedure', baslik: 'Hizmeti yenile', nesne: 'sp_HizmetYenile',
    aciklama: 'Bitiş tarihini uzatır ve yeni dönem faturasını keser. Ödenmemiş faturası olan hizmet yenilenemez (50404).',
    sql: 'EXEC dbo.sp_HizmetYenile @HizmetID = @HizmetID, @DonemAy = @DonemAy;',
    params: [ P.hizmet({ varsayilan: 1 }), P.donem() ], tablolar: ['Hizmet', 'Fatura'] },

  { id: 'iptal', grup: 'Procedure', baslik: 'Hizmeti iptal et', nesne: 'sp_HizmetIptal',
    aciklama: 'Hizmeti iptal eder, hiç ödeme alınmamış faturasını iptal eder. Sunucuda yer boşalır.',
    sql: 'EXEC dbo.sp_HizmetIptal @HizmetID = @HizmetID;',
    params: [ P.hizmet({ varsayilan: 2 }) ], tablolar: ['Hizmet', 'Fatura'] },

  { id: 'tasi', grup: 'Procedure', baslik: 'Hizmeti başka sunucuya taşı', nesne: 'sp_HizmetTasi',
    aciklama: 'Procedure kapasiteye bakmaz; hedef dolu ya da bakımdaysa trg_Hizmet_KapasiteKontrol işlemi geri aldırır.',
    sql: 'EXEC dbo.sp_HizmetTasi @HizmetID = @HizmetID, @HedefSunucuID = @HedefSunucuID;',
    params: [ P.hizmet({ varsayilan: 4 }), P.sunucu({ ad: 'HedefSunucuID', etiket: 'Hedef sunucu', varsayilan: 2 }) ], tablolar: ['Hizmet'] },

  { id: 'destek-ac', grup: 'Procedure', baslik: 'Destek talebi aç', nesne: 'sp_DestekTalebiAc',
    aciklama: 'Müşteri adına talep açar. Hizmet seçilirse o müşteriye ait olmalıdır (değilse 50503).',
    sql: 'EXEC dbo.sp_DestekTalebiAc @MusteriID = @MusteriID, @HizmetID = @HizmetID, @Konu = @Konu, @Mesaj = @Mesaj, @Oncelik = @Oncelik;',
    params: [ P.musteri({ varsayilan: 2 }), P.hizmet({ bosOlabilir: true, varsayilan: 2 }),
              { ad: 'Konu', etiket: 'Konu', tip: 'nvarchar', uzunluk: 120, varsayilan: 'Alan adı yönlendirme' },
              { ad: 'Mesaj', etiket: 'Mesaj', tip: 'nvarchar', uzunluk: 1000, varsayilan: 'Alan adımı yeni sunucuya nasıl yönlendirebilirim?' },
              { ad: 'Oncelik', etiket: 'Öncelik', tip: 'nvarchar', uzunluk: 10, secenekler: ONCELIKLER, varsayilan: 'Normal' } ],
    tablolar: ['DestekTalebi'] },

  { id: 'destek-yanitla', grup: 'Procedure', baslik: 'Destek talebini yanıtla / kapat', nesne: 'sp_DestekTalebiYanitla',
    aciklama: 'Talebe yanıt yazar; "kapat" seçilirse durumu Kapalı yapar ve kapanış tarihini doldurur.',
    sql: 'EXEC dbo.sp_DestekTalebiYanitla @TalepID = @TalepID, @Yanit = @Yanit, @Kapat = @Kapat;',
    params: [ { ad: 'TalepID', etiket: 'Talep', tip: 'int', kaynak: 'talepler', varsayilan: 3 },
              { ad: 'Yanit', etiket: 'Yanıt', tip: 'nvarchar', uzunluk: 1000, varsayilan: 'Ödemeniz alındıktan sonra hizmetiniz otomatik açılacaktır.' },
              { ad: 'Kapat', etiket: 'Talebi kapat', tip: 'bit', varsayilan: false } ],
    tablolar: ['DestekTalebi'] },

  { id: 'demo-sifirla', grup: 'Procedure', baslik: 'Demo verisini sıfırla', nesne: 'sp_DemoSifirla',
    aciklama: 'Bütün tabloları boşaltır ve örnek veriyi yeniden yükler. Sunumdan önce başlangıç durumuna dönmek için.',
    sql: 'EXEC dbo.sp_DemoSifirla;', params: [], tablolar: ['Hizmet', 'Fatura', 'Odeme'] },

  /* ------------------------------ Trigger testleri ------------------------------ */
  { id: 'trg-kapasite', grup: 'Trigger', baslik: 'Dolu sunucuya doğrudan INSERT', nesne: 'trg_Hizmet_KapasiteKontrol', kural: true,
    aciklama: 'Test procedure\'ü kapasiteye BAKMADAN Hizmet tablosuna INSERT yapar. Sunucu doluysa trigger 50010 fırlatır, INSERT geri alınır.',
    sql: 'EXEC dbo.sp_Test_KontrolsuzHizmetEkle @SunucuID = @SunucuID;',
    icSql: 'INSERT INTO dbo.Hizmet (MusteriID, PaketID, SunucuID, AlanAdi, BitisTarihi) VALUES (…, …, @SunucuID, …, …);  -- kapasite kontrolü yok',
    params: [ P.sunucu({ varsayilan: 3 }) ], tablolar: ['Hizmet'] },

  { id: 'trg-odeme', grup: 'Trigger', baslik: 'Faturadan fazla doğrudan ödeme INSERT', nesne: 'trg_Odeme_Kontrol', kural: true,
    aciklama: 'Test procedure\'ü kalan borca BAKMADAN Odeme tablosuna INSERT yapar. Toplam fatura tutarını aşarsa trigger 50020 fırlatır.',
    sql: 'EXEC dbo.sp_Test_KontrolsuzOdemeEkle @FaturaID = @FaturaID, @Tutar = @Tutar;',
    icSql: "INSERT INTO dbo.Odeme (FaturaID, Tutar, Yontem) VALUES (@FaturaID, @Tutar, N'Havale/EFT');  -- kalan borç kontrolü yok",
    params: [ P.fatura({ varsayilan: 3 }), { ad: 'Tutar', etiket: 'Tutar (TL)', tip: 'para', varsayilan: '9999.00' } ], tablolar: ['Odeme', 'Fatura'] },

  { id: 'trg-log', grup: 'Trigger', baslik: 'Log satırı silmeyi dene', nesne: 'trg_IslemLog_Koruma',
    aciklama: 'IslemLog tablosundan DELETE dener. INSTEAD OF trigger 50030 fırlatır; log yalnız eklenir.',
    sql: 'EXEC dbo.sp_Test_LogSilmeyiDene;',
    icSql: 'DELETE FROM dbo.IslemLog WHERE LogID = (SELECT MIN(LogID) FROM dbo.IslemLog);',
    params: [], tablolar: ['IslemLog'] },

  /* ------------------------------ Fonksiyonlar ------------------------------ */
  { id: 'fn-kapasite', grup: 'Fonksiyon', baslik: 'Sunucuda boş yer', nesne: 'fn_SunucuBosKapasite',
    aciklama: 'Kapasite − iptal olmayan hizmet sayısı. Satın alma procedure\'ü sunucu seçerken bunu kullanır.',
    sql: 'SELECT s.SunucuAdi, s.Kapasite, BosYer = dbo.fn_SunucuBosKapasite(s.SunucuID) FROM dbo.Sunucu s WHERE s.SunucuID = @SunucuID;',
    params: [ P.sunucu({ varsayilan: 3 }) ], tablolar: [] },
  { id: 'fn-kalan', grup: 'Fonksiyon', baslik: 'Faturanın kalan borcu', nesne: 'fn_FaturaKalanBorc',
    aciklama: 'Fatura tutarı − yapılan ödemelerin toplamı. sp_OdemeAl fazla ödemeyi bununla yakalar.',
    sql: 'SELECT f.FaturaID, f.Tutar, f.Durum, KalanBorc = dbo.fn_FaturaKalanBorc(f.FaturaID) FROM dbo.Fatura f WHERE f.FaturaID = @FaturaID;',
    params: [ P.fatura({ varsayilan: 3 }) ], tablolar: [] },
  { id: 'fn-gecikme', grup: 'Fonksiyon', baslik: 'Faturanın gecikme günü', nesne: 'fn_GecikmeGunu',
    aciklama: 'Son ödeme tarihinden bugüne geçen gün. Ödenmiş ya da vadesi gelmemiş faturada 0.',
    sql: 'SELECT f.FaturaID, f.SonOdemeTarihi, f.Durum, GecikmeGunu = dbo.fn_GecikmeGunu(f.FaturaID) FROM dbo.Fatura f WHERE f.FaturaID = @FaturaID;',
    params: [ P.fatura({ varsayilan: 4 }) ], tablolar: [] },
  { id: 'fn-tutar', grup: 'Fonksiyon', baslik: 'Dönem tutarı (indirimli fiyat)', nesne: 'fn_DonemTutari',
    aciklama: 'Aylık fiyat × ay; 6 ayda %5, 12 ayda %15, 24 ayda %25 indirim. Ana sayfadaki fiyatlar da buradan gelir.',
    sql: 'SELECT p.PaketAdi, p.AylikFiyat, DonemAy = @DonemAy, DonemTutari = dbo.fn_DonemTutari(p.PaketID, @DonemAy) FROM dbo.Paket p WHERE p.PaketID = @PaketID;',
    params: [ P.paket({ varsayilan: 2 }), P.donem() ], tablolar: [] },
  { id: 'fn-hizmetler', grup: 'Fonksiyon', baslik: 'Müşterinin hizmetleri (tablo döndüren)', nesne: 'fn_MusteriHizmetleri',
    aciklama: 'Inline table-valued function: FROM içinde tablo gibi kullanılır, her hizmetin açık borcunu da verir.',
    sql: 'SELECT * FROM dbo.fn_MusteriHizmetleri(@MusteriID);',
    params: [ P.musteri({ varsayilan: 1 }) ], tablolar: [] },

  /* ------------------------------ Viewlar ------------------------------ */
  { id: 'vw-doluluk', grup: 'View', baslik: 'Sunucu doluluk raporu', nesne: 'vw_SunucuDoluluk',
    aciklama: 'Her sunucunun kapasitesi, kullanılan ve boş yeri, etiketi (Müsait / Dolu / Bakımda).',
    sql: 'SELECT * FROM dbo.vw_SunucuDoluluk ORDER BY SunucuID;', params: [], tablolar: [] },
  { id: 'vw-gecikmis', grup: 'View', baslik: 'Gecikmiş faturalar', nesne: 'vw_GecikmisFaturalar', kural: true,
    aciklama: 'KURAL 3 — Gecikme günü ve "askıya alınabilir mi" sütunu (15 gün ve üzeri, hizmet aktifse 1).',
    sql: 'SELECT * FROM dbo.vw_GecikmisFaturalar ORDER BY GecikmeGunu DESC;', params: [], tablolar: [] },
  { id: 'vw-fatura', grup: 'View', baslik: 'Fatura özeti', nesne: 'vw_FaturaOzet',
    aciklama: 'Her fatura için ödenen, kalan ve gecikme günü hesaplanmış halde.',
    sql: 'SELECT * FROM dbo.vw_FaturaOzet ORDER BY FaturaID;', params: [], tablolar: [] },
  { id: 'vw-hizmet', grup: 'View', baslik: 'Hizmet detayı', nesne: 'vw_HizmetDetay',
    aciklama: 'Hizmetler; müşteri, paket ve sunucu adlarıyla (4 tablonun JOIN\'i).',
    sql: 'SELECT * FROM dbo.vw_HizmetDetay ORDER BY HizmetID;', params: [], tablolar: [] },
  { id: 'vw-borc', grup: 'View', baslik: 'Müşteri borç durumu', nesne: 'vw_MusteriBorcDurumu',
    aciklama: 'Müşteri başına toplam fatura, ödenen, kalan borç ve en uzun gecikme.',
    sql: 'SELECT * FROM dbo.vw_MusteriBorcDurumu ORDER BY KalanBorc DESC, MusteriID;', params: [], tablolar: [] },
  { id: 'vw-tahsilat', grup: 'View', baslik: 'Aylık tahsilat', nesne: 'vw_AylikTahsilat',
    aciklama: 'Ödemelerin ay ve yönteme göre toplamı.',
    sql: 'SELECT * FROM dbo.vw_AylikTahsilat ORDER BY Yil DESC, Ay DESC;', params: [], tablolar: [] },
];

const HARITA = new Map(EYLEMLER.map((e) => [e.id, e]));

// İstemciden gelen değerleri doğrular; { ad, tip, deger } listesi döndürür
function parametreleriHazirla(eylem, girdi) {
  const hazir = [];
  for (const p of eylem.params) {
    const tip = TIPLER[p.tip];
    let ham = girdi ? girdi[p.ad] : undefined;
    if (ham === undefined || ham === null || ham === '') {
      if (p.tip === 'bit') ham = false;
      else if (p.bosOlabilir) { hazir.push({ p, deger: null }); continue; }
      else throw Object.assign(new Error(`"${p.etiket}" boş bırakılamaz.`), { girdiHatasi: true });
    }
    let deger;
    try { deger = tip.oku(ham, p); } catch (e) { throw Object.assign(new Error(`"${p.etiket}": ${e.message}.`), { girdiHatasi: true }); }
    if (p.secenekler && !p.secenekler.includes(deger)) throw Object.assign(new Error(`"${p.etiket}" için geçersiz seçim.`), { girdiHatasi: true });
    hazir.push({ p, deger });
  }
  return hazir;
}

function bagla(istek, hazir) {
  for (const { p, deger } of hazir) istek.input(p.ad, TIPLER[p.tip].sql(p), deger);
  return istek;
}

// Ekranda göstermek için: parametre adı → T-SQL sabiti olarak yazılmış değer (çalıştırmada kullanılmaz)
function gosterim(hazir) {
  return hazir.map(({ p, deger }) => ({ ad: '@' + p.ad, tip: p.tip === 'para' ? 'DECIMAL(10,2)' : p.tip === 'nvarchar' ? `NVARCHAR(${p.uzunluk})` : p.tip === 'varchar' ? `VARCHAR(${p.uzunluk})` : p.tip.toUpperCase(),
                                        deger: deger === null ? 'NULL' : TIPLER[p.tip].yaz(deger) }));
}

module.exports = { EYLEMLER, HARITA, parametreleriHazirla, bagla, gosterim, DONEMLER, YONTEMLER };
