# Hosting Firması Otomasyonu

Veri Tabanı Programlama 2 dönem ödevi. Bir hosting firmasının müşteri, paket, sunucu, hizmet, fatura, ödeme ve destek
süreçlerini **SQL Server (T-SQL)** üzerinde yürüten veritabanı ve onu kullanan **Node.js + Express** web uygulaması.

## Teslim içeriği

| Ne | Nerede |
|---|---|
| **Proje raporu (PDF, 50 sayfa)** | [`Rapor.pdf`](Rapor.pdf) |
| Uygulama dokümantasyonu | bu sayfa (README) |
| Veritabanı kodları (T-SQL) | [`sql/`](sql/) — tek dosyada: [`sql/tum_kurulum.sql`](sql/tum_kurulum.sql) |
| Web uygulaması kodları | [`server/`](server/) (Node.js / Express), [`public/`](public/) (HTML, CSS, JS) |
| Testler ve sonuçları | [`test/`](test/), [`docs/test-sonuclari.md`](docs/test-sonuclari.md) |
| Ekran görüntüleri | [`docs/ekran/`](docs/ekran/) |
| ER diyagramı | [`public/img/er.svg`](public/img/er.svg) |
| Sunum soruları ve cevapları | [`docs/sunum-sorulari.md`](docs/sunum-sorulari.md) |
| Canlı demo | https://vt2.chelfor.com (ana sayfa) · https://vt2.chelfor.com/panel (veritabanı paneli, parolalı) |

![ER diyagramı](public/img/er.svg)

![Veritabanı paneli](docs/ekran/13-panel-satin-al.png)

“Poyraz Hosting” kurgusal bir markadır; gerçek satış ya da ödeme yapılmaz.

## Neler var

| | Adet | Nesneler |
|---|---|---|
| Tablo | 8 | Musteri, Paket, Sunucu, Hizmet, Fatura, Odeme, DestekTalebi, IslemLog |
| Stored procedure | 14 | 9 iş procedure'ü + sp_DemoSifirla + sp_HataLogla + 3 trigger test procedure'ü |
| Trigger | 5 | kapasite kontrolü, ödeme kontrolü, hizmet logu, fatura logu, log koruması |
| Fonksiyon | 5 | 4 skaler + 1 tablo döndüren |
| View | 6 | doluluk, hizmet detayı, fatura özeti, gecikmiş faturalar, müşteri borcu, aylık tahsilat |

İş kuralları (hem procedure hem trigger düzeyinde korunur):

1. **Dolu sunucuya hizmet açılmaz.** `sp_HizmetSatinAl` (50104/50106) + `trg_Hizmet_KapasiteKontrol` (50010)
2. **Faturadan fazla ödeme alınmaz.** `sp_OdemeAl` (50205) + `trg_Odeme_Kontrol` (50020)
3. **Hizmet ancak en az 15 gün gecikmiş faturası varsa askıya alınabilir.** `sp_HizmetAskiyaAl` (50303)

## Tek komutla kurulum

Gerekenler: **SQL Server 2019+** (SQL kimlik doğrulaması açık, `sa` ya da sysadmin bir giriş) ve **Node.js 18+**.

Linux / macOS:

```bash
SA_PASSWORD='sa-parolanız' ./kur.sh
```

Windows (parolayı sorar):

```bat
kur.bat
```

Betik sırasıyla şunları yapar: `npm install` → `HostingDB` veritabanını oluşturur → `sql/01..07` dosyalarını çalıştırır →
örnek veriyi yükler → en az yetkili `vt2_app` girişini açar → `.env` dosyasını yazar → panel parolasını ekrana yazar.

Sonra:

```bash
npm start      # http://localhost:3000
npm test       # 59 veritabanı testi (demo verisini sıfırlar)
```

Veritabanını silip baştan kurmak için `./kur.sh --sifirla`. SQL Server başka makinedeyse
`DB_SERVER=10.0.0.5 DB_PORT=1433 SA_PASSWORD=... ./kur.sh`. Panel parolasını değiştirmek için `npm run sifre -- YeniParola`.

### Yalnız veritabanını kurmak (SSMS)

`sql/tum_kurulum.sql` dosyasını SSMS'te açıp çalıştırın (F5). Yedi dosyanın birleşimidir; `HostingDB`'yi silip yeniden kurar.
sqlcmd ile: `sqlcmd -S localhost -U sa -P "parola" -C -I -i sql/tum_kurulum.sql` (`-I` zorunlu).

