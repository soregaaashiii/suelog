import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

function builder(unknown) {
  const source = readFileSync(new URL('../../app/javascript/controllers/hours_builder_controller.js', import.meta.url), 'utf8')
    .replace('import { Controller } from "@hotwired/stimulus"', 'class Controller {}')
    .replace('export default class', 'globalThis.Builder = class');
  const context = vm.createContext({ Option: class { constructor(text, value) { this.text = text; this.value = value; } } });
  vm.runInContext(source, context);
  const controller = new context.Builder();
  const controls = {
    'span': {textContent:'月'},
    '[data-hours-open]': {checked:true},
    '[data-hours-start1]': {value:'11:00', options:[{value:'11:00'}, {value:'11:30'}]},
    '[data-hours-end1]': {value:'21:00', options:[{value:'21:00'}, {value:'00:00'}]},
    '[data-smoking-same]': {checked:!unknown},
    '[data-smoking-start]': {value:'', options:[]},
    '[data-smoking-end]': {value:'', options:[]}
  };
  const row = {dataset:{smokingHoursUnknown:String(unknown)}, querySelector:s=>controls[s]};
  controller.element = {querySelectorAll:()=>[row]};
  controller.openingText = {value:''};
  return {controller, controls, row};
}

test('initialization and unrelated changes preserve unknown smoking hours', () => {
  const {controller, controls, row} = builder(true);
  controller.applyLineToRow(row, '月 11:00-21:00');
  assert.equal(controls['[data-smoking-same]'].checked, false);
  assert.equal(controls['[data-smoking-start]'].value, '');
  controller.rebuild();
  assert.equal(controller.openingText.value, '月 11:00-21:00（喫煙可：時間未設定）');
  controller.applyLineToRow(row, controller.openingText.value);
  assert.equal(controls['[data-smoking-same]'].checked, false);
});

test('regular unrestricted schedules retain the existing same-hours default', () => {
  const {controller, controls, row} = builder(false);
  controller.applyLineToRow(row, '月 11:00-21:00');
  assert.equal(controls['[data-smoking-same]'].checked, true);
  controller.rebuild();
  assert.equal(controller.openingText.value, '月 11:00-21:00');
});

test('parsed smoking schedule survives initialization without an opening-hours suffix', () => {
  const {controller, controls, row} = builder(false);
  controls['[data-smoking-same]'].checked = false;
  controls['[data-smoking-start]'].value = '13:00';
  controls['[data-smoking-end]'].value = '00:00';
  controls['[data-smoking-hours-configured]'] = {dataset:{smokingHoursConfigured:'true'}};
  controller.applyLineToRow(row, '月 11:30-00:00');
  assert.equal(controls['[data-smoking-same]'].checked, false);
  controller.rebuild();
  assert.match(controller.openingText.value, /（喫煙可：13:00-00:00）/);
});

test('rebuilding preserves the second smoking interval across a lunch ban', () => {
  const {controller, controls, row} = builder(false);
  controls['[data-smoking-same]'].checked = false;
  controls['[data-smoking-start]'].value = '10:30';
  controls['[data-smoking-end]'].value = '11:30';
  row.dataset.extraSmokingRanges = '14:00-20:45';
  controller.rebuild();
  assert.match(controller.openingText.value, /喫煙可：10:30-11:30, 14:00-20:45/);
});

 test('whole-day ban remains distinct from unknown and keeps business hours', () => {
  const {controller, controls, row} = builder(false);
  controls['[data-smoking-nonsmoking]'] = {checked:true};
  controller.smokingText = {value:''};
  controller.applyLineToRow(row, '月 11:00-21:00');
  assert.equal(controls['[data-smoking-nonsmoking]'].checked, true);
  controller.rebuild();
  assert.equal(controller.smokingText.value, '月 喫煙不可');
  assert.equal(controls['[data-hours-open]'].checked, true);
  assert.match(controller.openingText.value, /終日禁煙/);
  controls['[data-smoking-nonsmoking]'].checked = false;
  controls['[data-smoking-same]'].checked = false;
  controller.rebuild();
  assert.equal(controller.smokingText.value, '月 時間未設定');
});

function copyFixture() {
  const first = builder(false);
  const other = builder(true);
  const third = builder(false);
  const all = [first, other, third];
  all.forEach(({ row, controls }, index) => {
    controls.span.textContent = ['月', '火', '水'][index];
    for (const selector of ['[data-hours-start2]', '[data-hours-end2]']) controls[selector] = {value:'', options:[]};
    controls['[data-smoking-nonsmoking]'] = {checked:false};
    Object.entries(controls).forEach(([selector, field]) => {
      if (selector === 'span') return;
      field.type = 'checked' in field ? 'checkbox' : 'select-one';
      if (field.options) field.add = option => field.options.push(option);
    });
    row.closest = () => row;
  });
  const buttons = all.map(() => ({disabled:true}));
  const status = {textContent:''};
  const controller = first.controller;
  controller.element = {
    querySelectorAll: selector => selector === '[data-hours-row]' ? all.map(x => x.row) : buttons,
    querySelector: () => status
  };
  controller.holidayText = {value:''};
  controller.closedText = {value:''};
  controller.smokingText = {value:''};
  const click = row => ({currentTarget:row});
  return {controller, all, buttons, status, click};
}

