// Runs assets/web/dsh_web_brand.js against a small DOM model (node, no DOM
// library) shaped like the rc4 DSH Web sidebar, hero, title and the first-run
// preview modal, then rewrites the tree the way React does (rerender, route
// change) and reports what the brand injection did. Used by
// test/web/web_brand_test.dart.
//
//   node brand_harness.mjs <dsh_web_brand.js> [logo data URI]
import fs from 'node:fs';
import vm from 'node:vm';

const [scriptPath, logoArg] = process.argv.slice(2);
const source = fs.readFileSync(scriptPath, 'utf8');
const LOGO = logoArg ?? 'data:image/png;base64,iVBORw0KGgo=';

class MockStyle {
  constructor(owner) {
    this._owner = owner;
    this._p = new Map();
  }
  set cssText(text) {
    const before = JSON.stringify([...this._p]);
    this._p.clear();
    for (const part of String(text).split(';')) {
      const i = part.indexOf(':');
      if (i < 0) continue;
      const name = part.slice(0, i).trim().toLowerCase();
      let value = part.slice(i + 1).trim();
      const important = /!important\s*$/i.test(value);
      if (important) value = value.replace(/!important\s*$/i, '').trim();
      this._p.set(name, { value, important });
    }
    if (JSON.stringify([...this._p]) !== before) queueRecord({ type: 'attributes', target: this._owner });
  }
  setProperty(name, value, priority = '') {
    const old = this._p.get(name.toLowerCase());
    if (old && old.value === String(value) && old.important === (priority === 'important')) return;
    this._p.set(name.toLowerCase(), { value: String(value), important: priority === 'important' });
    queueRecord({ type: 'attributes', target: this._owner });
  }
  get display() {
    return this._p.get('display')?.value ?? '';
  }
  set display(value) {
    this.setProperty('display', value, '');
  }
}

const observers = [];
let callbacks = 0;

function isAncestor(ancestor, node) {
  for (let p = node; p; p = p.parentNode) if (p === ancestor) return true;
  return false;
}

function queueRecord(record) {
  for (const o of observers) {
    if (!o.target) continue;
    const related = record.target === o.target || (o.options.subtree && isAncestor(o.target, record.target));
    if (!related) continue;
    if (record.type === 'characterData' && !o.options.characterData) continue;
    if (record.type === 'childList' && !o.options.childList) continue;
    if (record.type === 'attributes' && !o.options.attributes) continue;
    o.pending.push(record);
    if (!o.scheduled) {
      o.scheduled = true;
      queueMicrotask(() => {
        o.scheduled = false;
        const batch = o.pending;
        o.pending = [];
        if (!batch.length) return;
        callbacks++;
        if (callbacks > 500) throw new Error('mutation observer feedback loop');
        o.cb(batch, o);
      });
    }
  }
}

class MockMutationObserver {
  constructor(cb) {
    this.cb = cb;
    this.target = null;
    this.options = {};
    this.pending = [];
    this.scheduled = false;
  }
  observe(target, options) {
    this.target = target;
    this.options = options ?? {};
    observers.push(this);
  }
  disconnect() {
    this.target = null;
  }
}

class MockNode {
  constructor(type) {
    this.nodeType = type;
    this.parentNode = null;
    this.childNodes = [];
  }
  get firstChild() {
    return this.childNodes.length ? this.childNodes[0] : null;
  }
  get nextSibling() {
    if (!this.parentNode) return null;
    const list = this.parentNode.childNodes;
    return list[list.indexOf(this) + 1] ?? null;
  }
  get textContent() {
    if (this.nodeType === 3) return this.nodeValue;
    return this.childNodes.map((c) => c.textContent).join('');
  }
  set textContent(value) {
    const old = [...this.childNodes];
    for (const c of old) c.parentNode = null;
    this.childNodes = [];
    const added = [];
    if (value !== '') {
      const t = new MockText(value);
      t.parentNode = this;
      this.childNodes.push(t);
      added.push(t);
    }
    if (old.length || added.length) queueRecord({ type: 'childList', target: this, addedNodes: added, removedNodes: old });
  }
  appendChild(node) {
    if (node.parentNode) node.parentNode.removeChild(node);
    node.parentNode = this;
    this.childNodes.push(node);
    queueRecord({ type: 'childList', target: this, addedNodes: [node], removedNodes: [] });
    return node;
  }
  removeChild(node) {
    const i = this.childNodes.indexOf(node);
    if (i < 0) return node;
    this.childNodes.splice(i, 1);
    node.parentNode = null;
    queueRecord({ type: 'childList', target: this, addedNodes: [], removedNodes: [node] });
    return node;
  }
  replaceChildren(...nodes) {
    const old = [...this.childNodes];
    for (const c of old) c.parentNode = null;
    this.childNodes = [];
    for (const c of nodes) {
      c.parentNode = this;
      this.childNodes.push(c);
    }
    queueRecord({ type: 'childList', target: this, addedNodes: [...nodes], removedNodes: old });
  }
}

