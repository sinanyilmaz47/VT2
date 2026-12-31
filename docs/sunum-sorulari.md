# Sunumda sorulabilecek sorular ve cevapları

Cevaplar bu projedeki gerçek koda göre yazıldı; parantez içindeki dosya adlarından ilgili yere bakabilirsiniz.

## Tasarım ve normalizasyon

**1. Veritabanı neden 3NF'te? Bir örnekle gösterir misin?**
Her tabloda anahtar olmayan kolonlar yalnız o tablonun anahtarına bağlı. Örnek: `Hizmet` tablosunda paket adı ya da fiyatı yok,
yalnız `PaketID` var; fiyat `Paket` tablosunda tek yerde durur. Müşterinin adı `Fatura`da tekrarlanmaz, `Fatura → Hizmet → Musteri`
üzerinden bulunur. Tekrarlayan grup yok (1NF), bileşik anahtara kısmi bağımlılık yok çünkü bütün anahtarlar tek kolon (2NF),
geçişli bağımlılık yok (3NF).

**2. `Fatura.Durum` ödemelerden hesaplanabiliyor. Bu bir normalizasyon ihlali değil mi?**
3NF ihlali değil: `Durum` faturanın anahtarına bağlı, başka bir anahtar olmayan kolona değil. Türetilmiş veri olduğu doğru; bilerek
tutuldu çünkü “İptal” durumu ödemelerden hesaplanamaz ve gecikmiş fatura taraması filtreli indeksle bu kolonu kullanır. Tutarlılığı
`trg_Odeme_Kontrol` sağlar: her ödeme eklenip silindiğinde durumu yeniden hesaplar. Uygulama kullanıcısı tabloya doğrudan
yazamadığı için durum elle bozulamaz.

**3. Sunucunun doluluk sayısını neden ayrı bir kolonda tutmadın?**
Sayaç kolonu tutulsaydı her hizmet ekleme/iptal/taşımada güncellenmesi gerekirdi ve bir yerde unutulursa yanlış kalırdı. Onun
yerine `fn_SunucuBosKapasite` her seferinde `Hizmet` tablosundan sayar. `IX_Hizmet_Sunucu_Durum` indeksi bu sayımı ucuzlatır.

**4. `IslemLog` tablosunun neden yabancı anahtarı yok?**
Log her tablodan kayıt alır (`TabloAdi` + `KayitID`). Tek bir tabloya FK verilemez. Ayrıca log, başarısız olup geri alınan
işlemleri de yazar; o durumda gösterdiği kayıt hiç oluşmamış olabilir.

**5. Bir hizmetin birden çok faturası olabilir mi? Bir faturanın birden çok ödemesi?**
İkisi de evet (1-N). Yenilemede aynı hizmete yeni fatura kesilir (`sp_HizmetYenile`). Faturaya parça parça ödeme yapılabilir;
toplam, fatura tutarını aşamaz.

**6. Veritabanı harmanlaması neden `Turkish_CI_AS`, ama `AlanAdi` ve `Eposta` neden `Latin1_General_CI_AS`?**
İsimlerde Türkçe sıralama ve karşılaştırma doğru olsun diye veritabanı Türkçe. Ama Türkçe kuralda `LOWER('I')` sonucu `ı` olur;
alan adı ve e-posta gibi teknik alanlarda bu yanlıştır (`SITE.COM` → `sıte.com`). O iki kolon bu yüzden Latin harmanlamalı.
Geliştirme sırasında bunun iki yan etkisini gördüm: farklı harmanlamalı iki kolonu `CONCAT` ile birleştirince “collation conflict”
hatası çıktı, sistem tip adlarını `UPPER` ile büyütünce `İNT` oldu. İkisi de `COLLATE` ile düzeltildi.

## Kısıtlar ve indeksler

**7. Hangi kısıt türlerini kullandın?**
PRIMARY KEY (8), FOREIGN KEY (7), UNIQUE (e-posta, paket adı, sunucu adı, IP, ödeme kodu), CHECK (durum listeleri, pozitif tutar,
tarih sırası, alan adı biçimi, “kapalı talebin kapanış tarihi olmalı”), DEFAULT (tarihler, durumlar), NOT NULL.

**8. `UX_Hizmet_AlanAdi_Canli` nedir, neden düz UNIQUE değil?**
Filtreli benzersiz indeks: `WHERE Durum <> N'İptal'`. Aynı alan adı aynı anda yalnız bir canlı hizmette olabilir, ama iptal edilmiş
bir hizmetin alan adı yeniden satılabilir. Düz UNIQUE olsaydı iptal edilen alan adı sonsuza kadar kilitli kalırdı.

**9. İndeksleri neye göre seçtin?**
Üç ölçüt: yabancı anahtar kolonları (JOIN'ler), iş kurallarının sık sorduğu sorular (sunucudaki hizmet sayısı, faturanın ödeme
toplamı) ve raporlar. `IX_Odeme_Fatura` `INCLUDE (Tutar)` içerir; “bu faturaya ne kadar ödendi” sorusu tabloya gitmeden indeksten
cevaplanır (covering index). `IX_Fatura_Acik_SonOdeme` yalnız ödenmemiş faturaları tutar, o yüzden küçük kalır.

