/* =====================================================================
   05_procedurelar.sql  —  Stored procedure'lar
   Ortak kalıp:
     SET XACT_ABORT ON  → hata olursa transaction kesin geri alınır
     BEGIN TRY / BEGIN TRANSACTION ... COMMIT / END TRY
     BEGIN CATCH: açık transaction varsa ROLLBACK, hatayı logla, THROW ile
                  aynı hatayı çağırana ilet
   Hata logu ROLLBACK'ten SONRA yazıldığı için geri alınan işlemin izi kalır.
   Hata numaraları: 501xx satın alma, 502xx ödeme, 503xx askı, 504xx yenileme/iptal/taşıma,
                    505xx destek; 5001x-5003x triggerlar.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* Yardımcı: CATCH bloğundan çağrılır, yakalanan hatayı log tablosuna yazar. */
CREATE OR ALTER PROCEDURE dbo.sp_HataLogla
    @Kaynak   VARCHAR(60),
    @TabloAdi VARCHAR(30),
    @KayitID  INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama)
    VALUES (@Kaynak, 'HATA', @TabloAdi, @KayitID,
            LEFT(CONCAT(N'İşlem geri alındı. Hata ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()), 400));
END;
GO

/* ---------------------------------------------------------------------
   1) sp_HizmetSatinAl
      Tek transaction içinde: müşteri yoksa oluştur → uygun sunucuyu seç →
      hizmeti aç → ilk faturayı kes. Herhangi biri başarısızsa hiçbiri kalmaz.
      @SunucuID verilmezse en çok boş yeri olan aktif sunucu seçilir.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_HizmetSatinAl
    @Ad       NVARCHAR(50),
    @Soyad    NVARCHAR(50),
    @Eposta   VARCHAR(120),
    @Telefon  VARCHAR(20) = NULL,
    @PaketID  INT,
    @AlanAdi  VARCHAR(100),
    @DonemAy  INT = 12,
    @SunucuID INT = NULL,
    @HizmetID INT = NULL OUTPUT,
    @FaturaID INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @MusteriID INT, @Tutar DECIMAL(10,2), @Bos INT, @Mesaj NVARCHAR(300),
            @Bugun DATE = CAST(GETDATE() AS DATE);

    BEGIN TRY
        -- Teknik alanlar küçük harfe çevrilir (Latin kuralıyla: "I" → "i", Türkçe "ı" değil)
        SET @AlanAdi = LOWER(LTRIM(RTRIM(@AlanAdi)) COLLATE Latin1_General_CI_AS);
        SET @Eposta  = LOWER(LTRIM(RTRIM(@Eposta))  COLLATE Latin1_General_CI_AS);
        SET @Ad      = LTRIM(RTRIM(@Ad));
        SET @Soyad   = LTRIM(RTRIM(@Soyad));

        IF @DonemAy NOT IN (1, 3, 6, 12, 24)
            THROW 50101, N'Geçersiz dönem. 1, 3, 6, 12 veya 24 ay seçilebilir.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Paket WHERE PaketID = @PaketID AND Aktif = 1)
            THROW 50102, N'Paket bulunamadı veya satışta değil.', 1;

        BEGIN TRANSACTION;

        IF EXISTS (SELECT 1 FROM dbo.Hizmet WITH (UPDLOCK, HOLDLOCK)
                   WHERE AlanAdi = @AlanAdi AND Durum <> N'İptal')
        BEGIN
            SET @Mesaj = CONCAT(N'Bu alan adı için zaten bir hizmet var: ', @AlanAdi);
            THROW 50103, @Mesaj, 1;
        END;

        -- Müşteri: e-posta kayıtlıysa o müşteri kullanılır, değilse yeni kayıt açılır
        SELECT @MusteriID = MusteriID
        FROM dbo.Musteri WITH (UPDLOCK, HOLDLOCK)
        WHERE Eposta = @Eposta;

        IF @MusteriID IS NULL
        BEGIN
            INSERT INTO dbo.Musteri (Ad, Soyad, Eposta, Telefon)
            VALUES (@Ad, @Soyad, @Eposta, NULLIF(LTRIM(RTRIM(@Telefon)), ''));
            SET @MusteriID = SCOPE_IDENTITY();

            INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama)
            VALUES ('sp_HizmetSatinAl', 'INSERT', 'Musteri', @MusteriID,
                    CONCAT(N'Yeni müşteri kaydı: ', @Ad, N' ', @Soyad));
        END;

        -- Sunucu seçimi. UPDLOCK+HOLDLOCK: aynı anda gelen iki sipariş son boş yeri birlikte kapamasın
        IF @SunucuID IS NULL
        BEGIN
            SELECT TOP (1) @SunucuID = s.SunucuID
            FROM dbo.Sunucu s WITH (UPDLOCK, HOLDLOCK)
            WHERE s.Durum = N'Aktif'
              AND dbo.fn_SunucuBosKapasite(s.SunucuID) > 0
            ORDER BY dbo.fn_SunucuBosKapasite(s.SunucuID) DESC, s.SunucuID;

            IF @SunucuID IS NULL
                THROW 50104, N'Hizmet açılamadı: tüm aktif sunucular dolu.', 1;
        END
        ELSE
        BEGIN
            SELECT @Bos = dbo.fn_SunucuBosKapasite(SunucuID)
            FROM dbo.Sunucu WITH (UPDLOCK, HOLDLOCK)
            WHERE SunucuID = @SunucuID;

            IF @Bos IS NULL
                THROW 50105, N'Sunucu bulunamadı.', 1;
            IF @Bos <= 0
            BEGIN
                SET @Mesaj = CONCAT(N'Seçilen sunucu dolu (boş yer: ', @Bos, N'). Hizmet açılamaz.');
                THROW 50106, @Mesaj, 1;
            END;
        END;

        INSERT INTO dbo.Hizmet (MusteriID, PaketID, SunucuID, AlanAdi, BaslangicTarihi, BitisTarihi, Durum)
        VALUES (@MusteriID, @PaketID, @SunucuID, @AlanAdi, @Bugun, DATEADD(MONTH, @DonemAy, @Bugun), N'Aktif');
        SET @HizmetID = SCOPE_IDENTITY();

        SET @Tutar = dbo.fn_DonemTutari(@PaketID, @DonemAy);

        INSERT INTO dbo.Fatura (HizmetID, FaturaTarihi, SonOdemeTarihi, Tutar, Aciklama)
        VALUES (@HizmetID, @Bugun, DATEADD(DAY, 7, @Bugun), @Tutar,
                CONCAT(@DonemAy, N' aylık hizmet bedeli - ', @AlanAdi));
        SET @FaturaID = SCOPE_IDENTITY();

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Hizmet açıldı, fatura kesildi',
               MusteriID = @MusteriID, HizmetID = @HizmetID, FaturaID = @FaturaID,
               h.AlanAdi, p.PaketAdi, s.SunucuAdi, s.Lokasyon, h.BitisTarihi,
               f.Tutar, f.SonOdemeTarihi, f.OdemeKodu
        FROM dbo.Hizmet h
        JOIN dbo.Paket  p ON p.PaketID  = h.PaketID
        JOIN dbo.Sunucu s ON s.SunucuID = h.SunucuID
        JOIN dbo.Fatura f ON f.FaturaID = @FaturaID
        WHERE h.HizmetID = @HizmetID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_HizmetSatinAl', 'Hizmet', NULL;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   2) sp_OdemeAl
      KURAL: Faturadan fazla ödeme alınmaz (kalan borç fonksiyonla hesaplanır).
      Parça parça ödeme yapılabilir. Borcu biten askıdaki hizmet yeniden açılır.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_OdemeAl
    @FaturaID INT,
    @Tutar    DECIMAL(10,2),
    @Yontem   NVARCHAR(20) = N'Kredi Kartı',
    @OdemeID  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Durum NVARCHAR(10), @HizmetID INT, @Kalan DECIMAL(10,2), @Mesaj NVARCHAR(300),
            @HizmetAcildi BIT = 0;

    BEGIN TRY
        IF @Tutar IS NULL OR @Tutar <= 0
            THROW 50201, N'Ödeme tutarı sıfırdan büyük olmalıdır.', 1;

        BEGIN TRANSACTION;

        -- Fatura satırı kilitlenir: aynı faturaya eşzamanlı iki ödeme toplamı aşamaz
        SELECT @Durum = Durum, @HizmetID = HizmetID
        FROM dbo.Fatura WITH (UPDLOCK, HOLDLOCK)
        WHERE FaturaID = @FaturaID;

        IF @Durum IS NULL
            THROW 50202, N'Fatura bulunamadı.', 1;
        IF @Durum = N'İptal'
            THROW 50203, N'İptal edilmiş faturaya ödeme alınamaz.', 1;
        IF @Durum = N'Ödendi'
            THROW 50204, N'Bu fatura zaten tamamen ödenmiş.', 1;

        SET @Kalan = dbo.fn_FaturaKalanBorc(@FaturaID);

        IF @Tutar > @Kalan
        BEGIN
            SET @Mesaj = CONCAT(N'Faturadan fazla ödeme alınamaz. Kalan borç ',
                                FORMAT(@Kalan, 'N2', 'tr-TR'), N' TL, gönderilen ',
                                FORMAT(@Tutar, 'N2', 'tr-TR'), N' TL.');
            THROW 50205, @Mesaj, 1;
        END;

        INSERT INTO dbo.Odeme (FaturaID, Tutar, Yontem)
        VALUES (@FaturaID, @Tutar, @Yontem);       -- trg_Odeme_Kontrol fatura durumunu günceller
        SET @OdemeID = SCOPE_IDENTITY();

        -- Hizmet askıdaysa ve 15 günü geçen borcu kalmadıysa yeniden aktif edilir
        IF EXISTS (SELECT 1 FROM dbo.Hizmet WHERE HizmetID = @HizmetID AND Durum = N'Askıda')
           AND NOT EXISTS (SELECT 1 FROM dbo.Fatura f
                           WHERE f.HizmetID = @HizmetID
                             AND f.Durum IN (N'Ödenmedi', N'Kısmi')
                             AND dbo.fn_GecikmeGunu(f.FaturaID) >= 15)
        BEGIN
            UPDATE dbo.Hizmet SET Durum = N'Aktif' WHERE HizmetID = @HizmetID;
            SET @HizmetAcildi = 1;
        END;

        COMMIT TRANSACTION;

        SELECT Sonuc = CASE WHEN @HizmetAcildi = 1 THEN N'Ödeme alındı, askıdaki hizmet yeniden açıldı'
                            ELSE N'Ödeme alındı' END,
               OdemeID = @OdemeID, f.FaturaID, f.Tutar AS FaturaTutari,
               Odenen = f.Tutar - dbo.fn_FaturaKalanBorc(f.FaturaID),
               KalanBorc = dbo.fn_FaturaKalanBorc(f.FaturaID),
               FaturaDurumu = f.Durum,
               HizmetDurumu = h.Durum
        FROM dbo.Fatura f
        JOIN dbo.Hizmet h ON h.HizmetID = f.HizmetID
        WHERE f.FaturaID = @FaturaID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_OdemeAl', 'Fatura', @FaturaID;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   3) sp_HizmetAskiyaAl
      KURAL: Hizmet ancak ödenmemiş bir faturası EN AZ 15 gün gecikmişse askıya alınabilir.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_HizmetAskiyaAl
    @HizmetID INT,
    @Sessiz   BIT = 0        -- 1: sonuç kümesi döndürme (toplu işten çağrılırken)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Durum NVARCHAR(10), @Gecikme INT, @Mesaj NVARCHAR(300);

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @Durum = Durum
        FROM dbo.Hizmet WITH (UPDLOCK, HOLDLOCK)
        WHERE HizmetID = @HizmetID;

        IF @Durum IS NULL
            THROW 50301, N'Hizmet bulunamadı.', 1;
        IF @Durum <> N'Aktif'
        BEGIN
            SET @Mesaj = CONCAT(N'Yalnız aktif hizmet askıya alınabilir. Hizmetin durumu: ', @Durum);
            THROW 50302, @Mesaj, 1;
        END;

        SELECT @Gecikme = ISNULL(MAX(dbo.fn_GecikmeGunu(f.FaturaID)), 0)
        FROM dbo.Fatura f
        WHERE f.HizmetID = @HizmetID AND f.Durum IN (N'Ödenmedi', N'Kısmi');

        IF @Gecikme < 15
        BEGIN
            SET @Mesaj = CONCAT(N'Hizmet askıya alınamaz: en uzun gecikme ', @Gecikme,
                                N' gün. Kural gereği en az 15 gün gecikmiş fatura olmalı.');
            THROW 50303, @Mesaj, 1;
        END;

        UPDATE dbo.Hizmet SET Durum = N'Askıda' WHERE HizmetID = @HizmetID;

        COMMIT TRANSACTION;

        IF @Sessiz = 0
            SELECT Sonuc = N'Hizmet askıya alındı', HizmetID, AlanAdi, Durum, GecikmeGunu = @Gecikme
            FROM dbo.Hizmet
            WHERE HizmetID = @HizmetID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_HizmetAskiyaAl', 'Hizmet', @HizmetID;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   4) sp_GecikmisHizmetleriAskiyaAl  (toplu iş; gece çalışan görev gibi düşünülebilir)
      CURSOR ile 15 günü geçen her hizmeti gezer, her biri için sp_HizmetAskiyaAl çağırır.
      Her hizmet kendi transaction'ında işlenir: biri hata verirse diğerleri etkilenmez.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_GecikmisHizmetleriAskiyaAl
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @HizmetID INT, @AlanAdi VARCHAR(100), @Gecikme INT;
    DECLARE @Rapor TABLE (HizmetID INT, AlanAdi VARCHAR(100), GecikmeGunu INT, Sonuc NVARCHAR(300));

    DECLARE crs CURSOR LOCAL FAST_FORWARD FOR
        SELECT g.HizmetID, g.AlanAdi, MAX(g.GecikmeGunu)
        FROM dbo.vw_GecikmisFaturalar g
        WHERE g.AskiyaAlinabilir = 1
        GROUP BY g.HizmetID, g.AlanAdi
        ORDER BY g.HizmetID;

    OPEN crs;
    FETCH NEXT FROM crs INTO @HizmetID, @AlanAdi, @Gecikme;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        BEGIN TRY
            EXEC dbo.sp_HizmetAskiyaAl @HizmetID = @HizmetID, @Sessiz = 1;
            INSERT INTO @Rapor VALUES (@HizmetID, @AlanAdi, @Gecikme, N'Askıya alındı');
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            INSERT INTO @Rapor VALUES (@HizmetID, @AlanAdi, @Gecikme, CONCAT(N'Atlandı: ', ERROR_MESSAGE()));
        END CATCH;

        FETCH NEXT FROM crs INTO @HizmetID, @AlanAdi, @Gecikme;
    END;

    CLOSE crs;
    DEALLOCATE crs;

    DECLARE @Adet INT = (SELECT COUNT(*) FROM @Rapor WHERE Sonuc = N'Askıya alındı');
    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, Aciklama)
    VALUES ('sp_GecikmisHizmetleriAskiyaAl', 'BILGI', 'Hizmet',
            CONCAT(N'Toplu askı taraması bitti: ', @Adet, N' hizmet askıya alındı.'));

    IF EXISTS (SELECT 1 FROM @Rapor)
        SELECT HizmetID, AlanAdi, GecikmeGunu, Sonuc FROM @Rapor ORDER BY HizmetID;
    ELSE
        SELECT Sonuc = N'Askıya alınacak hizmet yok (15 günü geçen ödenmemiş fatura bulunamadı).';
END;
GO

/* ---------------------------------------------------------------------
   5) sp_HizmetYenile — süreyi uzatır ve yeni dönem faturasını keser.
      Ödenmemiş faturası olan hizmet yenilenemez.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_HizmetYenile
    @HizmetID INT,
    @DonemAy  INT = 12,
    @FaturaID INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Durum NVARCHAR(10), @PaketID INT, @Bitis DATE, @AlanAdi VARCHAR(100),
            @Bugun DATE = CAST(GETDATE() AS DATE), @YeniBitis DATE;

    BEGIN TRY
        IF @DonemAy NOT IN (1, 3, 6, 12, 24)
            THROW 50401, N'Geçersiz dönem. 1, 3, 6, 12 veya 24 ay seçilebilir.', 1;

        BEGIN TRANSACTION;

        SELECT @Durum = Durum, @PaketID = PaketID, @Bitis = BitisTarihi, @AlanAdi = AlanAdi
        FROM dbo.Hizmet WITH (UPDLOCK, HOLDLOCK)
        WHERE HizmetID = @HizmetID;

        IF @Durum IS NULL
            THROW 50402, N'Hizmet bulunamadı.', 1;
        IF @Durum = N'İptal'
            THROW 50403, N'İptal edilmiş hizmet yenilenemez.', 1;
        IF EXISTS (SELECT 1 FROM dbo.Fatura WHERE HizmetID = @HizmetID AND Durum IN (N'Ödenmedi', N'Kısmi'))
            THROW 50404, N'Hizmetin ödenmemiş faturası var. Önce mevcut borç kapatılmalı.', 1;

        -- Süresi dolmamışsa mevcut bitişin üstüne, dolmuşsa bugünden itibaren eklenir
        SET @YeniBitis = DATEADD(MONTH, @DonemAy, CASE WHEN @Bitis > @Bugun THEN @Bitis ELSE @Bugun END);

        UPDATE dbo.Hizmet SET BitisTarihi = @YeniBitis WHERE HizmetID = @HizmetID;

        INSERT INTO dbo.Fatura (HizmetID, FaturaTarihi, SonOdemeTarihi, Tutar, Aciklama)
        VALUES (@HizmetID, @Bugun, DATEADD(DAY, 7, @Bugun), dbo.fn_DonemTutari(@PaketID, @DonemAy),
                CONCAT(@DonemAy, N' aylık yenileme - ', @AlanAdi));
        SET @FaturaID = SCOPE_IDENTITY();

        INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, EskiDeger, YeniDeger)
        VALUES ('sp_HizmetYenile', 'UPDATE', 'Hizmet', @HizmetID,
                CONCAT(N'Hizmet ', @DonemAy, N' ay uzatıldı: ', @AlanAdi),
                CONVERT(CHAR(10), @Bitis, 104), CONVERT(CHAR(10), @YeniBitis, 104));

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Hizmet yenilendi, fatura kesildi', h.HizmetID, h.AlanAdi,
               EskiBitis = @Bitis, YeniBitis = h.BitisTarihi, f.FaturaID, f.Tutar, f.SonOdemeTarihi
        FROM dbo.Hizmet h
        JOIN dbo.Fatura f ON f.FaturaID = @FaturaID
        WHERE h.HizmetID = @HizmetID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_HizmetYenile', 'Hizmet', @HizmetID;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   6) sp_HizmetIptal — hizmeti iptal eder (sunucudaki yeri boşalır),
      hiç ödeme alınmamış açık faturalarını da iptal eder.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_HizmetIptal
    @HizmetID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Durum NVARCHAR(10), @IptalFatura INT = 0;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @Durum = Durum
        FROM dbo.Hizmet WITH (UPDLOCK, HOLDLOCK)
        WHERE HizmetID = @HizmetID;

        IF @Durum IS NULL
            THROW 50411, N'Hizmet bulunamadı.', 1;
        IF @Durum = N'İptal'
            THROW 50412, N'Hizmet zaten iptal edilmiş.', 1;

        UPDATE dbo.Hizmet SET Durum = N'İptal' WHERE HizmetID = @HizmetID;

        UPDATE dbo.Fatura SET Durum = N'İptal'
        WHERE HizmetID = @HizmetID AND Durum = N'Ödenmedi';
        SET @IptalFatura = @@ROWCOUNT;

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Hizmet iptal edildi', h.HizmetID, h.AlanAdi, h.Durum,
               IptalEdilenFatura = @IptalFatura,
               SunucudaBosYer = dbo.fn_SunucuBosKapasite(h.SunucuID)
        FROM dbo.Hizmet h
        WHERE h.HizmetID = @HizmetID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_HizmetIptal', 'Hizmet', @HizmetID;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   7) sp_HizmetTasi — hizmeti başka sunucuya taşır.
      Kapasiteyi BİLEREK kendisi kontrol etmez: kuralı trg_Hizmet_KapasiteKontrol uygular.
      Hedef doluysa trigger hata fırlatır, CATCH bloğu işlemi geri alır.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_HizmetTasi
    @HizmetID       INT,
    @HedefSunucuID  INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Mevcut INT, @Durum NVARCHAR(10);

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @Mevcut = SunucuID, @Durum = Durum
        FROM dbo.Hizmet WITH (UPDLOCK, HOLDLOCK)
        WHERE HizmetID = @HizmetID;

        IF @Mevcut IS NULL
            THROW 50421, N'Hizmet bulunamadı.', 1;
        IF @Durum = N'İptal'
            THROW 50422, N'İptal edilmiş hizmet taşınamaz.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.Sunucu WHERE SunucuID = @HedefSunucuID)
            THROW 50423, N'Hedef sunucu bulunamadı.', 1;
        IF @Mevcut = @HedefSunucuID
            THROW 50424, N'Hizmet zaten bu sunucuda.', 1;

        UPDATE dbo.Hizmet SET SunucuID = @HedefSunucuID WHERE HizmetID = @HizmetID;

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Hizmet taşındı', h.HizmetID, h.AlanAdi, s.SunucuAdi AS YeniSunucu,
               HedefteKalanBosYer = dbo.fn_SunucuBosKapasite(s.SunucuID)
        FROM dbo.Hizmet h
        JOIN dbo.Sunucu s ON s.SunucuID = h.SunucuID
        WHERE h.HizmetID = @HizmetID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_HizmetTasi', 'Hizmet', @HizmetID;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   8) sp_DestekTalebiAc — hizmet seçildiyse o müşteriye ait olmalıdır.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_DestekTalebiAc
    @MusteriID INT,
    @HizmetID  INT = NULL,
    @Konu      NVARCHAR(120),
    @Mesaj     NVARCHAR(1000),
    @Oncelik   NVARCHAR(10) = N'Normal',
    @TalepID   INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF LEN(LTRIM(RTRIM(ISNULL(@Konu, N'')))) < 3 OR LEN(LTRIM(RTRIM(ISNULL(@Mesaj, N'')))) < 5
            THROW 50501, N'Konu en az 3, mesaj en az 5 karakter olmalıdır.', 1;

        BEGIN TRANSACTION;

        IF NOT EXISTS (SELECT 1 FROM dbo.Musteri WHERE MusteriID = @MusteriID AND Aktif = 1)
            THROW 50502, N'Müşteri bulunamadı.', 1;

        IF @HizmetID IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM dbo.Hizmet WHERE HizmetID = @HizmetID AND MusteriID = @MusteriID)
            THROW 50503, N'Seçilen hizmet bu müşteriye ait değil.', 1;

        INSERT INTO dbo.DestekTalebi (MusteriID, HizmetID, Konu, Mesaj, Oncelik)
        VALUES (@MusteriID, @HizmetID, LTRIM(RTRIM(@Konu)), LTRIM(RTRIM(@Mesaj)), @Oncelik);
        SET @TalepID = SCOPE_IDENTITY();

        INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, YeniDeger)
        VALUES ('sp_DestekTalebiAc', 'INSERT', 'DestekTalebi', @TalepID,
                CONCAT(N'Destek talebi açıldı: ', LTRIM(RTRIM(@Konu))), N'Açık');

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Destek talebi açıldı', TalepID, MusteriID, HizmetID, Konu, Oncelik, Durum, OlusturmaTarihi
        FROM dbo.DestekTalebi
        WHERE TalepID = @TalepID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_DestekTalebiAc', 'DestekTalebi', NULL;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   9) sp_DestekTalebiYanitla — yanıt yazar, istenirse talebi kapatır.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_DestekTalebiYanitla
    @TalepID INT,
    @Yanit   NVARCHAR(1000),
    @Kapat   BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Durum NVARCHAR(12), @YeniDurum NVARCHAR(12);

    BEGIN TRY
        IF LEN(LTRIM(RTRIM(ISNULL(@Yanit, N'')))) < 3
            THROW 50511, N'Yanıt metni en az 3 karakter olmalıdır.', 1;

        BEGIN TRANSACTION;

        SELECT @Durum = Durum
        FROM dbo.DestekTalebi WITH (UPDLOCK, HOLDLOCK)
        WHERE TalepID = @TalepID;

        IF @Durum IS NULL
            THROW 50512, N'Destek talebi bulunamadı.', 1;
        IF @Durum = N'Kapalı'
            THROW 50513, N'Kapalı talebe yanıt yazılamaz.', 1;

        SET @YeniDurum = CASE WHEN @Kapat = 1 THEN N'Kapalı' ELSE N'Yanıtlandı' END;

        UPDATE dbo.DestekTalebi
        SET Yanit = LTRIM(RTRIM(@Yanit)),
            Durum = @YeniDurum,
            KapanisTarihi = CASE WHEN @Kapat = 1 THEN SYSDATETIME() ELSE NULL END
        WHERE TalepID = @TalepID;

        INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, EskiDeger, YeniDeger)
        VALUES ('sp_DestekTalebiYanitla', 'UPDATE', 'DestekTalebi', @TalepID,
                N'Destek talebi yanıtlandı', @Durum, @YeniDurum);

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Talep güncellendi', TalepID, Konu, Durum, Yanit, KapanisTarihi
        FROM dbo.DestekTalebi
        WHERE TalepID = @TalepID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_DestekTalebiYanitla', 'DestekTalebi', @TalepID;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   TRIGGER TEST PROCEDURE'LARI
   Normal procedure'lar kuralı önce kendileri kontrol ettiği için triggerlara
   sıra gelmez. Bu üç procedure kontrolü BİLEREK atlar ve tabloya doğrudan
   yazar; böylece kuralı triggerın tek başına koruduğu gösterilir.
   (Uygulama kullanıcısının tablolara doğrudan yazma izni yoktur; test bu yüzden
    procedure üzerinden yapılır.)
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.sp_Test_KontrolsuzHizmetEkle
    @SunucuID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @AlanAdi VARCHAR(100) =
        CONCAT('trigger-test-', LOWER(LEFT(REPLACE(CONVERT(VARCHAR(36), NEWID()), '-', ''), 6)), '.example');

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Kapasite kontrolü YOK: doğrudan INSERT
        INSERT INTO dbo.Hizmet (MusteriID, PaketID, SunucuID, AlanAdi, BitisTarihi)
        SELECT TOP (1) m.MusteriID, p.PaketID, @SunucuID, @AlanAdi, DATEADD(MONTH, 1, CAST(GETDATE() AS DATE))
        FROM dbo.Musteri m CROSS JOIN dbo.Paket p
        ORDER BY m.MusteriID, p.PaketID;

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Trigger izin verdi: sunucuda yer vardı, hizmet eklendi',
               HizmetID, AlanAdi, SunucuID, Durum
        FROM dbo.Hizmet WHERE AlanAdi = @AlanAdi;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_Test_KontrolsuzHizmetEkle', 'Hizmet', NULL;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Test_KontrolsuzOdemeEkle
    @FaturaID INT,
    @Tutar    DECIMAL(10,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Kalan borç kontrolü YOK: doğrudan INSERT
        INSERT INTO dbo.Odeme (FaturaID, Tutar, Yontem)
        VALUES (@FaturaID, @Tutar, N'Havale/EFT');

        COMMIT TRANSACTION;

        SELECT Sonuc = N'Trigger izin verdi: toplam ödeme fatura tutarını aşmadı',
               FaturaID, Tutar, Durum, KalanBorc = dbo.fn_FaturaKalanBorc(FaturaID)
        FROM dbo.Fatura WHERE FaturaID = @FaturaID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_Test_KontrolsuzOdemeEkle', 'Odeme', @FaturaID;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Test_LogSilmeyiDene
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;
        DELETE FROM dbo.IslemLog WHERE LogID = (SELECT MIN(LogID) FROM dbo.IslemLog);
        COMMIT TRANSACTION;
        SELECT Sonuc = N'Silinecek log satırı yoktu';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        EXEC dbo.sp_HataLogla 'sp_Test_LogSilmeyiDene', 'IslemLog', NULL;
        THROW;
    END CATCH
END;
GO