class MockText extends MockNode {
  constructor(value) {
    super(3);
    this._value = String(value);
  }
  get nodeValue() {
    return this._value;
  }
  set nodeValue(value) {
    value = String(value);
    if (value === this._value) return;
    this._value = value;
    queueRecord({ type: 'characterData', target: this });
  }
}

function matches(node, selector) {
  if (node.nodeType !== 1) return false;
  for (const part of selector.split(',')) {
    const p = part.trim();
    const m = /^\[([\w-]+)\*="([^"]+)"\]$/.exec(p);
    if (m) {
      if ((node.getAttribute(m[1]) ?? '').includes(m[2])) return true;
      continue;
    }
    if (p.startsWith('.') && (node.getAttribute('class') ?? '').split(/\s+/).includes(p.slice(1))) return true;
    if (p.startsWith('#') && node.getAttribute('id') === p.slice(1)) return true;
    if (/^[a-z]+$/i.test(p) && node.tagName === p.toUpperCase()) return true;
  }
  return false;
}

class MockElement extends MockNode {
  constructor(tag) {
    super(1);
    this.tagName = String(tag).toUpperCase();
    this._attrs = new Map();
    this.style = new MockStyle(this);
  }
  getAttribute(name) {
    return this._attrs.has(name) ? this._attrs.get(name) : null;
  }
  setAttribute(name, value) {
    this._attrs.set(name, String(value));
  }
  removeAttribute(name) {
    this._attrs.delete(name);
  }
  get className() {
    return this._attrs.get('class') ?? '';
  }
  set className(value) {
    this._attrs.set('class', String(value));
  }
  querySelectorAll(selector) {
    const out = [];
    const walk = (n) => {
      for (const c of n.childNodes) {
        if (c.nodeType !== 1) continue;
        if (matches(c, selector)) out.push(c);
        walk(c);
      }
    };
    for (const c of this.childNodes) {
      if (c.nodeType !== 1) continue;
      if (matches(c, selector)) out.push(c);
      walk(c);
    }
    return out;
  }
  querySelector(selector) {
    return this.querySelectorAll(selector)[0] ?? null;
  }
}

function el(tag, attrs = {}, ...children) {
  const node = new MockElement(tag);
  for (const [k, v] of Object.entries(attrs)) if (v !== undefined && v !== null) node.setAttribute(k, v);
  for (const child of children.flat()) {
    if (child === null || child === undefined) continue;
    node.appendChild(typeof child === 'string' ? new MockText(child) : child);
  }
  return node;
}

const html = el('html');
const head = el('head');
const titleEl = el('title', {}, 'DeepSeek Harness');
const body = el('body');
html.appendChild(head);
head.appendChild(titleEl);
html.appendChild(body);

const document = {
  documentElement: html,
  head,
  body,
  createElement: (tag) => new MockElement(tag),
  querySelectorAll: (selector) => html.querySelectorAll(selector),
  querySelector: (selector) => (selector === 'title' ? titleEl : html.querySelector(selector)),
  addEventListener() {},
};
Object.defineProperty(document, 'title', {
  get() {
    return titleEl.textContent;
  },
  set(value) {
    titleEl.textContent = String(value);
  },
});

function sidebarTree() {
  return el(
    'div',
    { class: 'hHd-Xa_frame' },
    el(
      'div',
      { class: 'hHd-Xa_sidebarCol' },
      el(
        'div',
        { 'data-slot': 'sidebar' },
        el(
          'div',
          { class: 'hHd-Xa_root' },
          el(
            'div',
            { class: 'hHd-Xa_logoRow' },
            el(
              'button',
              { class: 'hHd-Xa_brand hHd-Xa_wide' },
              el(
                'span',
                { class: 'hHd-Xa_brandIdentity' },
                el(
                  'span',
                  { class: 'hHd-Xa_brandMark' },
                  el('div', { 'data-slot': 'sidebar.brand.mark' }, el('svg', { class: 'fishLogo' })),
                ),
                el(
                  'span',
                  { class: 'hHd-Xa_brandName' },
                  el('span', { class: 'hHd-Xa_fallbackBrandName' }, 'DeepSeek Harness'),
                ),
              ),
            ),
            el(
              'button',
              { class: 'hHd-Xa_iconButton hHd-Xa_toggle' },
              el(
                'span',
                { class: 'hHd-Xa_railMark' },
                el('div', { 'data-slot': 'sidebar.brand.mark' }, el('svg', { class: 'fishLogo' })),
              ),
              el('svg', { class: 'hHd-Xa_panelIcon' }),
            ),
          ),
        ),
      ),
    ),
  );
}