test('copy is a snapshot and paste updates only the selected day including custom times and last orders', () => {
  const {controller, all:[source, destination, untouched], buttons, status, click} = copyFixture();
  source.controls['[data-hours-start1]'].value = '11:10';
  source.controls['[data-hours-start2]'].value = '17:30';
  source.controls['[data-hours-end2]'].value = '00:00';
  source.controls['[data-smoking-same]'].checked = false;
  source.controls['[data-smoking-start]'].value = '15:00';
  source.controls['[data-smoking-end]'].value = '00:00';
  Object.assign(source.row.dataset, {lastOrder1:'14:10', lastOrder2:'23:30', extraSmokingRanges:'', smokingHoursUnknown:''});
  controller.copyHours(click(source.row));
  assert.ok(buttons.every(button => !button.disabled));
  assert.equal(controller.openingText.value, '');
  source.controls['[data-hours-start1]'].value = '12:00';
  controller.pasteHours(click(destination.row));
  assert.equal(destination.controls['[data-hours-start1]'].value, '11:10');
  assert.ok(destination.controls['[data-hours-start1]'].options.some(option => option.value === '11:10'));
  assert.equal(destination.controls['[data-hours-end2]'].value, '00:00');
  assert.equal(destination.row.dataset.lastOrder2, '23:30');
  assert.equal(destination.controls['[data-smoking-same]'].checked, false);
  assert.match(controller.openingText.value, /火 11:10-21:00（L.O. 14:10）, 17:30-00:00（L.O. 23:30）（喫煙可：15:00-00:00）/);
  assert.equal(untouched.controls['[data-hours-start1]'].value, '11:00');
  assert.match(status.textContent, /火に月/);
  controller.pasteHours(click(untouched.row));
  assert.equal(untouched.controls['[data-hours-start1]'].value, '11:10');
});

test('paste clears old times and metadata, and safely does nothing before copying', () => {
  const {controller, all:[source, destination], buttons, click} = copyFixture();
  controller.updatePasteButtons();
  assert.ok(buttons.every(button => button.disabled));
  controller.pasteHours(click(destination.row));
  assert.equal(destination.controls['[data-hours-start1]'].value, '11:00');
  source.controls['[data-hours-open]'].checked = false;
  source.controls['[data-hours-start1]'].value = '';
  source.controls['[data-smoking-same]'].checked = false;
  source.row.dataset.smokingHoursUnknown = 'true';
  destination.row.dataset.lastOrder1 = '20:30';
  destination.row.dataset.extraSmokingRanges = '18:00-21:00';
  controller.copyHours(click(source.row));
  controller.pasteHours(click(destination.row));
  assert.equal(destination.controls['[data-hours-open]'].checked, false);
  assert.equal(destination.controls['[data-hours-start1]'].value, '');
  assert.equal(destination.row.dataset.lastOrder1, '');
  assert.equal(destination.row.dataset.extraSmokingRanges, '');
  assert.equal(destination.row.dataset.smokingHoursUnknown, 'true');
  assert.match(controller.closedText.value, /火/);
});

test('apply to other days copies smoking restrictions without replacing the clipboard', () => {
  const {controller, all:[source, destination, third], click} = copyFixture();
  controller.copyHours(click(source.row));
  destination.controls['[data-smoking-nonsmoking]'].checked = true;
  destination.controls['[data-smoking-same]'].checked = false;
  destination.row.dataset.extraSmokingRanges = '19:00-21:00';
  controller.copyHoursToAll(destination.row);
  assert.equal(source.controls['[data-smoking-nonsmoking]'].checked, true);
  assert.equal(third.row.dataset.extraSmokingRanges, '19:00-21:00');
  assert.match(controller.smokingText.value, /水 喫煙不可/);
  controller.pasteHours(click(destination.row));
  assert.equal(destination.controls['[data-smoking-nonsmoking]'].checked, false);
  assert.equal(destination.controls['[data-smoking-same]'].checked, true);
});

test('holiday regular-day choice roundtrips and does not mark holiday closed', () => {
  const {controller, controls, row} = builder(false);
  controls.span.textContent = '祝日';
  controls['[data-hours-regular]'] = {type:'checkbox', checked:true};
  controller.closedText = {value:''};
  controller.holidayText = {value:'祝日 11:00-21:00'};
  controller.openingText.value = '祝日 通常の曜日と同じ';
  controller.applyExistingTextToUi();
  assert.equal(controls['[data-hours-regular]'].checked, true);
  assert.equal(controls['[data-hours-start1]'].disabled, true);
  controller.rebuild();
  assert.equal(controller.openingText.value, '祝日 通常の曜日と同じ');
  assert.doesNotMatch(controller.closedText.value, /祝日/);
  assert.equal(controller.holidayText.value, '');
  controls['[data-hours-regular]'].checked = false;
  controller.rebuild();
  assert.equal(controls['[data-hours-start1]'].disabled, false);
  assert.doesNotMatch(controller.openingText.value, /通常の曜日と同じ/);
});

test('regular-day copy affects holiday rows only and explicit hours can replace it', () => {
  const {controller, all:[source, destination, weekday], click} = copyFixture();
  source.controls.span.textContent = '祝日';
  destination.controls.span.textContent = '祝前';
  source.controls['[data-hours-regular]'] = {type:'checkbox', checked:true};
  destination.controls['[data-hours-regular]'] = {type:'checkbox', checked:false};
  const before = weekday.controls['[data-hours-start1]'].value;
  controller.copyHours(click(source.row));
  controller.pasteHours(click(destination.row));
  assert.equal(destination.controls['[data-hours-regular]'].checked, true);
  controller.pasteHours(click(weekday.row));
  assert.equal(weekday.controls['[data-hours-start1]'].value, before);
  controller.copyHoursToAll(source.row);
  assert.equal(weekday.controls['[data-hours-start1]'].value, before);
  controller.copyHours(click(weekday.row));
  controller.pasteHours(click(destination.row));
  assert.equal(destination.controls['[data-hours-regular]'].checked, false);
});
