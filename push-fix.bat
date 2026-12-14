@echo off
setlocal
cd /d "%~dp0"

echo Switching GitHub Actions away from congested arm64 pool to macos-15-intel...
git add .github/workflows/build-ipa.yml codemagic.yaml push-fix.bat
git commit -m "Switch iPhone IPA builder to macos-15-intel pool and add Codemagic M2 fallback"
git push

echo.
echo [DONE] Pushed! Check your GitHub Actions tab now - macos-15-intel bypasses the arm64 queue!
pause