function heroTree() {
  return el(
    'div',
    { class: 'EkLadG_root' },
    el(
      'div',
      { class: 'EkLadG_stack' },
      el(
        'div',
        { class: 'EkLadG_headline' },
        el(
          'span',
          { class: 'EkLadG_fishHitbox' },
          el('div', { 'data-slot': 'conversation.hero.brand.mark' }, el('svg', { class: 'EkLadG_fish' })),
        ),
        el('span', { class: 'EkLadG_titleGroup' }, el('span', {}, '探索未至之境'), el('span', {}, '预览版')),
      ),
    ),
    el('div', { class: 'EkLadG_body' }),
  );
}

const root = el('div', { id: 'root' });
const frame = sidebarTree();
root.appendChild(frame);
frame.appendChild(el('div', { class: 'pI_x6G_centerCol' }, el('div', { 'data-slot': 'conversation.content' }, heroTree())));
body.appendChild(root);

// rc.4's WelcomeNotice renders its paragraphs in this copy container. Other
// "DeepSeek Harness" text in the app (chat replies, user content) is data and
// must stay untouched.
const modalCopy = el('div', { class: 't1T8VW_copy' });
const p1 = el('p', {}, 'DeepSeek Harness 目前的 0.2 版本仍处于预览阶段，还有许多地方需要持续改进和打磨。');
const p2 = el('p', {}, '预计 DeepSeek Harness 的产品功能以及插件 API 都会继续快速迭代、持续演化。');
const p3 = el('p', {}, '欢迎大家用 DeepSeek Harness 将想法变成现实，与社区一起丰富插件生态。');
modalCopy.appendChild(p1);
modalCopy.appendChild(p2);
modalCopy.appendChild(p3);
const modal = el(
  'div',
  { class: 'jLrgrW_overlay' },
  el('div', { class: 'jLrgrW_dialog' }, el('h2', {}, '预览版说明'), modalCopy, el('button', {}, '继续')),
);
body.appendChild(modal);

// Surfaces the text walker must leave alone.
const textarea = el('textarea', {}, 'DeepSeek Harness 输入框');
const scriptEl = el('script', {}, 'const brand = "DeepSeek Harness";');
const styleEl = el('style', {}, '.x::after { content: "DeepSeek Harness"; }');
const pre = el('pre', {}, el('code', {}, 'DeepSeek Harness in code'));
const editable = el('div', { contenteditable: 'true' }, 'DeepSeek Harness 可编辑');
const plain = el('div', { class: 'chat-row', 'data-chat-flow': '' }, el('p', {}, '普通回复里的 DeepSeek Harness 文本'));
body.appendChild(el('div', { class: 'editor' }, textarea, scriptEl, styleEl, pre, editable, plain));

const sandbox = {
  window: { __dshAppBranding: { logo: LOGO, name: 'Ibiyer办公', title: 'Ibiyer办公', from: 'DeepSeek Harness' } },
  document,
  MutationObserver: MockMutationObserver,
  console,
};

async function settle() {
  for (let i = 0; i < 30; i++) {
    await new Promise((resolve) => setImmediate(resolve));
    if (!observers.some((o) => o.scheduled || o.pending.length)) {
      await new Promise((resolve) => setImmediate(resolve));
      if (!observers.some((o) => o.scheduled || o.pending.length)) return;
    }
  }
  throw new Error('mutation observers did not settle');
}

function one(selector) {
  return document.querySelectorAll(selector)[0] ?? null;
}

