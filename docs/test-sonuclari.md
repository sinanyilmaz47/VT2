# Test sonuçları

- Tarih: 31.12.2026 11:44:01
- Sunucu: Microsoft SQL Server 2022 (RTM-CU28-GDR) (KB5133578) - 16.0.4335.5 (X64)
- Bağlanan giriş: `vt2_app` (en az yetkili uygulama girişi)
- Sonuç: **59 / 59 test geçti**

## Fonksiyonlar

| Sonuç | Test |
|---|---|
| GEÇTİ | fn_SunucuBosKapasite: dolu sunucuda 0 |
| GEÇTİ | fn_SunucuBosKapasite: iptal hizmet yer tutmaz (ank-web-01: 12-2=10) |
| GEÇTİ | fn_SunucuBosKapasite: olmayan sunucu NULL |
| GEÇTİ | fn_FaturaKalanBorc: kısmi ödenmiş fatura (610,98 - 300 = 310,98) |
| GEÇTİ | fn_FaturaKalanBorc: ödenmiş fatura 0, iptal fatura 0 |
| GEÇTİ | fn_GecikmeGunu: 20 gün / 5 gün / vadesi gelmemiş 0 / ödenmiş 0 |
| GEÇTİ | fn_DonemTutari: 1 ay indirimsiz, 12 ay %15, 24 ay %25 |
| GEÇTİ | fn_MusteriHizmetleri: tablo döndürür (müşteri 1 → 2 hizmet) |

## Viewlar

| Sonuç | Test |
|---|---|
| GEÇTİ | vw_SunucuDoluluk: izm-web-01 "Dolu", fra-web-01 "Bakımda" |
| GEÇTİ | vw_HizmetDetay: 12 hizmet, adlar birleşik |
| GEÇTİ | vw_FaturaOzet: ödenen/kalan/gecikme hesaplanır |
| GEÇTİ | vw_GecikmisFaturalar: 15 gün kuralı (4, 5, 11 askıya alınabilir; 6 alınamaz) |
| GEÇTİ | vw_MusteriBorcDurumu: müşteri başına tek satır, borç toplamı |
| GEÇTİ | vw_AylikTahsilat: ay bazında toplam = ödemelerin toplamı |

## Yetki ve kısıtlar

| Sonuç | Test |
|---|---|
| GEÇTİ | Uygulama girişi tabloya doğrudan INSERT yapamaz (hata 229) |
| GEÇTİ | Uygulama girişi tabloyu doğrudan UPDATE/DELETE edemez (hata 229) |
| GEÇTİ | CHECK: geçersiz alan adı reddedilir (hata 547) ve müşteri kaydı da geri alınır |
| GEÇTİ | CHECK: geçersiz e-posta reddedilir (hata 547) |

## Trigger: trg_Hizmet_KapasiteKontrol

| Sonuç | Test |
|---|---|
| GEÇTİ | Dolu sunucuya doğrudan INSERT → 50010, satır eklenmez |
| GEÇTİ | Bakımdaki sunucuya doğrudan INSERT → 50011 |
| GEÇTİ | Yeri olan sunucuya INSERT → trigger izin verir |
| GEÇTİ | Dolu sunucuya TAŞIMA (UPDATE) → 50010, hizmet eski sunucusunda kalır |

## Trigger: trg_Odeme_Kontrol / trg_Fatura_Log

| Sonuç | Test |
|---|---|
| GEÇTİ | Faturadan fazla doğrudan ödeme → 50020, ödeme eklenmez |
| GEÇTİ | İptal faturaya doğrudan ödeme → 50021 |
| GEÇTİ | Geçerli ödemede fatura durumu otomatik güncellenir (Kısmi → Ödendi) ve loglanır |

## Trigger: trg_IslemLog_Koruma

| Sonuç | Test |
|---|---|
| GEÇTİ | Log satırı silinemez → 50030, satır sayısı azalmaz |

## Procedure: sp_HizmetSatinAl

