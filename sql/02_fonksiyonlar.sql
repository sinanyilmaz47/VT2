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
