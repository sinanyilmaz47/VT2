#!/usr/bin/env node
/* Tek komutla kurulum: veritabanını oluşturur, sql/ klasöründeki dosyaları sırayla çalıştırır,
   uygulama girişini açar ve .env dosyasını yazar.

   Kullanım:
     SA_PASSWORD='...' node scripts/kur.js            (ilk kurulum)
     SA_PASSWORD='...' node scripts/kur.js --sifirla  (veritabanını silip baştan kurar)

   Ortam değişkenleri (hepsi isteğe bağlı, parantez içi varsayılan):
     DB_SERVER (localhost)  DB_PORT (1433)  DB_NAME (HostingDB)
     SA_USER (sa)           SA_PASSWORD (sorulur)
     PANEL_SIFRE (rastgele üretilir ve ekrana yazılır)   PORT (3000)                      */
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const readline = require('readline');
const sql = require('mssql');

const KOK = path.join(__dirname, '..');
const SQL_DIR = path.join(KOK, 'sql');
const ENV_YOLU = path.join(KOK, '.env');
const sifirla = process.argv.includes('--sifirla');

function sor(soru) {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  return new Promise((coz) => rl.question(soru, (c) => { rl.close(); coz(c.trim()); }));
}

function envOku() {
  if (!fs.existsSync(ENV_YOLU)) return {};
  const o = {};
  for (const satir of fs.readFileSync(ENV_YOLU, 'utf8').split(/\r?\n/)) {
    const m = satir.match(/^([A-Z_]+)=(.*)$/);
    if (m) o[m[1]] = m[2];
  }
  return o;
}

// "GO" yalnız satırda tek başınayken toplu iş ayıracıdır (sqlcmd/SSMS ile aynı kural)
function gruplaraBol(metin) {
  return metin.split(/^\s*GO\s*;?\s*$/gim).map((p) => p.trim()).filter(Boolean);
}

function sifreOzeti(sifre) {
  const tuz = crypto.randomBytes(16);
  const ozet = crypto.scryptSync(sifre, tuz, 32);
  return `scrypt:${tuz.toString('hex')}:${ozet.toString('hex')}`;
}

