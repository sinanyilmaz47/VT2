/* =====================================================================
   tum_kurulum.sql — Hosting Firması Otomasyonu, tek dosyada kurulum
   (scripts/birlestir.js tarafından sql/01..07 dosyalarından üretilir; elle düzenlemeyin)

   SSMS:    dosyayı açıp F5 (Execute)
   sqlcmd:  sqlcmd -S localhost -U sa -P "parola" -C -I -i sql/tum_kurulum.sql
            (-I şart: filtreli indeksler QUOTED_IDENTIFIER ON ister)

   DİKKAT: HostingDB veritabanı varsa SİLER ve baştan kurar.
   Web uygulaması için ayrıca "vt2_app" girişi gerekir; onu kur.sh / kur.bat oluşturur.
   ===================================================================== */
USE master;
GO
IF DB_ID(N'HostingDB') IS NOT NULL
BEGIN
    ALTER DATABASE HostingDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE HostingDB;
END;
GO
CREATE DATABASE HostingDB COLLATE Turkish_CI_AS;
GO
USE HostingDB;
GO


/* ############################ 01_tablolar.sql ############################ */
/* =====================================================================
   01_tablolar.sql  —  Tablolar, kısıtlar ve indeksler
   Hosting Firması Otomasyonu  |  Veri Tabanı Programlama 2
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------- Müşteri ---------- */
CREATE TABLE dbo.Musteri (
    MusteriID    INT IDENTITY(1,1) NOT NULL,
    Ad           NVARCHAR(50)  NOT NULL,
    Soyad        NVARCHAR(50)  NOT NULL,
    -- E-posta teknik bir alan: Türkçe harf kuralı (I/ı) karışmasın diye Latin harmanlama
    Eposta       VARCHAR(120) COLLATE Latin1_General_CI_AS NOT NULL,
    Telefon      VARCHAR(20)   NULL,
    Sehir        NVARCHAR(40)  NULL,
    KayitTarihi  DATETIME2(0)  NOT NULL CONSTRAINT DF_Musteri_Kayit DEFAULT (SYSDATETIME()),
    Aktif        BIT           NOT NULL CONSTRAINT DF_Musteri_Aktif DEFAULT (1),
    CONSTRAINT PK_Musteri PRIMARY KEY CLUSTERED (MusteriID),
    CONSTRAINT UQ_Musteri_Eposta UNIQUE (Eposta),
    CONSTRAINT CK_Musteri_Eposta CHECK (Eposta LIKE '_%@_%._%' AND Eposta NOT LIKE '% %'),
    CONSTRAINT CK_Musteri_Ad CHECK (LEN(Ad) >= 2 AND LEN(Soyad) >= 2)
);
GO

/* ---------- Paket ---------- */
CREATE TABLE dbo.Paket (
    PaketID      INT IDENTITY(1,1) NOT NULL,
    PaketAdi     NVARCHAR(60)  NOT NULL,
    Kategori     NVARCHAR(30)  NOT NULL,
    DiskGB       INT           NOT NULL,
    TrafikGB     INT           NULL,          -- NULL = sınırsız
    SiteSayisi   INT           NOT NULL,
    EpostaSayisi INT           NOT NULL,
    AylikFiyat   DECIMAL(10,2) NOT NULL,
    OneCikan     BIT           NOT NULL CONSTRAINT DF_Paket_OneCikan DEFAULT (0),
    Aktif        BIT           NOT NULL CONSTRAINT DF_Paket_Aktif DEFAULT (1),
    CONSTRAINT PK_Paket PRIMARY KEY CLUSTERED (PaketID),
    CONSTRAINT UQ_Paket_Adi UNIQUE (PaketAdi),
    CONSTRAINT CK_Paket_Kategori CHECK (Kategori IN (N'Web Hosting', N'WordPress', N'Kurumsal')),
    CONSTRAINT CK_Paket_Fiyat CHECK (AylikFiyat > 0),
    CONSTRAINT CK_Paket_Kaynak CHECK (DiskGB > 0 AND SiteSayisi > 0 AND EpostaSayisi >= 0
                                      AND (TrafikGB IS NULL OR TrafikGB > 0))
);
GO