## Klasör yapısı

```
sql/        01_tablolar  02_fonksiyonlar  03_viewlar  04_triggerlar  05_procedurelar  06_ornek_veri  07_yetkiler
            tum_kurulum.sql (hepsi tek dosyada)
server/     app.js (Express, API)   db.js (bağlantı)   eylemler.js (paneldeki hazır butonların sabit listesi)
public/     index.html (ana sayfa)  panel.html (veritabanı paneli)  css/  js/  img/er.svg
scripts/    kur.js (kurulum)  sifre.js (panel parolası)  birlestir.js (tum_kurulum.sql üretir)
test/       test.js (veritabanı testleri)  api-test.js (HTTP testleri)
Rapor.pdf   proje raporu
docs/       rapor.pdf  rapor.html  sunum-sorulari.md  test-sonuclari.md  ekran/ (ekran görüntüleri)
```

## Web uygulaması

**Ana sayfa** — Paketler ve dönem fiyatları `Paket` tablosundan ve `fn_DonemTutari` fonksiyonundan gelir. “Altyapı durumu”
kutusu `vw_SunucuDoluluk` view'ını gösterir. “Satın al” `sp_HizmetSatinAl`, ödeme adımı `sp_OdemeAl` çağırır.

**Veritabanı paneli** (`/panel`) — Serbest SQL alanı yoktur. Her buton `server/eylemler.js` içindeki sabit bir komutu
çalıştırır; tarayıcıdan yalnız eylem kimliği ve parametre değerleri gider. Her çalıştırmada şunlar gösterilir:

- sonuç (başarılı / hata numarası ve mesajı, hatayı fırlatan nesne),
- çalışan SQL ve gönderilen parametreler,
- dönen sonuç kümesi,
- ilgili tabloların **önceki ve sonraki hali** (yeni satır, değişen hücre, silinen satır işaretli),
- o işlemin yazdığı log satırları.

Diğer sekmeler: Tablolar (8 tablo + 6 view), Kaynak kod (procedure/trigger/fonksiyon/view tanımları), Şema ve ER, Loglar.

## Güvenlik

- Bütün sorgular parametrelidir; kullanıcı girdisi SQL metnine eklenmez.
- Uygulama `vt2_app` girişiyle bağlanır: yalnız `SELECT` + `EXECUTE`. Tablolara doğrudan yazamaz (test edilir: hata 229).
- Panel parolası `.env` içinde scrypt özeti olarak durur. Oturum çerezi `HttpOnly`, `SameSite=Strict`.
- Durum değiştiren istekler JSON gövde ve aynı kaynak (Origin) kontrolünden geçer. Giriş ve sipariş uçlarında hız sınırı vardır.
- İnternetten ödeme sıralı fatura numarasıyla değil, faturaya özel tahmin edilemez `OdemeKodu` ile yapılır.
- İçerik güvenlik politikası (CSP) satır içi betik ve stile izin vermez.

## Testler

| Dosya | Kapsam | Sonuç |
|---|---|---|
| `test/test.js` | Her procedure, trigger, fonksiyon ve view; başarılı ve hatalı senaryolar, eşzamanlılık, yetki | 59 / 59 |
| `test/api-test.js` | HTTP uçları, panel oturumu, her hazır buton, yetkisiz erişim, girdi doğrulama | 57 / 57 |

HTTP testi çalışan sunucuya karşı: `PANEL_SIFRE=... node test/api-test.js http://localhost:3000`

## Bilinen sınırlar

- Kurulum ve testler Linux üzerinde SQL Server 2022 ile yapıldı. `kur.bat` ve SSMS yolu Windows'ta denenmedi
  (`tum_kurulum.sql` sqlcmd ile denendi).
- Windows kimlik doğrulaması desteklenmez; SQL kimlik doğrulaması gerekir.
- Müşteri girişi yoktur: sipariş e-posta adresiyle eşleşir. Gerçek bir sistemde e-posta doğrulaması ve müşteri oturumu gerekir.
- Ödeme demodur: kart bilgisi istenmez, yalnız veritabanına ödeme kaydı yazılır.
- KDV, kur, iade ve fatura numarası serisi gibi muhasebe ayrıntıları kapsam dışıdır.