function snapshot() {
  const brand = one('[class*="_brandMark"]');
  const rail = one('[class*="_railMark"]');
  const name = one('[class*="_brandName"]');
  const hero = one('[class*="_fishHitbox"]');
  return {
    title: document.title,
    brandMark: brand ? describeFrom(brand, 'mark') : null,
    railMark: rail ? describeFrom(rail, 'mark') : null,
    brandName: name ? describeFrom(name, 'name') : null,
    hero: hero ? describeFrom(hero, 'hero') : null,
    hosts: {
      brandMarks: document.querySelectorAll('[class*="_brandMark"]').length,
      railMarks: document.querySelectorAll('[class*="_railMark"]').length,
      brandNames: document.querySelectorAll('[class*="_brandName"]').length,
      heroes: document.querySelectorAll('[class*="_fishHitbox"]').length,
    },
    modal: [p1.textContent, p2.textContent, p3.textContent],
    extraModal: modalCopy.childNodes.slice(3).map((p) => p.textContent),
    protected: {
      textarea: textarea.textContent,
      script: scriptEl.textContent,
      style: styleEl.textContent,
      code: pre.textContent,
      editable: editable.textContent,
    },
    chat: plain.textContent,
    callbacks,
  };
}

function describeFrom(host, kind) {
  const ours = [];
  const others = [];
  let visibleText = '';
  for (const c of host.childNodes) {
    if (c.nodeType === 3) {
      if (c.nodeValue !== '') visibleText += c.nodeValue;
    } else if (c.nodeType === 1 && c.getAttribute('data-dsh-app-brand') === kind) {
      ours.push({
        tag: c.tagName,
        kind: c.getAttribute('data-dsh-app-brand'),
        src: c.src ?? null,
        width: c.width ?? null,
        height: c.height ?? null,
        text: c.textContent,
        display: c.style.display,
      });
      if (c.style.display !== 'none') visibleText += c.textContent;
    } else if (c.nodeType === 1) {
      others.push({ tag: c.tagName, display: c.style.display, text: c.textContent.trim().slice(0, 24) });
    }
  }
  return { ours, others, visibleText };
}

const out = {};
vm.runInNewContext(source, sandbox);
await settle();
out.initial = snapshot();

// A second injection (a reload of the bridge on the same document) must add
// nothing.
vm.runInNewContext(source, sandbox);
await settle();
out.reinjected = snapshot();

// React rerender: the hosts are reconciled from scratch and existing text
// nodes change in place.
const hostNow = (selector) => one(selector);
hostNow('[class*="_brandMark"]').replaceChildren(
  el('div', { 'data-slot': 'sidebar.brand.mark' }, el('svg', { class: 'fishLogo' })),
);
hostNow('[class*="_railMark"]').replaceChildren(
  el('div', { 'data-slot': 'sidebar.brand.mark' }, el('svg', { class: 'fishLogo' })),
);
hostNow('[class*="_brandName"]').replaceChildren(el('span', { class: 'hHd-Xa_fallbackBrandName' }, 'DeepSeek Harness'));
hostNow('[class*="_fishHitbox"]').replaceChildren(
  el('div', { 'data-slot': 'conversation.hero.brand.mark' }, el('svg', { class: 'EkLadG_fish' })),
);
document.title = '新对话 — DeepSeek Harness';
p1.firstChild.nodeValue = p1.firstChild.nodeValue + ' DeepSeek Harness';
p2.appendChild(new MockText(' 追加的 DeepSeek Harness 提示'));
modalCopy.appendChild(el('p', {}, 'DeepSeek Harness 再次提示'));
hostNow('[class*="_brandName"]').appendChild(el('span', { class: 'hHd-Xa_buildVersion' }, '临时子节点'));
await settle();
out.rerender = snapshot();

// React rewriting the slot anchor's own inline style (display: contents) must
// not bring the stock mark back above ours.
const anchorNow = hostNow('[class*="_brandMark"]').childNodes.find(
  (c) => c.nodeType === 1 && c.getAttribute('data-dsh-app-brand') === null,
);
if (anchorNow) anchorNow.style.cssText = 'display: contents';
await settle();
out.styleReset = snapshot();

// Route change: the whole sidebar column and hero are replaced, and the title
// text node is updated without replacing it (characterData).
const center = frame.childNodes[1];
center.replaceChildren(el('div', { 'data-slot': 'conversation.content' }, heroTree()));
frame.replaceChildren(sidebarTree(), center);
titleEl.firstChild.nodeValue = '另一个对话 — DeepSeek Harness';
modalCopy.appendChild(el('p', {}, '路由之后的 DeepSeek Harness 提示'));
await settle();
out.navigation = snapshot();
out.callbacks = callbacks;

process.stdout.write(JSON.stringify(out));
