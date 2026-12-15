// Deploy as a web app: execute as Me; access Anyone. Set the private
// Script Property CLASSPLUS_MAIL_TOKEN to the same random token as Render.
function reply(ok) {
  return ContentService.createTextOutput(JSON.stringify({ok:ok}))
    .setMimeType(ContentService.MimeType.JSON);
}
function equalToken(a,b) {
  if(typeof a !== 'string' || typeof b !== 'string' || b.length < 32 || a.length !== b.length) return false;
  let diff=0;
  for(let i=0;i<b.length;i++) diff |= a.charCodeAt(i)^b.charCodeAt(i);
  return diff===0;
}
function doPost(e) {
  try {
    if(!e || !e.postData || e.postData.contents.length>2048) return reply(false);
    const data=JSON.parse(e.postData.contents);
    const secret=PropertiesService.getScriptProperties().getProperty('CLASSPLUS_MAIL_TOKEN');
    if(!equalToken(data.token,secret)) return reply(false);
    const address=data.email;
    if(typeof address!=='string' || address.length>254 ||
       !/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,63}$/.test(address) ||
       typeof data.code!=='string' || !/^\d{6}$/.test(data.code)) return reply(false);
    if(MailApp.getRemainingDailyQuota()<1) return reply(false);
    MailApp.sendEmail({to:address,subject:'Класс+ — код подтверждения',
      body:'Ваш код: '+data.code+'. Действителен 10 минут. Никому его не сообщайте.',
      name:'Класс+'});
    return reply(true);
  } catch(err) {
    return reply(false);
  }
}
