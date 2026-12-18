import Foundation

/// JavaScript injected into the page. Keep selectors here, in one place.
enum Scripts {
    /// WKWebView has no Notification API (and no push). Replace it with a shim that forwards to native.
    /// Also covers ServiceWorkerRegistration.showNotification when the page calls it from the main thread.
    static let notificationShim = #"""
    (function () {
      if (window.__msShim) return;
      window.__msShim = true;
      // Ids start at a random base so a reloaded document never reuses an id from an older document's notifications.
      var live = {}, order = [], next = Math.floor(Math.random() * 1e9) * 1000 + 1;
      function post(name, body) {
        try { window.webkit.messageHandlers[name].postMessage(body); } catch (e) {}
      }
      // An EventTarget so listeners see a real event with correct target/currentTarget.
      class N extends EventTarget {
        constructor(title, opts) {
          super();
          opts = opts || {};
          this.title = String(title);
          this.body = opts.body ? String(opts.body) : '';
          this.tag = opts.tag ? String(opts.tag) : '';
          this.onclick = null;
          this._id = next++;
          live[this._id] = this;
          order.push(this._id);
          while (order.length > 100) { delete live[order.shift()]; } // bounded retention
          post('notify', { id: this._id, title: this.title, body: this.body, tag: this.tag });
        }
        close() { post('notifyClose', { id: this._id }); delete live[this._id]; }
        static get permission() { return 'granted'; }
      }
      N.requestPermission = function (cb) { if (typeof cb === 'function') cb('granted'); return Promise.resolve('granted'); };
      N.maxActions = 0;
      window.Notification = N;
      window.__msNotifClick = function (id) {
        var n = live[id];
        if (!n) return false;
        try { window.focus(); } catch (e) {}
        delete live[id];
        var ev = new Event('click');
        n.dispatchEvent(ev);
        if (typeof n.onclick === 'function') n.onclick.call(n, ev);
        return true;
      };
      if (window.ServiceWorkerRegistration) {
        ServiceWorkerRegistration.prototype.showNotification = function (title, opts) {
          new N(title, opts); return Promise.resolve();
        };
      }
    })();
    """#

    /// Report document.title to native on every change (used for the Dock badge: "(3) Messenger").
    static let titleWatcher = #"""
    (function () {
      if (window.__msTitle) return;
      window.__msTitle = true;
      function send() {
        try { window.webkit.messageHandlers.title.postMessage(document.title || ''); } catch (e) {}
      }
      function hook() {
        if (!document.head) { setTimeout(hook, 200); return; }
        new MutationObserver(send).observe(document.head, { childList: true, subtree: true, characterData: true });
        send();
      }
      hook();
    })();
    """#

    // Selectors rely on aria/role only (not hashed classes). UNVERIFIED while logged out; see selftest `rows`.
    static let conversationRows = "[role=navigation] [role=grid] a[role=link]"

    static func selectConversation(index: Int) -> String {
        "(function(){var r=[].slice.call(document.querySelectorAll('\(conversationRows)'));var e=r[\(index)];if(e){e.click();return true;}return false;})()"
    }

    static func selectRelativeConversation(delta: Int) -> String {
        """
        (function(){var r=[].slice.call(document.querySelectorAll('\(conversationRows)'));if(!r.length)return false;
        var cur=r.findIndex(function(e){return e.getAttribute('aria-current')==='page';});
        var i=Math.max(0,Math.min(r.length-1,(cur<0?0:cur)+(\(delta))));r[i].click();return true;})()
        """
    }

    /// Height in px of Facebook's full-width top bar on the chat page, or 0. Found by role + geometry, not class names.
    static let topBarHeight = #"""
    (function () {
      var p = location.pathname;
      if (!/(^|\.)facebook\.com$/.test(location.hostname) || !(p === '/messages' || p.indexOf('/messages/') === 0)) return 0;
      var best = 0;
      document.querySelectorAll('[role=navigation]').forEach(function (e) {
        var b = e.getBoundingClientRect();
        if (Math.abs(b.top) <= 1 && b.height >= 40 && b.height <= 90 && b.width >= innerWidth * 0.6) best = Math.max(best, Math.round(b.height));
      });
      return best;
    })()
    """#

    /// `--selftest-layout`: structure only (landmark roles and rectangles), never text, so it is safe on a logged-in page.
    static let layoutProbe = #"""
    JSON.stringify((function () {
      var out = [];
      ['banner', 'navigation', 'main', 'complementary', 'search', 'contentinfo', 'dialog'].forEach(function (r) {
        document.querySelectorAll('[role=' + r + ']').forEach(function (e) {
          var b = e.getBoundingClientRect();
          if (b.width < 1 || b.height < 1) return;
          out.push({ role: r, tag: e.tagName.toLowerCase(), x: Math.round(b.x), y: Math.round(b.y),
                     w: Math.round(b.width), h: Math.round(b.height), kids: e.children.length });
        });
      });
      return { route: '/' + location.pathname.split('/')[1], vw: innerWidth, vh: innerHeight, landmarks: out };
    })())
    """#

    /// One-shot probe used by `--selftest`. Returns a JSON string.
    static let probe = #"""
    JSON.stringify({
      // Redacted on purpose: no query string, no title text, no page text (a logged-in page holds private data).
      href: location.origin + '/' + location.pathname.split('/')[1],
      titleBadge: (document.title.match(/^\(\d+\+?\)/) || [''])[0],
      titleLength: document.title.length,
      ua: navigator.userAgent,
      notification: typeof Notification !== 'undefined' ? Notification.permission : 'missing',
      shim: !!window.__msShim,
      titleWatcher: !!window.__msTitle,
      mediaDevices: !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia),
      serviceWorker: 'serviceWorker' in navigator,
      hasNavigation: !!document.querySelector('[role=navigation]'),
      hasMain: !!document.querySelector('[role=main]'),
      rows: document.querySelectorAll('[role=navigation] [role=grid] a[role=link]').length,
      loginForm: !!document.querySelector('input[type=password], input[name=pass]'),
      textLength: (document.body ? document.body.innerText : '').length
    })
    """#
}
