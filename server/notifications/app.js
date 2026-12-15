"use strict";
const status = document.getElementById("status");
const setup = document.getElementById("setup");
const code = document.getElementById("code");
const enable = document.getElementById("enable");
const disable = document.getElementById("disable");
let registration, key, currentSubscription;
const standalone = matchMedia("(display-mode: standalone)").matches || navigator.standalone === true;
async function api(path, body) {
  const res = await fetch("/v3/web-push/" + path, {cache:"no-store", ...(body ? {method:"POST", headers:{"Content-Type":"application/json"}, body:JSON.stringify(body)} : {})});
  const data = await res.json();
  if (!res.ok) throw new Error(typeof data.detail === "string" ? data.detail : "Ошибка сервера");
  return data;
}
function bytes(value) {
  const raw = atob(value.replace(/-/g,"+").replace(/_/g,"/") + "=".repeat((4-value.length%4)%4));
  return Uint8Array.from(raw, c => c.charCodeAt(0));
}
function info(sub) {
  const obj = sub.toJSON();
  return {endpoint:obj.endpoint, p256dh:obj.keys.p256dh, auth:obj.keys.auth};
}
async function refresh() {
  const sub = await registration.pushManager.getSubscription();
  currentSubscription = sub;
  if (sub && Notification.permission === "granted" && (await api("status", info(sub))).linked) {
    status.textContent = "Уведомления включены.";
    setup.hidden = true; disable.hidden = false;
  } else {
    status.textContent = "Скопируйте одноразовый код в приложении и вставьте сюда.";
    setup.hidden = false; disable.hidden = !sub;
  }
}
async function start() {
  if (!standalone) {
    status.textContent = "Откройте в Safari, нажмите «Поделиться» → «На экран Домой». Затем откройте новый значок.";
    return;
  }
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
    status.textContent = "Нужен iPhone с iOS 16.4 или новее.";
    return;
  }
  const config = await api("config");
  if (!config.configured) { status.textContent = "Сервис уведомлений пока не настроен."; return; }
  key = bytes(config.public_key);
  await navigator.serviceWorker.register("/notifications/sw.js", {scope:"/notifications/"});
  registration = await navigator.serviceWorker.ready;
  await refresh();
}
setup.addEventListener("submit", async event => {
  event.preventDefault();
  const ticket = code.value.trim();
  if (!/^[A-Za-z0-9_-]{32}$/.test(ticket)) { status.textContent = "Вставьте полный код из приложения."; return; }
  enable.disabled = true;
  try {
    // Must run in the user's direct gesture on iOS.
    const sub = currentSubscription || await registration.pushManager.subscribe({userVisibleOnly:true, applicationServerKey:key});
    if (Notification.permission !== "granted") throw new Error("Разрешите уведомления в настройках iPhone.");
    await api("subscribe", {...info(sub), code:ticket});
    code.value = "";
    await refresh();
  } catch (error) { status.textContent = error.message || "Не удалось включить уведомления."; }
  finally { enable.disabled = false; }
});
disable.addEventListener("click", async () => {
  disable.disabled = true;
  try {
    const sub = await registration.pushManager.getSubscription();
    if (sub) { await api("unsubscribe", info(sub)); await sub.unsubscribe(); }
    await refresh();
  } catch (error) { status.textContent = error.message || "Не удалось отключить уведомления."; }
  finally { disable.disabled = false; }
});
start().catch(error => { status.textContent = error.message || "Сервис временно недоступен."; });
