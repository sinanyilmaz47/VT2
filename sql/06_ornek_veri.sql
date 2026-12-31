/* =====================================================================
   06_ornek_veri.sql  —  Örnek veri ve demo sıfırlama
   Tarihler BUGÜNE göre üretilir: "20 gün gecikmiş fatura" senaryosu
   kurulum hangi gün yapılırsa yapılsın aynı kalır.
   Alan adları .example, e-postalar example.com (gerçek kişi/kurum değildir).
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* EXECUTE AS OWNER: uygulama kullanıcısının tablolara yazma / TRUNCATE izni yoktur;
   bu procedure yalnız kendi içindeki sabit komutları sahibin yetkisiyle çalıştırır. */
CREATE OR ALTER PROCEDURE dbo.sp_DemoSifirla
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @B DATE = CAST(GETDATE() AS DATE);

    BEGIN TRY
        BEGIN TRANSACTION;

        /* ---- 1) Temizlik (çocuk tablodan ebeveyne) ---- */
        DELETE FROM dbo.DestekTalebi;
        DELETE FROM dbo.Odeme;
        DELETE FROM dbo.Fatura;
        DELETE FROM dbo.Hizmet;
        DELETE FROM dbo.Musteri;
        DELETE FROM dbo.Sunucu;
        DELETE FROM dbo.Paket;
        TRUNCATE TABLE dbo.IslemLog;

        -- Kimlik sayaçları 1'den başlasın (hiç satır görmemiş tabloda RESEED 0 → ilk değer 0 olur, o yüzden kontrol)
        DECLARE @t SYSNAME, @sql NVARCHAR(200);
        DECLARE c CURSOR LOCAL FAST_FORWARD FOR
            SELECT OBJECT_NAME(object_id) FROM sys.identity_columns
            WHERE OBJECT_SCHEMA_NAME(object_id) = 'dbo' AND last_value IS NOT NULL
              AND OBJECT_NAME(object_id) <> 'IslemLog';
        OPEN c; FETCH NEXT FROM c INTO @t;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @sql = N'DBCC CHECKIDENT (''dbo.' + @t + N''', RESEED, 0) WITH NO_INFOMSGS;';
            EXEC (@sql);
            FETCH NEXT FROM c INTO @t;
        END;
        CLOSE c; DEALLOCATE c;

        /* ---- 2) Paketler ---- */
        INSERT INTO dbo.Paket (PaketAdi, Kategori, DiskGB, TrafikGB, SiteSayisi, EpostaSayisi, AylikFiyat, OneCikan, Aktif) VALUES
        (N'Başlangıç',      N'Web Hosting',   5,   50,  1,   5,  39.90, 0, 1),
        (N'Standart',       N'Web Hosting',  20,  200,  5,  25,  79.90, 1, 1),
        (N'Profesyonel',    N'Web Hosting',  50, NULL, 20, 100, 149.90, 0, 1),
        (N'WP Başlangıç',   N'WordPress',    10,  100,  1,  10,  59.90, 0, 1),
        (N'WP Pro',         N'WordPress',    40, NULL, 10,  50, 129.90, 1, 1),
        (N'Kurumsal Bulut', N'Kurumsal',    100, NULL, 50, 250, 349.90, 0, 1),
        (N'Ekonomik (eski)',N'Web Hosting',   2,   20,  1,   2,  19.90, 0, 0);   -- satıştan kalktı

        /* ---- 3) Sunucular (IP'ler dokümantasyon için ayrılmış bloklardan) ---- */
        INSERT INTO dbo.Sunucu (SunucuAdi, IPAdresi, Lokasyon, Kapasite, Durum) VALUES
        ('ist-web-01', '192.0.2.11',    N'İstanbul',  20, N'Aktif'),
        ('ank-web-01', '192.0.2.21',    N'Ankara',    12, N'Aktif'),
        ('izm-web-01', '192.0.2.31',    N'İzmir',      3, N'Aktif'),     -- bilerek DOLU (3/3)
        ('fra-web-01', '198.51.100.41', N'Frankfurt', 15, N'Bakımda');

        /* ---- 4) Müşteriler ---- */
        INSERT INTO dbo.Musteri (Ad, Soyad, Eposta, Telefon, Sehir, KayitTarihi) VALUES
        (N'Zeynep',  N'Aksoy',   'zeynep.aksoy@example.com',   '0555 000 01 01', N'İstanbul', DATEADD(DAY, -400, @B)),
        (N'Mert',    N'Çelik',   'mert.celik@example.com',     '0555 000 01 02', N'Ankara',   DATEADD(DAY, -320, @B)),
        (N'Elif',    N'Şahin',   'elif.sahin@example.com',     '0555 000 01 03', N'İzmir',    DATEADD(DAY, -250, @B)),
        (N'Burak',   N'Öztürk',  'burak.ozturk@example.com',   '0555 000 01 04', N'Bursa',    DATEADD(DAY, -200, @B)),
        (N'Ayşe',    N'Güneş',   'ayse.gunes@example.com',     '0555 000 01 05', N'Niğde',    DATEADD(DAY, -150, @B)),
        (N'Can',     N'Yıldırım','can.yildirim@example.com',   '0555 000 01 06', N'Antalya',  DATEADD(DAY, -120, @B)),
        (N'Deniz',   N'Kaplan',  'deniz.kaplan@example.com',   '0555 000 01 07', N'Konya',    DATEADD(DAY,  -80, @B)),
        (N'İpek',    N'Doğan',   'ipek.dogan@example.com',     '0555 000 01 08', N'Adana',    DATEADD(DAY,  -45, @B));

        /* ---- 5) Hizmetler ----
           1-3: izm-web-01 (dolu)   4-9: ist-web-01   10-12: ank-web-01 */
        INSERT INTO dbo.Hizmet (MusteriID, PaketID, SunucuID, AlanAdi, BaslangicTarihi, BitisTarihi, Durum) VALUES
        (1, 2, 3, 'aksoymimarlik.example',  DATEADD(DAY, -300, @B), DATEADD(DAY,   65, @B), N'Aktif'),
        (2, 1, 3, 'celikoto.example',       DATEADD(DAY, -200, @B), DATEADD(DAY,  165, @B), N'Aktif'),
        (3, 4, 3, 'elifinmutfagi.example',  DATEADD(DAY,  -10, @B), DATEADD(DAY,  355, @B), N'Aktif'),
        (4, 3, 1, 'ozturkyazilim.example',  DATEADD(DAY,  -27, @B), DATEADD(DAY,  338, @B), N'Aktif'),
        (5, 2, 1, 'gunesanaokulu.example',  DATEADD(DAY,  -23, @B), DATEADD(DAY,  160, @B), N'Aktif'),
        (6, 5, 1, 'yildirimtur.example',    DATEADD(DAY,  -12, @B), DATEADD(DAY,  353, @B), N'Aktif'),
        (1, 6, 1, 'aksoyholding.example',   DATEADD(DAY, -180, @B), DATEADD(DAY,  185, @B), N'Aktif'),
        (7, 1, 1, 'kaplanemlak.example',    DATEADD(DAY,   -1, @B), DATEADD(DAY,   29, @B), N'Aktif'),
        (8, 2, 1, 'ipekbutik.example',      DATEADD(DAY,  -44, @B), DATEADD(DAY,  321, @B), N'Askıda'),
        (2, 3, 2, 'celikfilo.example',      DATEADD(DAY,  -90, @B), DATEADD(DAY,  275, @B), N'Aktif'),
        (3, 2, 2, 'sahinhukuk.example',     DATEADD(DAY,  -25, @B), DATEADD(DAY,  340, @B), N'Aktif'),
        (4, 1, 2, 'eskiproje.example',      DATEADD(DAY, -150, @B), DATEADD(DAY,  -60, @B), N'İptal');

        /* ---- 6) Faturalar (tutar fiyat fonksiyonundan) ----
           #4 20 gün, #5 16 gün, #11 18 gün gecikmiş → askıya alınabilir
           #6 5 gün gecikmiş → askıya ALINAMAZ      #9 30 gün gecikmiş, hizmeti zaten askıda */
        INSERT INTO dbo.Fatura (HizmetID, FaturaTarihi, SonOdemeTarihi, Tutar, Durum, Aciklama)
        SELECT v.HizmetID, DATEADD(DAY, v.Kesim, @B), DATEADD(DAY, v.Vade, @B),
               dbo.fn_DonemTutari(h.PaketID, v.Ay), v.Durum,
               CONCAT(v.Ay, N' aylık hizmet bedeli - ', h.AlanAdi)
        FROM (VALUES
            ( 1,  1, -300, -293, 12, N'Ödenmedi'),
            ( 2,  2, -200, -193, 12, N'Ödenmedi'),
            ( 3,  3,  -10,    5, 12, N'Ödenmedi'),
            ( 4,  4,  -27,  -20, 12, N'Ödenmedi'),
            ( 5,  5,  -23,  -16,  6, N'Ödenmedi'),
            ( 6,  6,  -12,   -5, 12, N'Ödenmedi'),
            ( 7,  7, -180, -173, 12, N'Ödenmedi'),
            ( 8,  8,   -1,    6,  1, N'Ödenmedi'),
            ( 9,  9,  -44,  -30, 12, N'Ödenmedi'),
            (10, 10,  -90,  -83, 12, N'Ödenmedi'),
            (11, 11,  -25,  -18, 12, N'Ödenmedi'),
            (12, 12, -150, -143,  3, N'İptal')
        ) v (Sira, HizmetID, Kesim, Vade, Ay, Durum)
        JOIN dbo.Hizmet h ON h.HizmetID = v.HizmetID
        ORDER BY v.Sira;

        /* ---- 7) Ödemeler (fatura durumunu trg_Odeme_Kontrol belirler) ---- */
        INSERT INTO dbo.Odeme (FaturaID, OdemeTarihi, Tutar, Yontem)
        SELECT v.FaturaID, DATEADD(DAY, v.Gun, CAST(@B AS DATETIME2(0))),
               CASE WHEN v.Tutar IS NULL THEN f.Tutar ELSE v.Tutar END, v.Yontem
        FROM (VALUES
            ( 1, -298, NULL,   N'Kredi Kartı'),
            ( 2, -195, NULL,   N'Havale/EFT'),
            ( 3,   -9, 300.00, N'Kredi Kartı'),     -- kısmi, vadesi gelmedi
            ( 7, -178, 2000.00,N'Havale/EFT'),
            (10,  -88, NULL,   N'Kredi Kartı'),
            (11,  -24, 400.00, N'Bakiye')           -- kısmi ve 18 gün gecikmiş
        ) v (FaturaID, Gun, Tutar, Yontem)
        JOIN dbo.Fatura f ON f.FaturaID = v.FaturaID;

        -- #7 faturasının kalanı ikinci parçayla kapanır
        INSERT INTO dbo.Odeme (FaturaID, OdemeTarihi, Tutar, Yontem)
        SELECT 7, DATEADD(DAY, -175, CAST(@B AS DATETIME2(0))), dbo.fn_FaturaKalanBorc(7), N'Havale/EFT';

        /* ---- 8) Destek talepleri ---- */
        INSERT INTO dbo.DestekTalebi (MusteriID, HizmetID, Konu, Mesaj, Oncelik, Durum, Yanit, OlusturmaTarihi, KapanisTarihi) VALUES
        (1, 1,    N'SSL sertifikası yenilenmedi', N'Sitemde sertifika uyarısı çıkıyor, kontrol eder misiniz?', N'Yüksek', N'Kapalı',
                  N'Sertifika yenilendi, tarayıcı önbelleğini temizleyip tekrar deneyebilirsiniz.',
                  DATEADD(DAY, -20, CAST(@B AS DATETIME2(0))), DATEADD(DAY, -19, CAST(@B AS DATETIME2(0)))),
        (4, 4,    N'E-posta kotası',              N'Kurumsal e-posta kotamı nasıl artırabilirim?',              N'Normal', N'Yanıtlandı',
                  N'Panelden E-posta > Kota bölümünden hesap bazında artırabilirsiniz.',
                  DATEADD(DAY,  -3, CAST(@B AS DATETIME2(0))), NULL),
        (8, 9,    N'Sitem açılmıyor',             N'Sitem "hesap askıya alındı" diyor, ne yapmam gerekiyor?',   N'Yüksek', N'Açık', NULL,
                  DATEADD(DAY,  -1, CAST(@B AS DATETIME2(0))), NULL),
        (6, NULL, N'Fatura bilgisi değişikliği',  N'Faturalarımı şirket adına kestirmek istiyorum.',            N'Düşük',  N'Açık', NULL,
                  DATEADD(HOUR, -5, CAST(SYSDATETIME() AS DATETIME2(0))), NULL);

        /* ---- 9) Yükleme sırasında oluşan trigger logları temizlenir, tek başlangıç satırı yazılır ---- */
        TRUNCATE TABLE dbo.IslemLog;
        INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, Aciklama)
        VALUES ('sp_DemoSifirla', 'BILGI', 'IslemLog', N'Örnek veri yüklendi, demo başlangıç durumuna getirildi.');

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Demo verisi başlangıç durumuna getirildi',
               Musteri = (SELECT COUNT(*) FROM dbo.Musteri), Paket  = (SELECT COUNT(*) FROM dbo.Paket),
               Sunucu  = (SELECT COUNT(*) FROM dbo.Sunucu),  Hizmet = (SELECT COUNT(*) FROM dbo.Hizmet),
               Fatura  = (SELECT COUNT(*) FROM dbo.Fatura),  Odeme  = (SELECT COUNT(*) FROM dbo.Odeme),
               DestekTalebi = (SELECT COUNT(*) FROM dbo.DestekTalebi);
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

EXEC dbo.sp_DemoSifirla;
GO
