import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source = fs.readFileSync('app/javascript/shop_card_sliders.js', 'utf8');
function events() {
  const listeners = new Map();
  return { listeners, addEventListener(type, fn) { if (!listeners.has(type)) listeners.set(type, new Set()); listeners.get(type).add(fn); },
    removeEventListener(type, fn) { listeners.get(type)?.delete(fn); },
    emit(type) { for (const fn of [...(listeners.get(type) || [])]) fn(); } };
}
function slider() {
  const el = { ...events(), dataset: {}, children: [], scrollLeft: 0, clientWidth: 320,
    closest: () => null, querySelectorAll: () => el.children.filter(n => n.dataset.sliderClone === 'true'),
    appendChild(n) { el.children.push(n); }, insertBefore(n, before) { el.children.splice(el.children.indexOf(before), 0, n); },
    removeAttribute(name) { delete el.dataset[name === 'data-loop-bound' ? 'loopBound' : 'cloned']; } };
  const node = () => ({ dataset: {}, cloneNode: node, remove() { el.children.splice(el.children.indexOf(this), 1); } });
  el.children = [node(), node()]; return el;
}
test('Turbo visits do not accumulate document hooks or retain old slider resize handlers', () => {
  let current = slider();
  const document = { ...events(), querySelectorAll: () => [current] };
  const window = { ...events(), clearTimeout() {}, setTimeout() {} };
  const context = vm.createContext({ document, window, requestAnimationFrame: fn => fn() });
  for (let visit = 0; visit < 5; visit++) {
    vm.runInContext(source, context);
    document.emit('turbo:load');
    assert.equal(current.children.length, 4);
    assert.equal(window.listeners.get('resize').size, 1);
    assert.equal(document.listeners.get('turbo:load').size, 1);
    assert.equal(document.listeners.get('turbo:before-cache').size, 1);
    document.emit('turbo:before-cache');
    assert.equal(window.listeners.get('resize').size, 0);
    assert.equal(current.children.length, 2);
    assert.equal(current.dataset.loopBound, undefined);
    current = slider();
  }
});