/* ---------- Sunucu ---------- */
CREATE TABLE dbo.Sunucu (
    SunucuID   INT IDENTITY(1,1) NOT NULL,
    SunucuAdi  VARCHAR(40)  NOT NULL,
    IPAdresi   VARCHAR(15)  NOT NULL,
    Lokasyon   NVARCHAR(40) NOT NULL,
    Kapasite   INT          NOT NULL,          -- barındırabileceği en fazla hizmet sayısı
    Durum      NVARCHAR(10) NOT NULL CONSTRAINT DF_Sunucu_Durum DEFAULT (N'Aktif'),
    CONSTRAINT PK_Sunucu PRIMARY KEY CLUSTERED (SunucuID),
    CONSTRAINT UQ_Sunucu_Adi UNIQUE (SunucuAdi),
    CONSTRAINT UQ_Sunucu_IP  UNIQUE (IPAdresi),
    CONSTRAINT CK_Sunucu_Kapasite CHECK (Kapasite > 0),
    CONSTRAINT CK_Sunucu_Durum CHECK (Durum IN (N'Aktif', N'Bakımda'))
);
GO

/* ---------- Hizmet (müşterinin satın aldığı paket, bir sunucuda barınır) ---------- */
CREATE TABLE dbo.Hizmet (
    HizmetID         INT IDENTITY(1,1) NOT NULL,
    MusteriID        INT NOT NULL,
    PaketID          INT NOT NULL,
    SunucuID         INT NOT NULL,
    AlanAdi          VARCHAR(100) COLLATE Latin1_General_CI_AS NOT NULL,
    BaslangicTarihi  DATE NOT NULL CONSTRAINT DF_Hizmet_Baslangic DEFAULT (CAST(GETDATE() AS DATE)),
    BitisTarihi      DATE NOT NULL,
    Durum            NVARCHAR(10) NOT NULL CONSTRAINT DF_Hizmet_Durum DEFAULT (N'Aktif'),
    CONSTRAINT PK_Hizmet PRIMARY KEY CLUSTERED (HizmetID),
    CONSTRAINT FK_Hizmet_Musteri FOREIGN KEY (MusteriID) REFERENCES dbo.Musteri (MusteriID),
    CONSTRAINT FK_Hizmet_Paket   FOREIGN KEY (PaketID)   REFERENCES dbo.Paket (PaketID),
    CONSTRAINT FK_Hizmet_Sunucu  FOREIGN KEY (SunucuID)  REFERENCES dbo.Sunucu (SunucuID),
    CONSTRAINT CK_Hizmet_Durum CHECK (Durum IN (N'Aktif', N'Askıda', N'İptal')),
    CONSTRAINT CK_Hizmet_Tarih CHECK (BitisTarihi > BaslangicTarihi),
    -- yalnız küçük harf, rakam, nokta ve tire; en az bir nokta (ikili harmanlama: büyük harf reddedilir)
    CONSTRAINT CK_Hizmet_AlanAdi CHECK (AlanAdi COLLATE Latin1_General_BIN NOT LIKE '%[^a-z0-9.-]%'
                                        AND AlanAdi LIKE '_%._%' AND LEN(AlanAdi) >= 4)
);
GO

/* ---------- Fatura ---------- */
CREATE TABLE dbo.Fatura (
    FaturaID        INT IDENTITY(1,1) NOT NULL,
    HizmetID        INT NOT NULL,
    FaturaTarihi    DATE NOT NULL CONSTRAINT DF_Fatura_Tarih DEFAULT (CAST(GETDATE() AS DATE)),
    SonOdemeTarihi  DATE NOT NULL,
    Tutar           DECIMAL(10,2) NOT NULL,
    Durum           NVARCHAR(10) NOT NULL CONSTRAINT DF_Fatura_Durum DEFAULT (N'Ödenmedi'),
    Aciklama        NVARCHAR(200) NULL,
    -- İnternetten ödeme yapılırken tahmin edilemeyen anahtar (sıralı FaturaID dışarı verilmez)
    OdemeKodu       UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_Fatura_OdemeKodu DEFAULT (NEWID()),
    CONSTRAINT PK_Fatura PRIMARY KEY CLUSTERED (FaturaID),
    CONSTRAINT FK_Fatura_Hizmet FOREIGN KEY (HizmetID) REFERENCES dbo.Hizmet (HizmetID),
    CONSTRAINT UQ_Fatura_OdemeKodu UNIQUE (OdemeKodu),
    CONSTRAINT CK_Fatura_Tutar CHECK (Tutar > 0),
    CONSTRAINT CK_Fatura_Tarih CHECK (SonOdemeTarihi >= FaturaTarihi),
    CONSTRAINT CK_Fatura_Durum CHECK (Durum IN (N'Ödenmedi', N'Kısmi', N'Ödendi', N'İptal'))
);
GO

