// Veritabanı bağlantısı. Uygulama en az yetkili "vt2_app" girişiyle bağlanır.
const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env') });
const sql = require('mssql');

const ayar = {
  server: process.env.DB_SERVER || 'localhost',
  port: parseInt(process.env.DB_PORT || '1433', 10),
  database: process.env.DB_NAME || 'HostingDB',
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  options: { encrypt: true, trustServerCertificate: true },
  pool: { max: 10, min: 0, idleTimeoutMillis: 30000 },
  requestTimeout: 15000,
};

let havuzSozu = null;
function havuz() {
  if (!havuzSozu) {
    havuzSozu = new sql.ConnectionPool(ayar).connect().catch((e) => { havuzSozu = null; throw e; });
  }
  return havuzSozu;
}

module.exports = { sql, havuz };
