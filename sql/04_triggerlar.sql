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
