self.addEventListener("push", event => {
  let payload = {};
  try { payload = event.data ? event.data.json() : {}; } catch (_) {}
  const title = typeof payload.title === "string" ? payload.title : "Класс+";
  const body = typeof payload.body === "string" ? payload.body : "Новое сообщение";
  event.waitUntil(self.registration.showNotification(title, {body, icon:"/notifications/icon.png"}));
});
self.addEventListener("notificationclick", event => {
  event.notification.close();
  event.waitUntil(self.clients.openWindow(new URL("/notifications/open", self.location.origin).href));
});
