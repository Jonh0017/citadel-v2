'use strict';

const q = new URLSearchParams(location.search);
const home = q.get('u') || '';
const error = q.get('e') || '';

document.getElementById('reason').textContent = /CERT/.test(error)
  ? 'O certificado do servidor não é confiável. No modo de teste, abra uma vez pelo ícone Citadel do menu Iniciar do PC do servidor: ele pergunta se pode confiar.'
  : 'O servidor não respondeu. Confira se a sua internet está funcionando; se estiver, o servidor do Citadel pode estar desligado — avise o ADM Master.';
document.getElementById('detail').textContent = error;
document.getElementById('retry').addEventListener('click', () => {
  if (home.startsWith('https://')) location.href = home;
});