/* ---------- Ödeme (bir faturaya birden çok parça ödeme yapılabilir) ---------- */
CREATE TABLE dbo.Odeme (
    OdemeID      INT IDENTITY(1,1) NOT NULL,
    FaturaID     INT NOT NULL,
    OdemeTarihi  DATETIME2(0) NOT NULL CONSTRAINT DF_Odeme_Tarih DEFAULT (SYSDATETIME()),
    Tutar        DECIMAL(10,2) NOT NULL,
    Yontem       NVARCHAR(20) NOT NULL,
    CONSTRAINT PK_Odeme PRIMARY KEY CLUSTERED (OdemeID),
    CONSTRAINT FK_Odeme_Fatura FOREIGN KEY (FaturaID) REFERENCES dbo.Fatura (FaturaID),
    CONSTRAINT CK_Odeme_Tutar CHECK (Tutar > 0),
    CONSTRAINT CK_Odeme_Yontem CHECK (Yontem IN (N'Kredi Kartı', N'Havale/EFT', N'Bakiye'))
);
GO

/* ---------- Destek talebi ---------- */
CREATE TABLE dbo.DestekTalebi (
    TalepID          INT IDENTITY(1,1) NOT NULL,
    MusteriID        INT NOT NULL,
    HizmetID         INT NULL,                 -- genel sorularda boş kalabilir
    Konu             NVARCHAR(120) NOT NULL,
    Mesaj            NVARCHAR(1000) NOT NULL,
    Oncelik          NVARCHAR(10) NOT NULL CONSTRAINT DF_Destek_Oncelik DEFAULT (N'Normal'),
    Durum            NVARCHAR(12) NOT NULL CONSTRAINT DF_Destek_Durum DEFAULT (N'Açık'),
    Yanit            NVARCHAR(1000) NULL,
    OlusturmaTarihi  DATETIME2(0) NOT NULL CONSTRAINT DF_Destek_Olusturma DEFAULT (SYSDATETIME()),
    KapanisTarihi    DATETIME2(0) NULL,
    CONSTRAINT PK_DestekTalebi PRIMARY KEY CLUSTERED (TalepID),
    CONSTRAINT FK_Destek_Musteri FOREIGN KEY (MusteriID) REFERENCES dbo.Musteri (MusteriID),
    CONSTRAINT FK_Destek_Hizmet  FOREIGN KEY (HizmetID)  REFERENCES dbo.Hizmet (HizmetID),
    CONSTRAINT CK_Destek_Oncelik CHECK (Oncelik IN (N'Düşük', N'Normal', N'Yüksek')),
    CONSTRAINT CK_Destek_Durum CHECK (Durum IN (N'Açık', N'Yanıtlandı', N'Kapalı')),
    CONSTRAINT CK_Destek_Kapanis CHECK ((Durum = N'Kapalı' AND KapanisTarihi IS NOT NULL)
                                     OR (Durum <> N'Kapalı' AND KapanisTarihi IS NULL))
);
GO

/* ---------- İşlem logu (yalnız eklenir; trigger ile korunur) ---------- */
CREATE TABLE dbo.IslemLog (
    LogID      INT IDENTITY(1,1) NOT NULL,
    Tarih      DATETIME2(0) NOT NULL CONSTRAINT DF_Log_Tarih DEFAULT (SYSDATETIME()),
    Kaynak     VARCHAR(60)  NOT NULL,          -- kaydı yazan trigger / procedure
    IslemTuru  VARCHAR(10)  NOT NULL,
    TabloAdi   VARCHAR(30)  NOT NULL,
    KayitID    INT          NULL,
    Aciklama   NVARCHAR(400) NOT NULL,
    EskiDeger  NVARCHAR(100) NULL,
    YeniDeger  NVARCHAR(100) NULL,
    Kullanici  SYSNAME NOT NULL CONSTRAINT DF_Log_Kullanici DEFAULT (ORIGINAL_LOGIN()),
    CONSTRAINT PK_IslemLog PRIMARY KEY CLUSTERED (LogID),
    CONSTRAINT CK_Log_Tur CHECK (IslemTuru IN ('INSERT', 'UPDATE', 'DELETE', 'HATA', 'BILGI'))
);
GO

/* =====================================================================
   İndeksler
   - Yabancı anahtar kolonları (JOIN ve ON DELETE kontrolleri için)
   - İş kurallarının sık sorduğu sorular (kapasite sayımı, gecikmiş fatura, ödeme toplamı)
   ===================================================================== */
