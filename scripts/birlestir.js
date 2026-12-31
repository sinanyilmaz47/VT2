#!/usr/bin/env node
/* sql/ klasöründeki dosyaları SSMS / sqlcmd ile tek seferde çalıştırılabilecek
   sql/tum_kurulum.sql dosyasında birleştirir:   node scripts/birlestir.js            */
const fs = require('fs');
const path = require('path');
const dizin = path.join(__dirname, '..', 'sql');
const dosyalar = fs.readdirSync(dizin).filter((d) => /^\d\d_.*\.sql$/.test(d)).sort();
let cikti = `/* =====================================================================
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
`;
for (const d of dosyalar) cikti += `\n\n/* ############################ ${d} ############################ */\n` + fs.readFileSync(path.join(dizin, d), 'utf8').trim() + '\nGO\n';
fs.writeFileSync(path.join(dizin, 'tum_kurulum.sql'), '\ufeff' + cikti);   // BOM: SSMS Türkçe karakterleri doğru okusun
console.log('sql/tum_kurulum.sql yazıldı (' + dosyalar.length + ' dosya, ' + cikti.split('\n').length + ' satır)');
