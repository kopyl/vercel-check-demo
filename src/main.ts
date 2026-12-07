const app = document.querySelector<HTMLDivElement>('#app');
if (app) app.textContent = `Built ${import.meta.env.MODE} at ${new Date().toISOString()}`;
