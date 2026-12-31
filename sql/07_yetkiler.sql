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
