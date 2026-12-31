@echo off
rem Tek komutla kurulum (Windows):  kur.bat   (sa parolasi sorulur)
rem Veritabanini silip bastan kurmak:  kur.bat --sifirla
cd /d "%~dp0"
where node >nul 2>nul || (echo Node.js 18+ gerekli: https://nodejs.org & exit /b 1)
if not exist node_modules call npm install --no-audit --no-fund
node scripts\kur.js %*