**10. Alan adı biçimini CHECK ile nasıl kontrol ettin?**
`AlanAdi COLLATE Latin1_General_BIN NOT LIKE '%[^a-z0-9.-]%'`. İkili harmanlamada `a-z` aralığı yalnız küçük ASCII harfleri kapsar;
büyük harf, boşluk ve Türkçe karakter reddedilir.

## Transaction ve hata yönetimi

**11. Satın alma neden tek transaction?**
Müşteri kaydı, hizmet ve fatura birlikte anlamlıdır. Hizmet eklenirken hata olursa (örneğin sunucu dolu) önceki adımda eklenen
müşteri kaydı da geri alınır. Testte bu doğrulanıyor: geçersiz alan adıyla sipariş sonrası müşteri sayısı değişmiyor.

**12. TRY/CATCH bloğunda ne yapıyorsun?**
`IF @@TRANCOUNT > 0 ROLLBACK` → `sp_HataLogla` ile hatayı log tablosuna yaz → `THROW` ile aynı hatayı çağırana ilet. Log, ROLLBACK'ten
sonra yazıldığı için geri alınan işlemin izi kalır.

**13. `SET XACT_ABORT ON` ne işe yarıyor?**
Çalışma zamanı hatasında transaction'ın kesin geri alınmasını sağlar. Kapalıyken bazı hatalarda (örneğin kısıt ihlali) yalnız o
ifade iptal olur, transaction açık kalabilir ve yarım iş commit edilebilir.

**14. `RAISERROR` yerine neden `THROW`?**
`THROW` hatayı her zaman CATCH'e düşürür, parametresiz kullanımda yakalanan hatayı numarası ve satırıyla aynen yeniden fırlatır ve
`XACT_ABORT` ile uyumludur. Kendi hata numaralarımı (50000 üstü) uygulama tarafında “iş kuralı hatası” olarak ayırt ediyorum.

**15. Aynı anda iki kişi son boş yere sipariş verirse ne olur?**
Procedure sunucuyu `WITH (UPDLOCK, HOLDLOCK)` ile okur; ikinci işlem birincinin bitmesini bekler ve yer kalmadığını görür. Bu da
atlanırsa trigger son durumu sayıp reddeder. Testte 6 eşzamanlı siparişten yalnız 1'i kabul ediliyor; aynı faturaya 6 eşzamanlı
tam ödemeden de yalnız 1'i.

## Trigger, fonksiyon, view

**16. Kural zaten procedure'da kontrol ediliyorsa trigger neden var?**
Procedure atlanıp tabloya doğrudan INSERT/UPDATE yazılabilir (başka bir uygulama, SSMS, hatalı bir procedure). Trigger kuralı
verinin yanında tutar. Paneldeki “Trigger testleri” bunu gösterir: kontrol yapmayan test procedure'ü doğrudan INSERT atar, trigger
50010/50020 hatasıyla geri aldırır. `sp_HizmetTasi` kapasiteyi hiç kontrol etmez, tamamen trigger'a güvenir.

**17. Triggerların çok satırlı işlemlerde doğru çalışıyor mu?**
Evet. Hiçbiri “tek satır geldi” varsaymıyor; `inserted`/`deleted` tablolarıyla küme olarak çalışıyorlar. Örnek veri yüklenirken
12 fatura ve 6 ödeme tek `INSERT` ile ekleniyor ve fatura durumları doğru çıkıyor.

**18. AFTER ile INSTEAD OF farkı? Hangisini nerede kullandın?**
AFTER trigger işlem yapıldıktan sonra çalışır; son durumu görüp gerekirse geri aldırır (kapasite ve ödeme kontrolü, loglar).
INSTEAD OF işlemin yerine çalışır; `trg_IslemLog_Koruma` UPDATE/DELETE'i hiç yaptırmadan reddeder.

**19. Bir trigger başka bir trigger'ı tetikliyor mu?**
Evet. `trg_Odeme_Kontrol` faturanın durumunu günceller, bu da `trg_Fatura_Log`'u çalıştırır (iç içe trigger). Panelde ödeme
alındığında iki ayrı log satırı görülür.

**20. Skaler fonksiyon ile tablo döndüren fonksiyon farkı?**
Skaler tek değer döndürür (`fn_FaturaKalanBorc`). Tablo döndüren, FROM içinde tablo gibi kullanılır (`fn_MusteriHizmetleri`). Inline
olduğu için sorgu iyileştirici onu view gibi açar. Skaler fonksiyonlar satır başına çalıştığı için büyük raporlarda yavaştır; bu
yüzden `vw_FaturaOzet` aynı hesabı fonksiyon çağırmadan `CROSS APPLY` ile küme olarak yapar.

