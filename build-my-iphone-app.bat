@echo off
setlocal
cd /d "%~dp0"

echo ===============================================================
echo   MoneyTracker for William - Windows to iPhone Cloud IPA Helper
echo ===============================================================
echo.
echo Step 1: Make sure you created an EMPTY PRIVATE repository at:
echo         https://github.com/new
echo         (Do NOT check "Add a README file")
echo.
set /p REPO_URL="Paste your GitHub repository URL (e.g. https://github.com/yourname/money-tracker.git): "

if "%REPO_URL%"=="" (
    echo No URL entered. Exiting.
    pause
    exit /b 1
)

if not exist ".git" (
    git init
)

for /f "delims=" %%i in ('git config user.name') do set GIT_USER=%%i
if "%GIT_USER%"=="" (
    git config user.name "William"
)
for /f "delims=" %%i in ('git config user.email') do set GIT_EMAIL=%%i
if "%GIT_EMAIL%"=="" (
    git config user.email "william@users.noreply.github.com"
)

git add .
git commit -m "MoneyTracker iOS build for William" 2>nul
git branch -M main
git remote remove origin 2>nul
git remote add origin "%REPO_URL%"

echo.
echo Pushing code to GitHub to trigger macOS Cloud IPA build...
git push -u origin main

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [!] Push failed. Check your GitHub URL or GitHub login prompt and try again.
    pause
    exit /b 1
)

set ACTIONS_URL=%REPO_URL:.git=%/actions
echo.
echo [SUCCESS] Code pushed! Opening GitHub Actions in your browser...
echo Wait ~4 minutes for the green checkmark, then download:
echo   "MoneyTracker-William-iPhone-IPA" at the bottom of the workflow page!
start "" "%ACTIONS_URL%"
pause
