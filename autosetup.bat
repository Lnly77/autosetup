@echo off
chcp 65001 >nul
set PYTHONIOENCODING=utf-8

rem ===== ДАННЫЕ (ENV): для GitHub оставь пустыми, скрипт спросит их при запуске =====
rem Если в пароле есть знак %, пиши его дважды: %%
set "GOOGLE_EMAIL="
set "GOOGLE_PASSWORD="
set "IDEIS_LOGIN="
set "IDEIS_PASSWORD="
rem =========================================================================

if not defined GOOGLE_EMAIL set /p "GOOGLE_EMAIL=Google email: "
if not defined GOOGLE_PASSWORD set /p "GOOGLE_PASSWORD=Google password: "
if not defined IDEIS_LOGIN set /p "IDEIS_LOGIN=IDEIS login: "
if not defined IDEIS_PASSWORD set /p "IDEIS_PASSWORD=IDEIS password: "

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


def google_login(page):
    if not (G_EMAIL and G_PASS):
        print("Google: данные не заполнены, пропускаю")
        return

    page.goto("https://accounts.google.com/signin?hl=ru")
    try:
        # Ищем поле почты по всем возможным селекторам (id, name, type)
        email_input = page.wait_for_selector(
            'input#identifierId:visible, input[name="identifier"]:visible, input[type="email"]:visible',
            timeout=15000,
        )
    except Exception:
        print("Google: поле ввода почты не найдено (возможно, уже залогинен)")
        return

    email_input.fill(G_EMAIL)
    next_btn = page.locator('#identifierNext button:visible, button:has-text("Далее"):visible, button:has-text("Next"):visible').first
    if next_btn.count() > 0:
        next_btn.click()
    else:
        page.keyboard.press("Enter")

    try:
        pass_input = page.wait_for_selector(
            'input[name="Passwd"]:visible, input[type="password"]:visible',
            timeout=30000,
        )
        pass_input.fill(G_PASS)
        pass_next = page.locator('#passwordNext button:visible, button:has-text("Далее"):visible, button:has-text("Next"):visible').first
        if pass_next.count() > 0:
            pass_next.click()
        else:
            page.keyboard.press("Enter")
    except Exception:
        print("Google: поле пароля не появилось, проверь вручную")
        return

    try:
        # при 2FA/капче у тебя 2 минуты сделать это вручную
        page.wait_for_url(
            lambda u: "accounts.google.com/signin" not in u and "challenge" not in u,
            timeout=120000,
        )
        print("Google: вход выполнен!")
    except Exception:
        print("Google: проверь вход вручную")


def ideis_login(page):
    page.goto("https://elearning.ideis.pl/")
    if not (I_LOGIN and I_PASS):
        print("IDEIS: данные не заполнены, пропускаю вход")
        return

    page.wait_for_load_state("domcontentloaded")

    # 1. Нажимаем на видимую кнопку входа в шапке IDEIS
    login_btn = page.locator(
        'a.loginbtn[data-id="login"]:visible, a.tool-login:visible, a[aria-label="Zaloguj się"]:visible'
    ).first
    if login_btn.count() > 0:
        login_btn.click()

    # 2. Вводим логин Microsoft
    try:
        email_input = page.wait_for_selector(
            'input[type="email"]:visible, input[name="loginfmt"]:visible',
            timeout=15000,
        )
    except Exception:
        print("IDEIS: поле ввода почты Microsoft не найдено (возможно, уже вошёл)")
        return

    email_input.fill(I_LOGIN)
    next_btn = page.locator('#idSIButton9:visible, input[type="submit"]:visible').first
    if next_btn.count() > 0:
        next_btn.click()
    else:
        page.keyboard.press("Enter")

    # 3. Вводим пароль Microsoft
    try:
        pass_input = page.wait_for_selector(
            'input[type="password"]:visible, input[name="passwd"]:visible',
            timeout=15000,
        )
        pass_input.fill(I_PASS)
        submit_btn = page.locator('#idSIButton9:visible, input[type="submit"]:visible').first
        if submit_btn.count() > 0:
            submit_btn.click()
        else:
            page.keyboard.press("Enter")
    except Exception:
        print("IDEIS: поле пароля не появилось, проверь вручную")
        return

    print("IDEIS: подтверди 2FA на телефоне (у тебя есть 2 минуты)...")

    # 4. Ждём подтверждения 2FA: как только появится окно "Chcesz, aby Cię nie wylogowywać?" — жмём "Nie" (#idBtn_Back)
    deadline = time.time() + 120
    while time.time() < deadline:
        if "elearning.ideis.pl" in page.url and "login" not in page.url:
            print("IDEIS: вход выполнен!")
            return

        no_btn = page.locator("#idBtn_Back:visible")
        if no_btn.count() > 0:
            no_btn.click()
            try:
                page.wait_for_url(
                    lambda u: "elearning.ideis.pl" in u and "login" not in u,
                    timeout=20000,
                )
                print("IDEIS: вход выполнен!")
            except Exception:
                pass
            return

        time.sleep(0.5)

    print("IDEIS: время ожидания 2FA истекло, проверь вход вручную")


def word_online(page):
    # Открываем Word Online — подхватится университетский аккаунт Microsoft из IDEIS
    page.goto("https://www.office.com/launch/word")


def launch(p):
    args = ["--start-maximized", "--disable-blink-features=AutomationControlled"]
    for channel in ("msedge", "chrome"):
        try:
            return p.chromium.launch(
                channel=channel,
                headless=False,
                args=args,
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