| Sonuç | Test |
|---|---|
| GEÇTİ | Yeni müşteri + hizmet + fatura tek işlemde; en boş sunucu seçilir |
| GEÇTİ | Aynı e-posta ikinci kez alırsa yeni müşteri açılmaz |
| GEÇTİ | Aynı alan adı ikinci kez satılamaz → 50103 |
| GEÇTİ | Geçersiz dönem → 50101; satışta olmayan paket → 50102 |
| GEÇTİ | KURAL: dolu sunucu seçilirse hizmet açılmaz → 50106, hiçbir satır kalmaz |

## Procedure: sp_OdemeAl

| Sonuç | Test |
|---|---|
| GEÇTİ | Parça ödeme: fatura Kısmi olur |
| GEÇTİ | KURAL: kalan borçtan fazla ödeme alınmaz → 50205, ödeme eklenmez |
| GEÇTİ | Kalan tam ödenince fatura Ödendi; tekrar ödeme → 50204 |
| GEÇTİ | Tutar 0 → 50201; olmayan fatura → 50202; iptal fatura → 50203 |
| GEÇTİ | Geçersiz ödeme yöntemi CHECK ile reddedilir (hata 547) |
| GEÇTİ | Askıdaki hizmetin borcu kapanınca hizmet yeniden Aktif olur |

## Procedure: sp_HizmetAskiyaAl / sp_GecikmisHizmetleriAskiyaAl

| Sonuç | Test |
|---|---|
| GEÇTİ | KURAL: 5 gün gecikmiş hizmet askıya alınamaz → 50303 |
| GEÇTİ | Borcu olmayan hizmet askıya alınamaz → 50303 |
| GEÇTİ | KURAL: 20 gün gecikmiş hizmet askıya alınır |
| GEÇTİ | Zaten askıdaki hizmet → 50302; olmayan hizmet → 50301 |
| GEÇTİ | Toplu tarama (CURSOR): kalan uygun hizmetler (5 ve 11) askıya alınır, 6 alınmaz |
| GEÇTİ | Toplu tarama ikinci kez: askıya alınacak hizmet yok |
| GEÇTİ | Askıdaki hizmet: kısmi ödeme yetmez, borç bitince açılır |

## Procedure: sp_HizmetYenile

| Sonuç | Test |
|---|---|
| GEÇTİ | Yenileme: bitiş 12 ay uzar, yeni fatura kesilir |
| GEÇTİ | Ödenmemiş faturası varken yenilenemez → 50404 |
| GEÇTİ | İptal hizmet → 50403; geçersiz dönem → 50401; olmayan hizmet → 50402 |

## Procedure: sp_HizmetIptal / sp_HizmetTasi

| Sonuç | Test |
|---|---|
| GEÇTİ | İptal: hizmet İptal olur, ödenmemiş faturası iptal edilir, sunucuda yer açılır |
| GEÇTİ | Zaten iptal → 50412; olmayan → 50411 |
| GEÇTİ | İptal edilen alan adı yeniden satılabilir (filtreli benzersiz indeks) |
| GEÇTİ | Dolu sunucuda yer açılınca taşıma başarılı olur |
| GEÇTİ | Bakımdaki sunucuya taşıma → 50011 (trigger); aynı sunucu → 50424; olmayan hedef → 50423 |

## Procedure: sp_DestekTalebiAc / sp_DestekTalebiYanitla

| Sonuç | Test |
|---|---|
| GEÇTİ | Talep açılır (durum Açık) ve loglanır |
| GEÇTİ | Başkasının hizmeti için talep → 50503; kısa metin → 50501; olmayan müşteri → 50502 |
| GEÇTİ | Yanıtla → Yanıtlandı; kapat → Kapalı + kapanış tarihi; kapalıya yanıt → 50513 |

## Eşzamanlılık ve sınır durumları

| Sonuç | Test |
|---|---|
| GEÇTİ | Aynı faturaya aynı anda 6 tam ödeme: yalnız 1 tanesi kabul edilir |
| GEÇTİ | Son boş yere aynı anda 6 sipariş: yalnız 1 tanesi açılır |
| GEÇTİ | KURAL: tüm aktif sunucular dolunca satın alma → 50104 |

## Procedure: sp_DemoSifirla

| Sonuç | Test |
|---|---|
| GEÇTİ | Sıfırlama: tablolar başlangıç sayılarına döner, sayaçlar 1’den başlar |