-- Kapasite sayımı: "bu sunucuda iptal olmayan kaç hizmet var?"
CREATE NONCLUSTERED INDEX IX_Hizmet_Sunucu_Durum ON dbo.Hizmet (SunucuID, Durum);
CREATE NONCLUSTERED INDEX IX_Hizmet_Musteri      ON dbo.Hizmet (MusteriID) INCLUDE (PaketID, Durum);
CREATE NONCLUSTERED INDEX IX_Hizmet_Paket        ON dbo.Hizmet (PaketID);
-- Aynı alan adı yalnız BİR canlı hizmette olabilir; iptal edilen alan adı yeniden satılabilir (filtreli benzersiz indeks)
CREATE UNIQUE NONCLUSTERED INDEX UX_Hizmet_AlanAdi_Canli ON dbo.Hizmet (AlanAdi) WHERE Durum <> N'İptal';

CREATE NONCLUSTERED INDEX IX_Fatura_Hizmet ON dbo.Fatura (HizmetID) INCLUDE (Durum, SonOdemeTarihi, Tutar);
-- Gecikmiş fatura taraması yalnız ödenmemiş faturalara bakar (filtreli indeks küçük kalır)
CREATE NONCLUSTERED INDEX IX_Fatura_Acik_SonOdeme ON dbo.Fatura (SonOdemeTarihi) INCLUDE (HizmetID, Tutar)
       WHERE Durum IN (N'Ödenmedi', N'Kısmi');

-- "Bu faturaya toplam ne kadar ödendi?" sorusu indeksin içinden cevaplanır (covering)
CREATE NONCLUSTERED INDEX IX_Odeme_Fatura ON dbo.Odeme (FaturaID) INCLUDE (Tutar);

CREATE NONCLUSTERED INDEX IX_Destek_Musteri ON dbo.DestekTalebi (MusteriID, Durum);
CREATE NONCLUSTERED INDEX IX_Destek_Hizmet  ON dbo.DestekTalebi (HizmetID) WHERE HizmetID IS NOT NULL;

CREATE NONCLUSTERED INDEX IX_Log_Tablo_Kayit ON dbo.IslemLog (TabloAdi, KayitID);
GO
GO


/* ############################ 02_fonksiyonlar.sql ############################ */
/* =====================================================================
   02_fonksiyonlar.sql  —  5 fonksiyon (4 skaler + 1 tablo döndüren)
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* Sunucuda kalan boş yer. İptal edilen hizmet yer tutmaz; askıdaki tutar
   (askıdaki müşteri ödeyince geri döneceği için yeri korunur).
   Sunucu yoksa NULL döner. */
CREATE OR ALTER FUNCTION dbo.fn_SunucuBosKapasite (@SunucuID INT)
RETURNS INT
AS
BEGIN
    DECLARE @Bos INT;
    SELECT @Bos = s.Kapasite - (SELECT COUNT(*) FROM dbo.Hizmet h
                                WHERE h.SunucuID = s.SunucuID AND h.Durum <> N'İptal')
    FROM dbo.Sunucu s
    WHERE s.SunucuID = @SunucuID;
    RETURN @Bos;
END;
GO

/* Faturanın kalan borcu = tutar - yapılan ödemelerin toplamı.
   İptal faturada borç 0'dır. Fatura yoksa NULL döner. */
CREATE OR ALTER FUNCTION dbo.fn_FaturaKalanBorc (@FaturaID INT)
RETURNS DECIMAL(10,2)
AS
BEGIN
    DECLARE @Kalan DECIMAL(10,2);
    SELECT @Kalan = CASE WHEN f.Durum = N'İptal' THEN 0
                         ELSE f.Tutar - ISNULL((SELECT SUM(o.Tutar) FROM dbo.Odeme o
                                                WHERE o.FaturaID = f.FaturaID), 0) END
    FROM dbo.Fatura f
    WHERE f.FaturaID = @FaturaID;
    RETURN @Kalan;
END;
GO

/* Faturanın kaç gün geciktiği. Ödenmiş/iptal fatura ve vadesi gelmemiş fatura için 0. */
CREATE OR ALTER FUNCTION dbo.fn_GecikmeGunu (@FaturaID INT)
RETURNS INT
AS
BEGIN
    DECLARE @Gun INT;
    SELECT @Gun = CASE WHEN f.Durum IN (N'Ödendi', N'İptal') THEN 0
                       WHEN f.SonOdemeTarihi >= CAST(GETDATE() AS DATE) THEN 0
                       ELSE DATEDIFF(DAY, f.SonOdemeTarihi, CAST(GETDATE() AS DATE)) END
    FROM dbo.Fatura f
    WHERE f.FaturaID = @FaturaID;
    RETURN @Gun;
END;
GO

/* Dönem tutarı: aylık fiyat x ay, uzun dönemde indirim (6 ay %5, 12 ay %15, 24 ay %25).
   Fiyat kuralı tek yerde durur; satın alma, yenileme ve web sitesi aynı fonksiyonu kullanır. */
