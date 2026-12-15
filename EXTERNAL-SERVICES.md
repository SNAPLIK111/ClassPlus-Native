# Класс+ 3.0: безопасное обновление и внешние сервисы

## 1. Сначала сохранение базы, потом обновление Render

Сохраняйте текущий сервис classplus-api: https://classplus-api.onrender.com.
Репозиторий сервера — тот, который **уже** подключён к Render (на старых скриншотах SNAPLIK111/-1).
Архив сервера распаковывается в корень этого репозитория; файлы входят в server/.
Build Command и Start Command оставьте рабочими. При Root Directory=server:
`pip install -r requirements.txt`; `uvicorn app:app --host 0.0.0.0 --port $PORT`.

**Не запускайте деплой, пока не сделали резервную копию реальной базы.**
Существующий CLASSPLUS_DB и существующий диск сохраняются. Render Free с временной файловой системой не гарантирует сохранность базы даже при обычном перезапуске.
Если база временная, сначала экспортируйте её текущим способом доступа к серверу и перенесите в постоянное хранилище; при отсутствии доступа к файлу гарантировать сохранение нельзя. Не создавайте пустую БД как замену.
При доступе к файловой системе используйте SQLite Backup API:
`python backup_db.py /путь/к/существующей.sqlite3 /путь/к/резервной.sqlite3`
(скрипт лежит в server; копию сохраните вне сервиса). Не копируйте только основной файл открытой WAL-базы.

После сохранения данных настройте постоянный диск Render, если он ещё отсутствует. CLASSPLUS_DB должен указывать на реально существующий перенесённый файл в каталоге, который переживает деплой. Платный диск или другое постоянное хранилище может потребовать оплаты. У этой версии SQLite, не PostgreSQL: нельзя просто заменить путь на PostgreSQL URL.
Миграция при старте делает ADD COLUMN/CREATE TABLE IF NOT EXISTS; старые ID, хэши паролей, роли, личные сообщения и группы сохраняются. Старые аккаунты входят по прежнему логину и паролю, после входа можно привязать почту.
Проверьте `https://classplus-api.onrender.com/health`: version 3.0.0, messenger_v3=true.
Не меняйте OWNER_LOGIN/OWNER_PASSWORD/MODERATOR_LOGIN/MODERATOR_PASSWORD; ранее созданные роли не сбрасываются. Не отправляйте секреты в GitHub, чат или клиент.

## 2. Email: регистрация и восстановление

Resend: https://resend.com/domains — подтвердите свой домен и настройте отправителя. В Render Environment:
- RESEND_API_KEY — ключ отправки.
- MAIL_FROM — адрес с подтверждённого домена.
- EMAIL_CODE_SECRET — случайная строка минимум 32 символа.
- ALLOW_LEGACY_REGISTER — не устанавливать (по умолчанию регистрация без email отключена).

Сервер отправляет настоящий одноразовый код с ограничением попыток и срока. Без настроенного отправителя регистрация и восстановление честно возвращают 503; прежний вход работает. Для старого аккаунта войдите и выберите «Привязать почту» в настройках конфиденциальности. Смена/восстановление непривязанной почты не реализованы автоматически.

## 3. Звонки через WebRTC

LiveKit Cloud: https://cloud.livekit.io/ — создайте проект и включите TURN в выбранной конфигурации (LiveKit Cloud управляет TURN). При самостоятельном хостинге настройте доступный медиасервер LiveKit, TURN/TLS, UDP-порты и сертификаты по официальной документации.
Render Environment:
- LIVEKIT_URL — адрес wss://... проекта.
- LIVEKIT_API_KEY — серверный API key.
- LIVEKIT_API_SECRET — серверный API secret.

Render выдаёт короткоживущие JWT только участникам подтверждённой комнаты; медиа обрабатывается нативными SDK напрямую через LiveKit.
Требуются два реальных телефона, разрешения на камеру/микрофон и тест через разные сети. Групповые звонки используют SFU. Не обещается фоновый VoIP/CallKit, системный интерфейс входящего звонка либо E2EE.

## 4. Push Android

Firebase Console: https://console.firebase.google.com/ — Android app с package ID app.classplus.nativeapp.
В GitHub, клиентский репозиторий → Settings → Secrets and variables → Actions → Variables:
- FCM_APP_ID
- FCM_API_KEY
- FCM_SENDER_ID
- FCM_PROJECT_ID
(значения из google-services.json; web/client config не является серверным ключом).

В Render: FCM_SERVICE_ACCOUNT_JSON (сервисный аккаунт с разрешением отправки FCM HTTP v1; секрет, не включать в клиент). Пересоберите APK; включите push в настройках конфиденциальности и разрешите уведомления Android. Без регистрации устройства доставка невозможна.

## 5. Push iPhone

Apple Developer: https://developer.apple.com/account/ — App ID app.classplus.native, Push Notifications capability, APNs key и соответствующий provisioning profile.
В Render: APNS_KEY (содержимое .p8 с переносами строк), APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC=app.classplus.native, APNS_SANDBOX=1 для development APNs; иначе production.
Файл ios/Push.entitlements показывает development entitlement. При подписании через Xcode/CI добавить capability, использовать профиль с соответствующим entitlement, задать CODE_SIGN_ENTITLEMENTS=Push.entitlements и убрать CODE_SIGNING_ALLOWED=NO в режиме подписанной сборки. Production entitlement и APNS_SANDBOX должны соответствовать профилю. Обычная unsigned IPA не гарантирует APNs после sideload. Сборка требует действующей подписи для установки.
В настройках чатов включите уведомления.

## 6. Проверка мобильной сборки

В клиентском репозитории ClassPlus-Native создайте тестовую ветку (например, classplus-3-test), распакуйте клиентский ZIP с заменой файлов, сохраните .git, сделайте Commit и Push/Publish branch.
Actions → ClassPlus - NATIVE (Swift + Kotlin) → Run workflow → выберите эту ветку и platform=both.
Workflow сначала проверяет сервер, затем собирает оба приложения и проверяет отсутствие движков интерфейса. Артефакты: ClassPlus-NATIVE-3.0-iPhone (unsigned IPA), ClassPlus-NATIVE-3.0-Android (тестовый APK). Для обновления Android без удаления данных нужна прежняя подпись. Подпись iOS сохраняйте прежней.
Отдельно проверьте регистрацию, 2 аккаунта на разных ОС, вложения, старые диалоги, канал, группу, звонки через разные сети, фоновые push, SMS, и работу остальных разделов.
