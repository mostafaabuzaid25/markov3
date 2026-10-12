/* rootpath-shim — prepend the OOD prefix to every absolute same-origin
 * request an SPA emits (fetch/XHR/EventSource/WebSocket/Worker/element
 * src+href). Injected INLINE into index.html by Apache mod_substitute;
 * must stay free of single quotes and hash chars so it survives
 * one-line substitution. */
(function () {
  var P = '__PREFIX__';
  function fix(u) {
    if (typeof u !== 'string') return u;
    if (u.charAt(0) === '/' && u.indexOf(P + '/') !== 0 && u !== P) return P + u;
    var O = location.origin;
    if (O && u.indexOf(O + '/') === 0 && u.indexOf(O + P + '/') !== 0 && u !== O + P)
      return O + P + u.slice(O.length);
    return u;
  }
  var isWorker = (typeof Window === 'undefined');

  var _is = (typeof importScripts !== 'undefined') ? importScripts.bind(self) : null;
  if (_is) self.importScripts = function () {
    return _is.apply(null, [].slice.call(arguments).map(fix));
  };

  var _fetch = self.fetch;
  if (_fetch) self.fetch = function (u, o) {
    if (typeof u === 'string') { u = fix(u); }
    else if (u && u.url) {
      var x = new URL(u.url);
      if (x.origin === location.origin) {
        var f = fix(x.pathname);
        if (f !== x.pathname) u = new Request(location.origin + f + x.search + x.hash, u);
      }
    }
    return _fetch.call(self, u, o);
  };

  var _xo = (typeof XMLHttpRequest !== 'undefined') && XMLHttpRequest.prototype.open;
  if (_xo) XMLHttpRequest.prototype.open = function (m, u) {
    return _xo.apply(this, [m, fix(u)].concat([].slice.call(arguments, 2)));
  };

  var _es = self.EventSource;
  if (_es) {
    self.EventSource = function (u, o) { return new _es(fix(u), o); };
    self.EventSource.prototype = _es.prototype;
  }

  var _ws = self.WebSocket;
  if (_ws) {
    self.WebSocket = function (u, o) {
      if (typeof u === 'string') {
        var m = u.match(/^(wss?:\/\/[^/]+)(\/.*)$/);
        if (m && m[2].indexOf(P + '/') !== 0) u = m[1] + P + m[2];
      }
      return new _ws(u, o);
    };
    self.WebSocket.prototype = _ws.prototype;
  }

  if (!isWorker) {
    var BOOT = 'window.__OOD_BOOT=1;(' + arguments.callee.toString() + ')();';
    var _w = self.Worker;
    if (_w) {
      self.Worker = function (u, o) {
        if (typeof u === 'string' && u.charAt(0) === '/' && u.indexOf(P + '/') !== 0) {
          u = URL.createObjectURL(new Blob(
            [BOOT + ';self.importScripts(' + JSON.stringify(P + u) + ');'],
            { type: 'application/javascript' }));
        }
        return new _w(u, o);
      };
      self.Worker.prototype = _w.prototype;
    }
    var _sw = self.SharedWorker;
    if (_sw) self.SharedWorker = function (u, o) {
      return new _sw(fix(u), o);
    };
    var _sb = navigator.sendBeacon;
    if (_sb) navigator.sendBeacon = function (u, d) {
      return _sb.call(navigator, fix(u), d);
    };
    [['src', 'HTMLImageElement'], ['src', 'HTMLMediaElement'],
     ['src', 'HTMLSourceElement'], ['srcset', 'HTMLSourceElement'],
     ['src', 'HTMLScriptElement'], ['href', 'HTMLLinkElement'],
     ['action', 'HTMLFormElement'], ['src', 'HTMLIFrameElement'],
     ['poster', 'HTMLVideoElement'], ['data', 'HTMLObjectElement']
    ].forEach(function (pr) {
      var C = self[pr[1]];
      if (!C || !C.prototype) return;
      var d = Object.getOwnPropertyDescriptor(C.prototype, pr[0]);
      if (!d || !d.set) return;
      Object.defineProperty(C.prototype, pr[0], {
        configurable: true, enumerable: d.enumerable,
        set: function (v) { return d.set.call(this, fix(v)); },
        get: d.get ? function () { return d.get.call(this); } : undefined
      });
    });
    var _sa = Element.prototype.setAttribute;
    Element.prototype.setAttribute = function (n, v) {
      if (/^(src|href|action|srcset|data|poster)$/.test(n)) v = fix(v);
      return _sa.call(this, n, v);
    };
  }
})();
