# Отправка кодов без домена на Render Free

## Сначала обновить сервер

На 16.12.2026 `https://classplus-api.onrender.com/health` возвращает версию 2.2.0. В ней нет API почтовых кодов. **Сначала сделайте резервную копию БД** по EXTERNAL-SERVICES.md. Не удаляйте существующий сервис, диск или переменные; бесплатная файловая система Render не гарантирует сохранность SQLite при деплое.

Подключите исходники сервера из SNAPLIK111/ClassPlus-Native, ветка classplus-3-test. Если текущий Render привязан к другому репозиторию, сначала проверьте настройки Source и переноса без удаления данных. Root Directory: server; Build Command: pip install -r requirements.txt; Start Command: uvicorn app:app --host 0.0.0.0 --port $PORT.

## Бесплатная отправка через HTTPS

Render Free блокирует SMTP 25, 465, 587: https://render.com/docs/free. Вместо этого используйте Google Apps Script: https://script.google.com/.

1. В своём отдельном Gmail аккаунте откройте Apps Script, создайте проект ClassPlus Mail и замените содержимое Code.gs кодом из tools/google-mail-relay.gs.
2. В Project Settings → Script Properties добавьте CLASSPLUS_MAIL_TOKEN — случайную строку не менее 32 символов. Сгенерируйте её приватно, например PowerShell: `[guid]::NewGuid().ToString("N") + [guid]::NewGuid().ToString("N")`.
3. Deploy → New deployment → Web app → Execute as Me → Who has access: Anyone. Потребуется авторизация разрешения MailApp. Публичный URL защищён отдельным секретом; скрипт может отправлять только фиксированный шаблон кода, не произвольное письмо. Никому не передавайте токен.
4. Скопируйте URL, заканчивающийся /exec. В Render Environment добавьте:
   - MAIL_PROVIDER=google_script
   - GOOGLE_MAIL_URL — URL веб-приложения.
   - GOOGLE_MAIL_TOKEN — тот же секрет CLASSPLUS_MAIL_TOKEN.
   - EMAIL_CODE_SECRET — **другой** случайный секрет минимум 32 символа. Если он уже настроен, не меняйте.
5. Сохраните изменения и дождитесь деплоя после резервного копирования. Проверьте /health: version 3.0.0, messenger_v3=true, email=true. Это проверяет конфигурацию, но не гарантирует доставку. В приложении запросите код на собственную почту и проверьте вход. Google квоты: https://developers.google.com/apps-script/guides/services/quotas. Пароль приложения Gmail не нужен; отозовите раскрытый ранее пароль.

## Если Render на платном тарифе, поддерживается SMTP

MAIL_PROVIDER=smtp, SMTP_HOST=smtp.gmail.com, SMTP_PORT=587 (или 465), SMTP_USER, SMTP_PASSWORD, EMAIL_CODE_SECRET. TLS обязателен. На бесплатном Render не заработает. Не публикуйте секреты.

Resend остаётся поддержан: MAIL_PROVIDER=resend, RESEND_API_KEY, MAIL_FROM, EMAIL_CODE_SECRET. Без явного MAIL_PROVIDER выбор: Google Script, Resend, SMTP (по наличию полных настроек).
