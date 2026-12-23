// Ibiyer Harness identity for the app's embedded DSH Web. Injected after every
// load by web_view_page.dart with
//   window.__dshAppBranding = { logo, name, title, from }
// where logo is a data URI of assets/brand/ibiyer-logo.png. The stock rc4 web
// frontend has its own sidebar/hero mark, title and copy; Ibiyer Harness
// desktop serves the same frontend with the ui-brand-ibiyer client plugin and
// Ibiyer locales. The phone app carries no such plugin, so the same identity
// is put on the page here: logo mark in the sidebar and the fresh-conversation
// hero, sidebar brand name, page title, and the stock "DeepSeek Harness" copy
// in the first-run welcome notice.
//
// React owns every node touched here. Its children are never removed or
// replaced: what React rendered stays in the DOM and is hidden in place
// (display:none, text emptied), while one extra node of our own is appended in
// the same container (data-dsh-app-brand). The welcome notice's own copy
// container (.t1T8VW_copy, from the rc.4 WelcomeNotice stylesheet) is the only
// text rewritten: chat transcripts, workspace/session names, files and user
// content are never touched. Form fields, script/style, code/pre and
// contenteditable surfaces are left alone. A MutationObserver on <body>
// (childList, characterData and inline style) and on <title> puts the brand
// back after a rerender or a route change. Every write checks the current
// state first, so the observer cannot loop on itself.
(function () {
  var config = window.__dshAppBranding;
  if (!config || !config.logo || !config.name) return;
  if (window.__dshAppBrand) {
    window.__dshAppBrand.apply();
    return;
  }

  var FROM = config.from || 'DeepSeek Harness';
  var MARK = 'data-dsh-app-brand';
  var HOST_CLASS = /_(brandMark|brandName|railMark|fishHitbox)(?=\s|$)/;
  var BRAND_SELECTOR = '[class*="_brandMark"], [class*="_brandName"], [class*="_railMark"], [class*="_fishHitbox"]';
  var NOTICE_CLASS = 't1T8VW_copy'; // WelcomeNotice's copy container in rc.4.
  var NOTICE_OVERLAY_SELECTOR = '[class*="jLrgrW_overlay"]'; // OnboardingModal in rc.4.
  var SKIP = {
    SCRIPT: true, STYLE: true, NOSCRIPT: true, TEMPLATE: true,
    TEXTAREA: true, INPUT: true, SELECT: true, OPTION: true,
    CODE: true, PRE: true, CANVAS: true,
  };

  function brandClass(el) {
    if (!el || el.nodeType !== 1 || !el.getAttribute) return '';
    var cls = el.getAttribute('class');
    if (!cls) return '';
    var match = HOST_CLASS.exec(cls);
    return match ? match[1] : '';
  }

  function kindOf(el) {
    var cls = brandClass(el);
    if (cls === 'fishHitbox') return 'hero';
    return cls === 'brandName' ? 'name' : 'mark';
  }

  function brandNode(kind) {
    var node;
    if (kind === 'name') {
      node = document.createElement('span');
      node.textContent = config.name;
      node.style.cssText =
        'display:inline-block;white-space:nowrap;font-family:var(--dsw-font-family-brand,inherit);' +
        'font-size:16px;line-height:24px;font-weight:500;letter-spacing:0;color:inherit;';
    } else {
      var size = kind === 'hero' ? 34 : 24;
      node = document.createElement('img');
      node.src = config.logo;
      node.width = size;
      node.height = size;
      node.alt = '';
      node.setAttribute('aria-hidden', 'true');
      node.style.cssText =
        'display:block;flex:none;width:' + size + 'px;height:' + size + 'px;object-fit:contain;';
    }
    node.setAttribute(MARK, kind);
    return node;
  }

  // Hide what React rendered in [host] and make sure our one node is there.
  // Hidden nodes stay mounted: React keeps reconciling its own tree.
  function dress(host, kind) {
    var mine = null;
    for (var i = 0; i < host.childNodes.length; i++) {
      var child = host.childNodes[i];
      if (child.nodeType === 1 && child.getAttribute(MARK) === kind) {
        mine = child;
      } else if (child.nodeType === 1) {
        if (child.style.display !== 'none') child.style.setProperty('display', 'none', 'important');
      } else if (child.nodeType === 3) {
        if (child.nodeValue !== '') child.nodeValue = '';
      }
    }
    if (!mine) host.appendChild(brandNode(kind));
  }

  function applyBrand() {
    var hosts = document.querySelectorAll(BRAND_SELECTOR);
    for (var i = 0; i < hosts.length; i++) {
      var kind = kindOf(hosts[i]);
      if (kind !== '') dress(hosts[i], kind);
    }
  }

  function applyTitle() {
    var title = document.title;
    if (title === '') {
      document.title = config.title || config.name;
      return;
    }
    if (title.indexOf(FROM) < 0) return;
    document.title = title.split(FROM).join(config.title || config.name);
  }

  // Ibiyer's phone build omits the stock "preview build" notice entirely:
  // its text was re-branded before, but the overlay still interrupts Oh Story
  // and the first chat. Hide only the overlay that owns the WelcomeNotice copy;
  // other dialogs and modals stay untouched.
  function hideWelcomeNotice() {
    var overlays = document.querySelectorAll(NOTICE_OVERLAY_SELECTOR);
    for (var i = 0; i < overlays.length; i++) {
      var overlay = overlays[i];
      if (!overlay || !overlay.querySelector) continue;
      if (!overlay.querySelector('.' + NOTICE_CLASS)) continue;
      if (overlay.style.display !== 'none') overlay.style.setProperty('display', 'none', 'important');
    }
  }

  function isSkipped(el) {
    if (SKIP[el.tagName]) return true;
    var editable = el.getAttribute('contenteditable');
    if (editable !== null && editable !== 'false') return true;
    return el.isContentEditable === true;
  }

  function isProtected(node) {
    for (var p = node.parentNode; p; p = p.parentNode) {
      if (p.nodeType !== 1) continue;
      if (p.getAttribute(MARK) !== null) return true;
      if (isSkipped(p)) return true;
    }
    return false;
  }

  function replaceText(node) {
    if (!node || node.nodeType !== 3) return;
    var text = node.nodeValue;
    if (!text || text.indexOf(FROM) < 0) return;
    if (isProtected(node)) return;
    node.nodeValue = text.split(FROM).join(config.name);
  }

  function isNotice(el) {
    if (!el || el.nodeType !== 1 || !el.getAttribute) return false;
    var cls = el.getAttribute('class');
    return !!cls && (' ' + cls + ' ').indexOf(' ' + NOTICE_CLASS + ' ') >= 0;
  }

  function inNotice(node) {
    for (var p = node; p; p = p.parentNode) {
      if (isNotice(p)) return true;
    }
    return false;
  }

  // Rewrite only the stock copy inside a confirmed welcome-notice container.
  function walkNoticeText(root) {
    if (!root) return;
    if (root.nodeType === 3) {
      replaceText(root);
      return;
    }
    if (root.nodeType !== 1 && root.nodeType !== 11) return;
    if (root.nodeType === 1) {
      if (root.getAttribute(MARK) !== null || isSkipped(root)) return;
    }
    for (var child = root.firstChild; child; child = child.nextSibling) walkNoticeText(child);
  }

  // Find welcome-notice containers anywhere in the initial body or in a node
  // React added. Text outside them is deliberately untouched.
  function walkNotices(root) {
    if (!root) return;
    if (root.nodeType === 3) {
      if (inNotice(root)) replaceText(root);
      return;
    }
    if (root.nodeType !== 1 && root.nodeType !== 11) return;
    if (root.nodeType === 1) {
      if (root.getAttribute(MARK) !== null || isSkipped(root)) return;
      if (isNotice(root)) {
        walkNoticeText(root);
        return;
      }
    }
    for (var child = root.firstChild; child; child = child.nextSibling) walkNotices(child);
  }

  // Could this mutation have touched the brand? Cheap for the common chat
  // stream (a small added subtree): a class check on the ancestors, and a
  // subtree query only when the added node is a container.
  function brandTouched(node) {
    if (!node) return false;
    var el = node.nodeType === 3 ? node.parentNode : node;
    if (brandAncestor(el)) return true;
    return node.nodeType === 1 && !!node.querySelector && !!node.querySelector(BRAND_SELECTOR);
  }

  function brandAncestor(el) {
    for (var p = el; p && p.nodeType === 1; p = p.parentNode) {
      if (brandClass(p) !== '') return true;
    }
    return false;
  }

  function onBody(mutations) {
    var dirty = false;
    for (var i = 0; i < mutations.length; i++) {
      var m = mutations[i];
      if (m.type === 'characterData') {
        if (inNotice(m.target)) replaceText(m.target);
      } else if (m.type === 'attributes') {
        // React may rewrite a style it owns (the slot anchor's display:
        // contents): put the stock node back behind our mark.
        if (!dirty && brandAncestor(m.target)) dirty = true;
        hideWelcomeNotice();
      } else if (m.type === 'childList') {
        if (!dirty && brandTouched(m.target)) dirty = true;
        for (var j = 0; j < m.addedNodes.length; j++) {
          var added = m.addedNodes[j];
          if (added.nodeType === 3) {
            if (inNotice(added)) replaceText(added);
            if (!dirty && brandTouched(added)) dirty = true;
          } else if (added.nodeType === 1) {
            if (!dirty && brandTouched(added)) dirty = true;
            walkNotices(added);
          }
        }
      }
    }
    hideWelcomeNotice();
    if (dirty) applyBrand();
  }

  var installed = false;
  function install() {
    if (installed) return;
    installed = true;
    applyBrand();
    hideWelcomeNotice();
    walkNotices(document.body);
    applyTitle();
    if (document.body) {
      new MutationObserver(onBody).observe(document.body, {
        childList: true,
        subtree: true,
        characterData: true,
        attributes: true,
        attributeFilter: ['style'],
      });
    }
    var title = document.querySelector('title');
    if (title) {
      new MutationObserver(applyTitle).observe(title, {
        childList: true,
        subtree: true,
        characterData: true,
      });
    }
  }

  window.__dshAppBrand = {
    apply: function () {
      applyBrand();
      hideWelcomeNotice();
      applyTitle();
    },
  };
  if (document.body) install();
  else document.addEventListener('DOMContentLoaded', install);
})();