CREATE OR ALTER FUNCTION dbo.fn_DonemTutari (@PaketID INT, @DonemAy INT)
RETURNS DECIMAL(10,2)
AS
BEGIN
    DECLARE @Tutar DECIMAL(10,2);
    SELECT @Tutar = ROUND(p.AylikFiyat * @DonemAy *
                          CASE WHEN @DonemAy >= 24 THEN 0.75
                               WHEN @DonemAy >= 12 THEN 0.85
                               WHEN @DonemAy >= 6  THEN 0.95
                               ELSE 1.00 END, 2)
    FROM dbo.Paket p
    WHERE p.PaketID = @PaketID;
    RETURN @Tutar;
END;
GO

/* Tablo döndüren (inline) fonksiyon: bir müşterinin hizmetleri ve her birinin açık borcu. */
CREATE OR ALTER FUNCTION dbo.fn_MusteriHizmetleri (@MusteriID INT)
RETURNS TABLE
AS
RETURN
(
    SELECT h.HizmetID, h.AlanAdi, p.PaketAdi, s.SunucuAdi, h.Durum,
           h.BaslangicTarihi, h.BitisTarihi,
           AcikBorc = ISNULL((SELECT SUM(dbo.fn_FaturaKalanBorc(f.FaturaID))
                              FROM dbo.Fatura f
                              WHERE f.HizmetID = h.HizmetID AND f.Durum IN (N'Ödenmedi', N'Kısmi')), 0)
    FROM dbo.Hizmet h
    JOIN dbo.Paket  p ON p.PaketID  = h.PaketID
    JOIN dbo.Sunucu s ON s.SunucuID = h.SunucuID
    WHERE h.MusteriID = @MusteriID
);
GO
GO


/* ############################ 03_viewlar.sql ############################ */
/* =====================================================================
   03_viewlar.sql  —  6 view
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* Sunucu doluluk raporu */
CREATE OR ALTER VIEW dbo.vw_SunucuDoluluk
AS
SELECT s.SunucuID, s.SunucuAdi, s.Lokasyon, s.Durum, s.Kapasite,
       Kullanilan    = k.Adet,
       Bos           = s.Kapasite - k.Adet,
       DolulukYuzde  = CAST(ROUND(100.0 * k.Adet / s.Kapasite, 0) AS INT),
       Etiket        = CASE WHEN s.Durum = N'Bakımda'     THEN N'Bakımda'
                            WHEN k.Adet >= s.Kapasite      THEN N'Dolu'
                            ELSE N'Müsait' END
FROM dbo.Sunucu s
CROSS APPLY (SELECT Adet = COUNT(*) FROM dbo.Hizmet h
             WHERE h.SunucuID = s.SunucuID AND h.Durum <> N'İptal') k;
GO

/* Hizmetin okunabilir hali (müşteri, paket, sunucu adlarıyla) */
CREATE OR ALTER VIEW dbo.vw_HizmetDetay
AS
SELECT h.HizmetID, h.AlanAdi,
       Musteri   = m.Ad + N' ' + m.Soyad,
       m.MusteriID, p.PaketAdi, s.SunucuAdi, s.Lokasyon,
       h.Durum, h.BaslangicTarihi, h.BitisTarihi,
       KalanGun  = DATEDIFF(DAY, CAST(GETDATE() AS DATE), h.BitisTarihi)
FROM dbo.Hizmet h
JOIN dbo.Musteri m ON m.MusteriID = h.MusteriID
JOIN dbo.Paket   p ON p.PaketID   = h.PaketID
JOIN dbo.Sunucu  s ON s.SunucuID  = h.SunucuID;
GO

/* Fatura özeti: ödenen, kalan ve gecikme günü hesaplanmış halde */
CREATE OR ALTER VIEW dbo.vw_FaturaOzet
AS
SELECT f.FaturaID, f.HizmetID, h.AlanAdi,
       Musteri      = m.Ad + N' ' + m.Soyad,
       m.MusteriID, f.FaturaTarihi, f.SonOdemeTarihi, f.Tutar,
       Odenen       = o.Toplam,
       Kalan        = CASE WHEN f.Durum = N'İptal' THEN 0 ELSE f.Tutar - o.Toplam END,
       f.Durum,
       GecikmeGunu  = CASE WHEN f.Durum IN (N'Ödenmedi', N'Kısmi')
                                AND f.SonOdemeTarihi < CAST(GETDATE() AS DATE)
                           THEN DATEDIFF(DAY, f.SonOdemeTarihi, CAST(GETDATE() AS DATE))
                           ELSE 0 END
