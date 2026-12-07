document.querySelector('#app').textContent = `Built ${import.meta.env.MODE} at ${new Date().toISOString()}`;
import './does-not-exist.js';