(async () => {
  const eski = envOku();
  const sunucu = process.env.DB_SERVER || eski.DB_SERVER || 'localhost';
  const port = parseInt(process.env.DB_PORT || eski.DB_PORT || '1433', 10);
  const vt = process.env.DB_NAME || eski.DB_NAME || 'HostingDB';
  const saKullanici = process.env.SA_USER || 'sa';
  const saSifre = process.env.SA_PASSWORD || await sor(`SQL Server "${saKullanici}" parolası: `);

  if (!/^[A-Za-z_][A-Za-z0-9_]{0,60}$/.test(vt)) throw new Error('DB_NAME yalnız harf, rakam ve alt çizgi içerebilir.');

  const ortak = { server: sunucu, port, user: saKullanici, password: saSifre,
                  options: { encrypt: true, trustServerCertificate: true }, requestTimeout: 60000 };

  console.log(`\n[1/5] SQL Server'a bağlanılıyor: ${sunucu}:${port}`);
  let havuz = await new sql.ConnectionPool({ ...ortak, database: 'master' }).connect();
  const surum = (await havuz.request().query('SELECT v = @@VERSION')).recordset[0].v.split('\n')[0];
  console.log('      ' + surum);

  const varMi = (await havuz.request().input('ad', sql.NVarChar, vt)
    .query('SELECT n = COUNT(*) FROM sys.databases WHERE name = @ad')).recordset[0].n > 0;

  if (varMi && !sifirla) {
    console.error(`\n"${vt}" veritabanı zaten var. Silip baştan kurmak için:  node scripts/kur.js --sifirla\n`);
    process.exit(1);
  }

  console.log(`[2/5] Veritabanı oluşturuluyor: ${vt} (Turkish_CI_AS)`);
  if (varMi) {
    await havuz.request().batch(`ALTER DATABASE [${vt}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [${vt}];`);
  }
  await havuz.request().batch(`CREATE DATABASE [${vt}] COLLATE Turkish_CI_AS;`);
  await havuz.request().batch(`ALTER DATABASE [${vt}] SET RECOVERY SIMPLE;`);

  // Uygulama girişi: parola her kurulumda yeniden üretilir
  const uygSifre = 'App_' + crypto.randomBytes(18).toString('hex') + '!9';
  await havuz.request().batch(`
    IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'vt2_app')
      ALTER LOGIN vt2_app WITH PASSWORD = '${uygSifre}', CHECK_POLICY = OFF;
    ELSE
      CREATE LOGIN vt2_app WITH PASSWORD = '${uygSifre}', CHECK_POLICY = OFF, DEFAULT_DATABASE = [master];`);
  await havuz.close();

  havuz = await new sql.ConnectionPool({ ...ortak, database: vt }).connect();
  await havuz.request().batch('CREATE USER vt2_app FOR LOGIN vt2_app;');

  console.log('[3/5] SQL dosyaları çalıştırılıyor');
  const dosyalar = fs.readdirSync(SQL_DIR).filter((d) => /^\d\d_.*\.sql$/.test(d)).sort();
  for (const d of dosyalar) {
    const gruplar = gruplaraBol(fs.readFileSync(path.join(SQL_DIR, d), 'utf8'));
    for (let i = 0; i < gruplar.length; i++) {
      try {
        await havuz.request().batch(gruplar[i]);
      } catch (e) {
        console.error(`\nHATA: ${d} dosyası, ${i + 1}. toplu iş\n  ${e.message}\n`);
        process.exit(1);
      }
    }
    console.log(`      ${d.padEnd(24)} ${String(gruplar.length).padStart(2)} toplu iş`);
  }

  console.log('[4/5] Kurulan nesneler');
  const ozet = (await havuz.request().query(`
    SELECT Tur = CASE type WHEN 'U' THEN 'Tablo' WHEN 'P' THEN 'Procedure' WHEN 'TR' THEN 'Trigger'
                           WHEN 'V' THEN 'View' ELSE 'Fonksiyon' END, Adet = COUNT(*)
    FROM sys.objects WHERE is_ms_shipped = 0 AND type IN ('U','P','TR','V','FN','IF','TF')
    GROUP BY CASE type WHEN 'U' THEN 'Tablo' WHEN 'P' THEN 'Procedure' WHEN 'TR' THEN 'Trigger'
                       WHEN 'V' THEN 'View' ELSE 'Fonksiyon' END ORDER BY 1`)).recordset;
  console.log('      ' + ozet.map((o) => `${o.Tur}: ${o.Adet}`).join('   '));
  await havuz.close();

  console.log('[5/5] .env yazılıyor');
  let panelSifre = process.env.PANEL_SIFRE;
  let panelOzet = eski.PANEL_SIFRE_OZET;
  if (panelSifre || !panelOzet) {
    panelSifre = panelSifre || crypto.randomBytes(6).toString('base64url');
    panelOzet = sifreOzeti(panelSifre);
  }
  const env = [
    `DB_SERVER=${sunucu}`, `DB_PORT=${port}`, `DB_NAME=${vt}`,
    'DB_USER=vt2_app', `DB_PASSWORD=${uygSifre}`,
    `PORT=${process.env.PORT || eski.PORT || 3000}`,
    `PANEL_SIFRE_OZET=${panelOzet}`,
    `OTURUM_ANAHTARI=${eski.OTURUM_ANAHTARI || crypto.randomBytes(32).toString('hex')}`,
    `GUVENILEN_PROXY=${process.env.GUVENILEN_PROXY || eski.GUVENILEN_PROXY || 0}`,
    `GUVENLI_CEREZ=${process.env.GUVENLI_CEREZ || eski.GUVENLI_CEREZ || 0}`,
    `PROXY_ANAHTARI=${process.env.PROXY_ANAHTARI || eski.PROXY_ANAHTARI || ''}`,
    '',
  ].join('\n');
  fs.writeFileSync(ENV_YOLU, env, { mode: 0o600 });

  console.log('\nKurulum tamam.');
  if (panelSifre) console.log(`  Veritabanı paneli parolası: ${panelSifre}   (değiştirmek için: npm run sifre -- YeniParola)`);
  console.log('  Başlatmak için:  npm start   →  http://localhost:' + (process.env.PORT || eski.PORT || 3000));
  console.log('  Testler için:    npm test\n');
  process.exit(0);
})().catch((e) => { console.error('\nKurulum başarısız: ' + e.message + '\n'); process.exit(1); });
