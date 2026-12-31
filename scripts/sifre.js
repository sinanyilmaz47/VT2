#!/usr/bin/env node
/* Veritabanı paneli parolasını değiştirir:  npm run sifre -- YeniParola
   .env içine parolanın kendisi değil scrypt özeti yazılır. */
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const yeni = process.argv[2];
if (!yeni || yeni.length < 4) { console.error('Kullanım: npm run sifre -- YeniParola   (en az 4 karakter)'); process.exit(1); }
const envYolu = path.join(__dirname, '..', '.env');
if (!fs.existsSync(envYolu)) { console.error('.env bulunamadı. Önce kurulumu çalıştırın.'); process.exit(1); }
const tuz = crypto.randomBytes(16);
const ozet = `scrypt:${tuz.toString('hex')}:${crypto.scryptSync(yeni, tuz, 32).toString('hex')}`;
let env = fs.readFileSync(envYolu, 'utf8');
env = /^PANEL_SIFRE_OZET=/m.test(env) ? env.replace(/^PANEL_SIFRE_OZET=.*$/m, `PANEL_SIFRE_OZET=${ozet}`) : env + `PANEL_SIFRE_OZET=${ozet}\n`;
fs.writeFileSync(envYolu, env, { mode: 0o600 });
console.log('Panel parolası güncellendi. Sunucuyu yeniden başlatın.');