FROM dbo.Fatura f
JOIN dbo.Hizmet  h ON h.HizmetID  = f.HizmetID
JOIN dbo.Musteri m ON m.MusteriID = h.MusteriID
CROSS APPLY (SELECT Toplam = ISNULL(SUM(od.Tutar), 0) FROM dbo.Odeme od
             WHERE od.FaturaID = f.FaturaID) o;
GO

/* Gecikmiş faturalar ve "15 gün kuralı": hizmet askıya alınabilir mi? */
CREATE OR ALTER VIEW dbo.vw_GecikmisFaturalar
AS
SELECT fo.FaturaID, fo.HizmetID, fo.AlanAdi, fo.Musteri, fo.SonOdemeTarihi,
       fo.Tutar, fo.Kalan, fo.GecikmeGunu,
       HizmetDurumu      = h.Durum,
       AskiyaAlinabilir  = CAST(CASE WHEN fo.GecikmeGunu >= 15 AND h.Durum = N'Aktif' THEN 1 ELSE 0 END AS BIT)
FROM dbo.vw_FaturaOzet fo
JOIN dbo.Hizmet h ON h.HizmetID = fo.HizmetID
WHERE fo.GecikmeGunu > 0;
GO

/* Müşteri bazında borç durumu */
CREATE OR ALTER VIEW dbo.vw_MusteriBorcDurumu
AS
SELECT m.MusteriID,
       Musteri        = m.Ad + N' ' + m.Soyad,
       m.Eposta,
       HizmetSayisi   = (SELECT COUNT(*) FROM dbo.Hizmet h WHERE h.MusteriID = m.MusteriID AND h.Durum <> N'İptal'),
       ToplamFatura   = ISNULL(SUM(CASE WHEN fo.Durum <> N'İptal' THEN fo.Tutar END), 0),
       ToplamOdenen   = ISNULL(SUM(fo.Odenen), 0),
       KalanBorc      = ISNULL(SUM(fo.Kalan), 0),
       EnUzunGecikme  = ISNULL(MAX(fo.GecikmeGunu), 0)
FROM dbo.Musteri m
LEFT JOIN dbo.vw_FaturaOzet fo ON fo.MusteriID = m.MusteriID
GROUP BY m.MusteriID, m.Ad, m.Soyad, m.Eposta;
GO

/* Aylık tahsilat (ödeme tarihine göre) */
CREATE OR ALTER VIEW dbo.vw_AylikTahsilat
AS
SELECT Yil          = YEAR(o.OdemeTarihi),
       Ay           = MONTH(o.OdemeTarihi),
       OdemeAdedi   = COUNT(*),
       Tahsilat     = SUM(o.Tutar),
       KrediKarti   = SUM(CASE WHEN o.Yontem = N'Kredi Kartı' THEN o.Tutar ELSE 0 END),
       HavaleEFT    = SUM(CASE WHEN o.Yontem = N'Havale/EFT'  THEN o.Tutar ELSE 0 END),
       Bakiye       = SUM(CASE WHEN o.Yontem = N'Bakiye'      THEN o.Tutar ELSE 0 END)
FROM dbo.Odeme o
GROUP BY YEAR(o.OdemeTarihi), MONTH(o.OdemeTarihi);
GO
GO