**21. View'ların faydası ne? Performans kazandırır mı?**
Kendi başına kazandırmaz (indeksli view değiller). Faydası: karmaşık JOIN'i tek yerde tanımlamak, “gecikme günü” gibi hesapları
her sorguda yeniden yazmamak ve gerekirse yalnız view üzerinden yetki verebilmek.

**22. `sp_GecikmisHizmetleriAskiyaAl` içinde neden CURSOR var? Küme tabanlı yazılamaz mıydı?**
Tek `UPDATE` ile yazılabilirdi. Cursor seçildi çünkü her hizmet tek tek `sp_HizmetAskiyaAl`'dan geçiyor: kural tek yerde kalıyor,
her hizmet kendi transaction'ında işleniyor ve biri hata verirse diğerleri etkilenmiyor. Gece çalışan toplu iş gibi düşünülebilir.

## Güvenlik ve uygulama

**23. SQL injection'a karşı ne yaptın?**
Kullanıcı girdisi hiçbir yerde SQL metnine eklenmiyor; hepsi tipli parametre. Panelde serbest SQL alanı yok: tarayıcı yalnız eylem
kimliği gönderir, SQL metni sunucudaki sabit listeden (`server/eylemler.js`) gelir. Testte ad alanına `'); DROP TABLE dbo.Odeme;--`
yazılıyor; metin müşteri adı olarak kaydediliyor, tablo yerinde duruyor.

**24. Uygulama veritabanına hangi yetkiyle bağlanıyor?**
`vt2_app` girişi ve `rol_uygulama` rolüyle: şemada `SELECT`, `EXECUTE`, `VIEW DEFINITION`. Tablolarda INSERT/UPDATE/DELETE izni yok;
veri yalnız procedure'lar üzerinden değişir (sahiplik zinciri). Uygulama ele geçirilse bile saldırgan fatura tutarını doğrudan
değiştiremez. `sp_DemoSifirla` `EXECUTE AS OWNER` ile çalışır çünkü TRUNCATE ve kimlik sıfırlama normal yetkiyle yapılamaz.

**25. Panelde “önceki/sonraki hal” nasıl üretiliyor?**
Sunucu, eylemi çalıştırmadan önce ilgili tabloları okur, komutu çalıştırır, sonra tekrar okur. Tarayıcı iki listeyi birincil
anahtara göre karşılaştırıp yeni satırı, değişen hücreyi ve silinen satırı işaretler. Hata durumunda iki hal aynıdır; bu, ROLLBACK'in
çalıştığının görsel kanıtıdır.

**26. Ödeme neden fatura numarasıyla değil de bir kodla yapılıyor?**
Fatura numaraları sıralıdır (1, 2, 3…). Açık bir uçta numarayla işlem yapılsaydı herkes başkasının faturasını deneyebilirdi (IDOR).
`OdemeKodu` rastgele bir `UNIQUEIDENTIFIER`'dır ve yalnız siparişi verene döner.

**27. 15 gün kuralında “gecikme” tam olarak nasıl hesaplanıyor?**
`fn_GecikmeGunu`: son ödeme tarihi ile bugünün gün farkı. Ödenmiş, iptal ya da vadesi gelmemiş faturada 0. Hizmetin ödenmemiş
faturalarındaki en büyük gecikme 15 ve üzeriyse hizmet askıya alınabilir. Kısmi ödenmiş fatura da gecikmiş sayılır.

**28. Askıya alınan hizmet nasıl geri açılıyor?**
`sp_OdemeAl` ödeme sonrası bakar: hizmet askıdaysa ve 15 günü geçen ödenmemiş faturası kalmadıysa durumu yeniden “Aktif” yapar.
Kısmi ödeme yetmez (testte var).

**29. Örnek verideki tarihler neden sabit değil?**
Hepsi `GETDATE()`'e göre üretilir (“20 gün önce vadesi dolmuş fatura”). Sabit tarih yazılsaydı birkaç hafta sonra bütün faturalar
askı sınırını geçer, “5 gün gecikmiş, askıya alınamaz” senaryosu gösterilemezdi.

**30. Projeyi nasıl test ettin?**
`npm test` gerçek SQL Server üzerinde 59 test çalıştırır: her procedure'ün başarılı ve hatalı yolları, her trigger, her fonksiyon
ve view, yetki kontrolü, eşzamanlılık ve “bütün sunucular dolu” sınır durumu. `test/api-test.js` 57 HTTP testiyle web katmanını
dener. Sonuçlar `docs/test-sonuclari.md` dosyasında.

**31. Eksik bıraktığın ya da gerçek hayatta farklı yapacağın şeyler?**
Müşteri girişi ve e-posta doğrulaması yok; ödeme gerçek değil; KDV ve fatura numarası serisi yok; log tablosu büyüdükçe arşivleme
gerekir; fiyat indirim oranları fonksiyonun içinde sabit, gerçek sistemde ayrı bir tabloda tutulurdu.
