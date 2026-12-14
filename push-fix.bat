@echo off
setlocal
cd /d "%~dp0"

echo Pushing Xcode 16 @MainActor initializer compatibility fix...
git add .
git commit -m "Fix Xcode 16 @MainActor default-argument isolation across AppEnvironment and Views"
git push

echo.
echo [DONE] Pushed! Refresh your GitHub Actions tab to watch the build succeed!
pause
