@echo off
chcp 65001 >nul
set PYTHONIOENCODING=utf-8

rem ===== ДАННЫЕ (ENV): для GitHub оставь пустыми, скрипт спросит их при запуске =====
rem Если в пароле есть знак %, пиши его дважды: %%
set "GOOGLE_EMAIL="
set "GOOGLE_PASSWORD="
set "IDEIS_LOGIN="
set "IDEIS_PASSWORD="
rem Необязательно, для автовхода в Word Online (Microsoft-аккаунт):
set "MS_EMAIL="
set "MS_PASSWORD="
rem =========================================================================

if not defined GOOGLE_EMAIL set /p "GOOGLE_EMAIL=Google email: "
if not defined GOOGLE_PASSWORD set /p "GOOGLE_PASSWORD=Google password: "
if not defined IDEIS_LOGIN set /p "IDEIS_LOGIN=IDEIS login: "
if not defined IDEIS_PASSWORD set /p "IDEIS_PASSWORD=IDEIS password: "
if not defined MS_EMAIL set /p "MS_EMAIL=Microsoft email for Word (Enter = skip): "
if defined MS_EMAIL if not defined MS_PASSWORD set /p "MS_PASSWORD=Microsoft password: "

set "WORK=%TEMP%\autosetup"
if not exist "%WORK%" mkdir "%WORK%"

echo [1/4] Russian keyboard layout...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$l = Get-WinUserLanguageList; if (-not ($l | Where-Object { $_.LanguageTag -like 'ru*' })) { $l.Add('ru-RU'); Set-WinUserLanguageList $l -Force; Write-Host 'Russian layout added (Win+Space)' } else { Write-Host 'Russian layout already present' }"

echo [2/4] Looking for Python...
set "PY="
if exist "%LOCALAPPDATA%\Programs\Python\Python313\python.exe" set "PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe"
if defined PY goto have_python
python -c "import sys" >nul 2>nul
if not errorlevel 1 set "PY=python"
if defined PY goto have_python

echo Python not found, installing 3.13 for current user...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest 'https://www.python.org/ftp/python/3.13.1/python-3.13.1-amd64.exe' -OutFile '%WORK%\py_installer.exe'"
if not exist "%WORK%\py_installer.exe" (
    echo Could not download Python. Check the internet connection.
    pause
    exit /b 1
)
"%WORK%\py_installer.exe" /quiet InstallAllUsers=0 PrependPath=0 Include_launcher=0 Include_test=0 TargetDir="%LOCALAPPDATA%\Programs\Python\Python313"
set "PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe"
if not exist "%PY%" (
    echo Python installation failed.
    pause
    exit /b 1
)

:have_python
echo [3/4] Installing Playwright...
"%PY%" -m venv "%WORK%\venv"
"%WORK%\venv\Scripts\python.exe" -m pip install -q --disable-pip-version-check playwright
if errorlevel 1 (
    echo pip install failed.
    pause
    exit /b 1
)

echo [4/4] Starting browser...
powershell -NoProfile -Command "(Get-Content -Raw -Encoding UTF8 '%~f0') -split '::PY[S]TART::' | Select-Object -Last 1 | Set-Content -Encoding UTF8 '%WORK%\main.py'"
"%WORK%\venv\Scripts\python.exe" "%WORK%\main.py"

rem cleanup: password-free temp files only
rmdir /s /q "%WORK%" >nul 2>nul
exit /b
::PYSTART::
import os
import time

from playwright.sync_api import sync_playwright

G_EMAIL = os.environ.get("GOOGLE_EMAIL", "")
G_PASS = os.environ.get("GOOGLE_PASSWORD", "")
I_LOGIN = os.environ.get("IDEIS_LOGIN", "")
I_PASS = os.environ.get("IDEIS_PASSWORD", "")
MS_EMAIL = os.environ.get("MS_EMAIL", "")
MS_PASS = os.environ.get("MS_PASSWORD", "")


def google_login(page):
    if not (G_EMAIL and G_PASS):
        print("Google: данные не заполнены, пропускаю")
        return
    page.goto("https://accounts.google.com/signin")
    try:
        page.wait_for_selector('input[type="email"]', timeout=8000)
    except Exception:
        print("Google: уже залогинен")
        return
    page.fill('input[type="email"]', G_EMAIL)
    page.keyboard.press("Enter")
    page.wait_for_selector('input[type="password"]', state="visible", timeout=30000)
    page.fill('input[type="password"]', G_PASS)
    page.keyboard.press("Enter")
    try:
        # при 2FA/капче у тебя 2 минуты сделать это вручную
        page.wait_for_url(
            lambda u: "accounts.google.com/signin" not in u and "challenge" not in u,
            timeout=120000,
        )
    except Exception:
        print("Google: проверь вход вручную")


def ideis_login(page):
    page.goto("https://elearning.ideis.pl/")
    if not (I_LOGIN and I_PASS):
        print("IDEIS: данные не заполнены, пропускаю вход")
        return
    page.wait_for_load_state("domcontentloaded")
    if page.locator('input[type="password"]:visible').count() == 0:
        link = page.locator('a[href*="login"]').first
        if link.count():
            link.click()
            page.wait_for_load_state("domcontentloaded")
    if page.locator('input[type="password"]:visible').count() == 0:
        print("IDEIS: форма входа не найдена (возможно, уже вошёл)")
        return
    user = page.locator(
        '#username, input[name="username"], input[type="email"]:visible, input[type="text"]:visible'
    ).first
    user.fill(I_LOGIN)
    page.locator('input[type="password"]:visible').first.fill(I_PASS)
    page.keyboard.press("Enter")


def word_online(page):
    if MS_EMAIL and MS_PASS:
        try:
            page.goto("https://login.live.com/")
            page.wait_for_selector('input[type="email"]', timeout=10000)
            page.fill('input[type="email"]', MS_EMAIL)
            page.keyboard.press("Enter")
            page.wait_for_selector('input[type="password"]', state="visible", timeout=20000)
            page.fill('input[type="password"]', MS_PASS)
            page.keyboard.press("Enter")
            try:
                page.click("#idBtn_Back", timeout=8000)  # "Оставаться в системе?" -> Нет
            except Exception:
                pass
        except Exception:
            print("Microsoft: автологин не сработал, войди вручную")
    page.goto("https://www.office.com/launch/word")


def launch(p):
    args = ["--start-maximized", "--disable-blink-features=AutomationControlled"]
    # Edge есть в любой Windows 10/11, скачивать браузер не нужно
    for channel in ("msedge", "chrome"):
        try:
            return p.chromium.launch(
                channel=channel, headless=False, args=args,
                ignore_default_args=["--enable-automation"],
            )
        except Exception:
            continue
    raise RuntimeError("Не найден Edge или Chrome")


with sync_playwright() as p:
    browser = launch(p)
    ctx = browser.new_context(no_viewport=True)  # чистая сессия, как инкогнито

    page = ctx.new_page()
    google_login(page)
    page.goto("https://gemini.google.com/app")

    ideis = ctx.new_page()
    ideis_login(ideis)

    word = ctx.new_page()
    word_online(word)

    print("Готово. Закрой браузер, когда закончишь.")
    try:
        while browser.is_connected() and ctx.pages:
            time.sleep(1)
    except Exception:
        pass
