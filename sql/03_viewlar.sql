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
