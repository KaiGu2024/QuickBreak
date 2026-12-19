const install = document.getElementById('install');
if ('serviceWorker' in navigator && location.protocol !== 'file:') {
  navigator.serviceWorker.register('./sw.js').catch(console.warn);
}
let installPrompt;
window.addEventListener('beforeinstallprompt', event => {
  event.preventDefault();
  installPrompt = event;
});
install.onclick = async () => {
  if (!installPrompt) return document.getElementById('instructions').showModal();
  await installPrompt.prompt();
  installPrompt = null;
};
function installed() { install.hidden = true; }
if (matchMedia('(display-mode: standalone)').matches) installed();
window.addEventListener('appinstalled', installed);
