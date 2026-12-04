'use strict';

const grid = document.getElementById('grid');
const share = document.getElementById('share');
const audio = document.getElementById('audio');
const audioRow = document.getElementById('audio-row');
const tabs = { screen: document.getElementById('tab-screen'), window: document.getElementById('tab-window') };
let items = [];
let kind = 'screen';
let selected = null;

function label(item) {
  if (item.kind !== 'screen') return item.name;
  return item.name.replace(/^Entire screen$/i, 'Tela inteira').replace(/^Screen (\d+)$/i, 'Tela $1');
}

function render() {
  grid.replaceChildren();
  const list = items.filter((i) => i.kind === kind);
  if (!list.length) {
    const p = document.createElement('p');
    p.className = 'empty';
    p.textContent = kind === 'screen' ? 'Nenhuma tela encontrada.' : 'Nenhuma janela aberta para compartilhar.';
    grid.append(p);
  }
  for (const item of list) {
    const card = document.createElement('button');
    card.type = 'button';
    card.className = 'card';
    card.setAttribute('aria-pressed', String(item.id === selected));
    const frame = document.createElement('span');
    frame.className = 'thumb';
    if (item.thumb) {
      const img = document.createElement('img');
      img.src = item.thumb;
      img.alt = '';
      frame.append(img);
    }
    const name = document.createElement('span');
    name.className = 'name';
    if (item.icon) {
      const icon = document.createElement('img');
      icon.src = item.icon;
      icon.alt = '';
      name.append(icon);
    }
    name.append(document.createTextNode(label(item)));
    card.append(frame, name);
    card.addEventListener('click', () => select(item.id));
    card.addEventListener('dblclick', () => {
      select(item.id);
      confirm();
    });
    grid.append(card);
  }
  for (const [k, el] of Object.entries(tabs)) el.setAttribute('aria-selected', String(k === kind));
  share.disabled = !selected;
}

function select(id) {
  selected = id;
  render();
}

function confirm() {
  if (selected) window.citadelPicker.choose(selected, audio.checked);
}

for (const [k, el] of Object.entries(tabs)) {
  el.addEventListener('click', () => {
    kind = k;
    render();
  });
}
share.addEventListener('click', confirm);
document.getElementById('cancel').addEventListener('click', () => window.citadelPicker.cancel());
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') window.citadelPicker.cancel();
  else if (e.key === 'Enter') confirm();
});

window.citadelPicker.sources().then((data) => {
  items = data.items;
  audioRow.hidden = !data.audioRequested;
  const first = items.find((i) => i.kind === 'screen') || items[0];
  selected = first ? first.id : null;
  if (first) kind = first.kind;
  render();
});
