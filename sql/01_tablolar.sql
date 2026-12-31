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