/* ############################ 04_triggerlar.sql ############################ */
/* =====================================================================
   04_triggerlar.sql  —  5 trigger
   Triggerlar iş kuralının SON savunma hattıdır: kural procedure içinde de
   kontrol edilir, ama biri tabloya doğrudan INSERT/UPDATE yazsa bile
   veritabanı kuralı çiğnetmez.
   Hepsi çok satırlı işlemlere (inserted/deleted) göre yazılmıştır.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   1) KURAL: Dolu (veya bakımdaki) sunucuya hizmet açılamaz / taşınamaz.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_Hizmet_KapasiteKontrol
ON dbo.Hizmet
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    -- Bu işlemle sunucuda YENİ yer tutmaya başlayan satırlar:
    -- yeni eklenen, başka sunucuya taşınan veya iptalden geri dönen hizmetler
    DECLARE @YeniYerlesen TABLE (HizmetID INT PRIMARY KEY, SunucuID INT NOT NULL);

    INSERT INTO @YeniYerlesen (HizmetID, SunucuID)
    SELECT i.HizmetID, i.SunucuID
    FROM inserted i
    LEFT JOIN deleted d ON d.HizmetID = i.HizmetID
    WHERE i.Durum <> N'İptal'
      AND (d.HizmetID IS NULL OR d.SunucuID <> i.SunucuID OR d.Durum = N'İptal');

    IF NOT EXISTS (SELECT 1 FROM @YeniYerlesen) RETURN;

    DECLARE @Sunucu VARCHAR(40), @Mesaj NVARCHAR(300);

    SELECT TOP (1) @Sunucu = s.SunucuAdi
    FROM @YeniYerlesen y
    JOIN dbo.Sunucu s ON s.SunucuID = y.SunucuID
    WHERE s.Durum = N'Bakımda';

    IF @Sunucu IS NOT NULL
    BEGIN
        SET @Mesaj = CONCAT(N'Sunucu bakımda, yeni hizmet kabul etmiyor: ', @Sunucu);
        THROW 50011, @Mesaj, 1;
    END;

    -- Satırlar eklendikten SONRAKİ duruma bakılır (AFTER trigger): sayı kapasiteyi aştıysa işlem geri alınır
    SELECT TOP (1) @Sunucu = s.SunucuAdi,
                   @Mesaj  = CONCAT(N'Sunucu dolu: ', s.SunucuAdi, N' (kapasite ', s.Kapasite,
                                    N', istenen toplam ', k.Adet, N'). Hizmet açılamaz.')
    FROM dbo.Sunucu s
    CROSS APPLY (SELECT Adet = COUNT(*) FROM dbo.Hizmet h
                 WHERE h.SunucuID = s.SunucuID AND h.Durum <> N'İptal') k
    WHERE s.SunucuID IN (SELECT SunucuID FROM @YeniYerlesen)
      AND k.Adet > s.Kapasite;

    IF @Mesaj IS NOT NULL
        THROW 50010, @Mesaj, 1;
END;
GO

/* ---------------------------------------------------------------------
   2) Hizmet hareketlerinin logu: yeni hizmet, durum değişimi, sunucu değişimi.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_Hizmet_Log
ON dbo.Hizmet
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Yeni hizmet
    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, YeniDeger)
    SELECT 'trg_Hizmet_Log', 'INSERT', 'Hizmet', i.HizmetID,
           CONCAT(N'Yeni hizmet açıldı: ', i.AlanAdi, N' → ', s.SunucuAdi), i.Durum
    FROM inserted i
    JOIN dbo.Sunucu s ON s.SunucuID = i.SunucuID
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.HizmetID = i.HizmetID);

    -- Durum değişimi (Aktif → Askıda vb.)
    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, EskiDeger, YeniDeger)
    SELECT 'trg_Hizmet_Log', 'UPDATE', 'Hizmet', i.HizmetID,
           CONCAT(N'Hizmet durumu değişti: ', i.AlanAdi), d.Durum, i.Durum
    FROM inserted i
    JOIN deleted d ON d.HizmetID = i.HizmetID
    WHERE d.Durum <> i.Durum;

    -- Sunucu değişimi (taşıma)
    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, EskiDeger, YeniDeger)
    SELECT 'trg_Hizmet_Log', 'UPDATE', 'Hizmet', i.HizmetID,
           CONCAT(N'Hizmet başka sunucuya taşındı: ', i.AlanAdi), se.SunucuAdi, sy.SunucuAdi
    FROM inserted i
    JOIN deleted d ON d.HizmetID = i.HizmetID
    JOIN dbo.Sunucu se ON se.SunucuID = d.SunucuID
    JOIN dbo.Sunucu sy ON sy.SunucuID = i.SunucuID
    WHERE d.SunucuID <> i.SunucuID;
END;
GO

/* ---------------------------------------------------------------------
   3) KURAL: Faturadan fazla ödeme alınamaz; iptal faturaya ödeme alınamaz.
      Ödeme geçerliyse faturanın durumunu (Ödenmedi / Kısmi / Ödendi) günceller.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_Odeme_Kontrol
ON dbo.Odeme
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;

    DECLARE @Mesaj NVARCHAR(300);

    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Fatura f ON f.FaturaID = i.FaturaID
               WHERE f.Durum = N'İptal')
        THROW 50021, N'İptal edilmiş faturaya ödeme alınamaz.', 1;

    -- Aynı faturaya tek seferde birden çok ödeme eklenmiş olabilir: toplam üzerinden bakılır
    SELECT TOP (1) @Mesaj = CONCAT(N'Faturadan fazla ödeme alınamaz. Fatura #', f.FaturaID,
                                   N' tutarı ', FORMAT(f.Tutar, 'N2', 'tr-TR'),
                                   N' TL, ödemelerin toplamı ', FORMAT(t.Toplam, 'N2', 'tr-TR'), N' TL oluyor.')
    FROM dbo.Fatura f
    CROSS APPLY (SELECT Toplam = SUM(o.Tutar) FROM dbo.Odeme o WHERE o.FaturaID = f.FaturaID) t
    WHERE f.FaturaID IN (SELECT FaturaID FROM inserted)
      AND t.Toplam > f.Tutar;

    IF @Mesaj IS NOT NULL
        THROW 50020, @Mesaj, 1;

    -- Fatura durumunu ödemelerin toplamına göre güncelle (silinen ödemeler dahil)
    UPDATE f
    SET f.Durum = y.YeniDurum
    FROM dbo.Fatura f
    CROSS APPLY (SELECT Toplam = ISNULL(SUM(o.Tutar), 0) FROM dbo.Odeme o WHERE o.FaturaID = f.FaturaID) t
    CROSS APPLY (SELECT YeniDurum = CASE WHEN t.Toplam >= f.Tutar THEN N'Ödendi'
                                         WHEN t.Toplam > 0        THEN N'Kısmi'
                                         ELSE N'Ödenmedi' END) y
    WHERE f.FaturaID IN (SELECT FaturaID FROM inserted UNION SELECT FaturaID FROM deleted)
      AND f.Durum <> N'İptal'
      AND f.Durum <> y.YeniDurum;

    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, YeniDeger)
    SELECT 'trg_Odeme_Kontrol', 'INSERT', 'Odeme', i.OdemeID,
           CONCAT(N'Fatura #', i.FaturaID, N' için ödeme alındı (', i.Yontem, N')'),
           CONCAT(FORMAT(i.Tutar, 'N2', 'tr-TR'), N' TL')
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.OdemeID = i.OdemeID);
END;
GO

/* ---------------------------------------------------------------------
   4) Fatura logu: yeni fatura ve durum değişimi.
      (trg_Odeme_Kontrol faturayı güncellediğinde bu trigger zincirleme çalışır.)
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_Fatura_Log
ON dbo.Fatura
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, YeniDeger)
    SELECT 'trg_Fatura_Log', 'INSERT', 'Fatura', i.FaturaID,
           CONCAT(N'Fatura kesildi (hizmet #', i.HizmetID, N', son ödeme ',
                  CONVERT(CHAR(10), i.SonOdemeTarihi, 104), N')'),
           CONCAT(FORMAT(i.Tutar, 'N2', 'tr-TR'), N' TL')
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.FaturaID = i.FaturaID);

    INSERT INTO dbo.IslemLog (Kaynak, IslemTuru, TabloAdi, KayitID, Aciklama, EskiDeger, YeniDeger)
    SELECT 'trg_Fatura_Log', 'UPDATE', 'Fatura', i.FaturaID,
           CONCAT(N'Fatura #', i.FaturaID, N' durumu değişti'), d.Durum, i.Durum
    FROM inserted i
    JOIN deleted d ON d.FaturaID = i.FaturaID
    WHERE d.Durum <> i.Durum;
END;
GO

/* ---------------------------------------------------------------------
   5) Log tablosu yalnız eklenir: UPDATE ve DELETE reddedilir (INSTEAD OF).
      (Demo sıfırlamada TRUNCATE kullanılır; TRUNCATE trigger çalıştırmaz ve
       yalnız tablo sahibi yapabilir.)
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_IslemLog_Koruma
ON dbo.IslemLog
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    THROW 50030, N'İşlem logu değiştirilemez ve silinemez (yalnız eklenir).', 1;
END;
GO
GO


/* ############################ 05_procedurelar.sql ############################ */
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
GO


/* ############################ 06_ornek_veri.sql ############################ */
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
GO


/* ############################ 07_yetkiler.sql ############################ */
/* =====================================================================
   07_yetkiler.sql  —  Uygulama rolü (en az yetki ilkesi)
   Web uygulaması veritabanına "vt2_app" girişiyle bağlanır. Bu giriş:
     - tabloları ve viewları OKUYABİLİR,
     - procedure ve fonksiyonları ÇALIŞTIRABİLİR,
     - nesne tanımlarını GÖREBİLİR (panelde kaynak kodu göstermek için),
     - tablolara doğrudan INSERT / UPDATE / DELETE YAPAMAZ.
   Veri yalnız procedure'lar üzerinden değişir (sahiplik zinciri sayesinde
   procedure içindeki DML için ayrıca izin gerekmez).
   Giriş (LOGIN) ve parolası kurulum betiği tarafından oluşturulur.
   ===================================================================== */
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'rol_uygulama')
    CREATE ROLE rol_uygulama;
GO
GRANT SELECT, EXECUTE, VIEW DEFINITION ON SCHEMA::dbo TO rol_uygulama;
GO
IF EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'vt2_app')
    ALTER ROLE rol_uygulama ADD MEMBER vt2_app;
GO
GO
