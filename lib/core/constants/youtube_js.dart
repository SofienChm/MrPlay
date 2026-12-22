class YouTubeJS {
  static const String visibilityKeepAliveScript = '''
    (function() {
      if (location.hostname.indexOf('youtube.com') === -1) return;
      // YouTube Music plays audio and manages its own player/mini-player UI.
      // The aggressive video-visibility forcing below is only for the regular
      // YouTube video player; on Music it leaves a stuck overlay over the UI.
      var isMusic = location.hostname.indexOf('music.youtube.com') !== -1;
      // The video-visibility forcing below rescues iOS's stuck-PiP black video.
      // On Android's WebView it does the opposite: stripping the <video>'s
      // inline size every second leaves the player area black.
      var forceVisible = !isMusic && !/Android/.test(navigator.userAgent);

      // After a next/prev navigation the next video autoplays muted (no user
      // gesture). The next/prev handler flags this via sessionStorage; while
      // the window is open, any video that starts playing muted is unmuted
      // (see prepareVideo below).
      var shouldUnmute = false;
      try {
        if (sessionStorage.getItem('__mrplay_unmute') === '1') {
          shouldUnmute = true;
          sessionStorage.removeItem('__mrplay_unmute');
          setTimeout(function() { shouldUnmute = false; }, 10000);
        }
      } catch (e) {}

      try {
        Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: false });
        Object.defineProperty(document, 'webkitHidden', { get: function() { return false; }, configurable: false });
        Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: false });
        Object.defineProperty(document, 'webkitVisibilityState', { get: function() { return 'visible'; }, configurable: false });

        document.hasFocus = function() { return true; };

        if (!isMusic) {
          // Own try: on Android this runs at document start, before <head>
          // exists. A throw here used to abort the whole setup below (unmute,
          // state reports to the app), so videos stayed muted and the mini
          // bar / notification never appeared.
          try {
            var style = document.createElement('style');
            // Force the video visible and hide YouTube's "Tap to unmute"
            // prompt — we unmute programmatically, so the prompt is noise the
            // user should never see.
            style.textContent = (forceVisible ? 'video { visibility: visible !important; opacity: 1 !important; } ' : '') +
              '.ytp-unmute, .ytp-unmute-widget, .ytp-tap-unmute, [class*="unmute"], [aria-label="Tap to unmute"] { display: none !important; visibility: hidden !important; }';
            (document.head || document.documentElement).appendChild(style);
          } catch (e) {}
        }

        var origAdd = EventTarget.prototype.addEventListener;
        EventTarget.prototype.addEventListener = function(type, fn, opts) {
          if (['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'beforeunload', 'blur'].indexOf(type) >= 0) {
            return;
          }
          return origAdd.call(this, type, fn, opts);
        };

        var _playsInlineSet = new WeakSet();
        var _origLoad = HTMLMediaElement.prototype.load;
        HTMLMediaElement.prototype.load = function() {
          if (!_playsInlineSet.has(this)) {
            this.playsInline = true;
            this.setAttribute('playsinline', 'true');
            this.setAttribute('webkit-playsinline', 'true');
            _playsInlineSet.add(this);
          }
          return _origLoad.call(this);
        };
        (function() {
          var desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
          if (desc && desc.set) {
            var _origSrcSet = desc.set;
            Object.defineProperty(HTMLMediaElement.prototype, 'src', {
              get: desc.get,
              set: function(v) {
                if (!_playsInlineSet.has(this)) {
                  this.playsInline = true;
                  this.setAttribute('playsinline', 'true');
                  this.setAttribute('webkit-playsinline', 'true');
                  _playsInlineSet.add(this);
                }
                _origSrcSet.call(this, v);
              },
              configurable: true, enumerable: true
            });
          }
        })();

        var lastReport = 0;

        // Unmutes through YouTube's player API: clearing `muted` on the
        // <video> alone gets re-applied by YouTube (its own state stays
        // "muted"), and the mute button is a toggle that can re-mute.
        function unmute(el) {
          try {
            var p = (el.closest && el.closest('#movie_player')) ||
                    document.querySelector('#movie_player');
            if (p && typeof p.unMute === 'function') {
              p.unMute();
              if (p.getVolume && p.getVolume() === 0) p.setVolume(100);
            }
            el.muted = false;
            if (el.volume === 0) el.volume = 1;
          } catch (e) {}
        }

        function prepareVideo(v) {
          if (!_playsInlineSet.has(v)) {
            v.playsInline = true;
            v.setAttribute('playsinline', 'true');
            v.setAttribute('webkit-playsinline', 'true');
            _playsInlineSet.add(v);
          }

          v.addEventListener('play', reportState);
          v.addEventListener('pause', reportState);
          v.addEventListener('ended', reportState);
          v.addEventListener('durationchange', reportState);
          v.addEventListener('timeupdate', function() {
            var now = Date.now();
            if (now - lastReport < 250) return;
            lastReport = now;
            reportState.call(this);
          });

          v.addEventListener('playing', function() {
            var el = this;
            // Always unmute as soon as playback starts: YouTube autoplays a
            // fresh or next/prev video muted (no user gesture), which is what
            // shows the "Tap to unmute" prompt. Unmute immediately so the
            // prompt never appears.
            if (el.muted) unmute(el);
            if (forceVisible) {
              el.style.setProperty('visibility', 'visible', 'important');
              el.style.setProperty('opacity', '1', 'important');
              el.style.removeProperty('display');
              el.style.removeProperty('clip');
              el.style.removeProperty('clip-path');
              el.style.removeProperty('width');
              el.style.removeProperty('height');
              el.style.setProperty('object-fit', 'contain', 'important');
              var player = el.closest('#movie_player');
              if (player) {
                var poster = player.querySelector('.ytp-cued-thumbnail-overlay, .ytp-poster, .ytp-cued-thumbnail-overlay-image, [class*="thumbnail"][class*="overlay"]');
                if (poster) poster.style.display = 'none';
                var pipOverlay = player.querySelector('.ytp-pip-container');
                if (pipOverlay) pipOverlay.style.display = 'none';
              }
              try {
                if (el.webkitSetPresentationMode &&
                    el.webkitPresentationMode === 'picture-in-picture' &&
                    !document.pictureInPictureElement) {
                  el.webkitSetPresentationMode('inline');
                  // If the API call didn't work and the video is still stuck,
                  // force a DOM reinsertion which resets the iOS presentation
                  // pipeline — this is the only reliable escape from stuck mode.
                  if (el.webkitPresentationMode === 'picture-in-picture') {
                    var parent = el.parentNode;
                    if (parent) {
                      var wasPlaying = !el.paused;
                      var next = el.nextSibling;
                      var ct = el.currentTime;
                      parent.removeChild(el);
                      parent.insertBefore(el, next);
                      el.currentTime = ct;
                      if (wasPlaying) el.play().catch(function(){});
                    }
                  }
                }
              } catch (e) {}
            }
          });

          v.addEventListener('volumechange', function() {
            if (shouldUnmute && this.muted && !this.paused && !this.ended) {
              unmute(this);
            }
          });
        }

        function reportState() {
          if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
            var pipStuck = false;
            var pipActive = false;
            try {
              var pm = typeof this.webkitPresentationMode !== 'undefined';
              pipStuck = pm && this.webkitPresentationMode === 'picture-in-picture';
              pipActive = (typeof document.pictureInPictureElement !== 'undefined' && !!document.pictureInPictureElement);
            } catch (e) {}
            window.flutter_inappwebview.callHandler('videoState', {
              playing: !this.paused && !this.ended,
              position: isFinite(this.currentTime) ? this.currentTime : 0,
              duration: isFinite(this.duration) ? this.duration : 0,
              ended: !!this.ended,
              pip: pipStuck || pipActive,
              pipActive: pipActive,
              pipStuck: pipStuck && !pipActive
            });
          }
        }

        document.querySelectorAll('video').forEach(prepareVideo);
        new MutationObserver(function(mutations) {
          mutations.forEach(function(m) {
            m.addedNodes.forEach(function(n) {
              if (n.nodeName === 'VIDEO') prepareVideo(n);
            });
          });
        }).observe(document.documentElement, { childList: true, subtree: true });

        var _stuckCount = 0;
        setInterval(function() {
          if (isMusic) return;
          document.querySelectorAll('video').forEach(function(v) {
            if (forceVisible) {
              v.style.setProperty('visibility', 'visible', 'important');
              v.style.setProperty('opacity', '1', 'important');
              v.style.removeProperty('display');
              v.style.removeProperty('clip');
              v.style.removeProperty('clip-path');
              v.style.removeProperty('width');
              v.style.removeProperty('height');
              v.style.setProperty('object-fit', 'contain', 'important');
              var player = v.closest('#movie_player');
              if (player) {
                var poster = player.querySelector('.ytp-cued-thumbnail-overlay, .ytp-poster, .ytp-cued-thumbnail-overlay-image, [class*="thumbnail"][class*="overlay"]');
                if (poster) poster.style.display = 'none';
                var pipOverlay = player.querySelector('.ytp-pip-container');
                if (pipOverlay) pipOverlay.style.display = 'none';
              }
            }
            // Periodic state report: broadcasts position/duration/playing every
            // tick even when `timeupdate`/`play`/`pause` events are throttled
            // (this happens while the full-player overlay covers the webview,
            // freezing the player's UI event loop). Without it Dart's
            // position/duration stop updating for the expanded full player.
            // Only report the actively-playing <video> so ad/stray elements
            // can't overwrite the main video's state.
            if (!v.paused && !v.ended) {
              reportState.call(v);
            }
            try {
              if (v.webkitSetPresentationMode &&
                  v.webkitPresentationMode === 'picture-in-picture' &&
                  !document.pictureInPictureElement) {
                v.webkitSetPresentationMode('inline');
                _stuckCount++;
                // If the API call fails 3 times in a row, force a DOM
                // reinsertion which resets the iOS presentation pipeline.
                if (_stuckCount >= 3) {
                  var parent = v.parentNode;
                  if (parent) {
                    var wasPlaying = !v.paused;
                    var next = v.nextSibling;
                    var ct = v.currentTime;
                    parent.removeChild(v);
                    parent.insertBefore(v, next);
                    v.currentTime = ct;
                    if (wasPlaying) v.play().catch(function(){});
                  }
                  _stuckCount = 0;
                }
              } else {
                _stuckCount = 0;
              }
            } catch (e) {}
          });
        }, 1000);
      } catch (e) {}
    })();
  ''';

  static const String appBannerRemoverScript = '''
    (function() {
      if (location.hostname.indexOf('youtube.com') === -1) return;

      // CSS shield: hides app-promo elements (case-insensitive attr match) even
      // for localized text and elements added after page load. Kept alongside
      // the DOM removal below for shadow-DOM / dynamic elements.
      var style = document.createElement('style');
      style.textContent = [
        '.ytp-open-app-button',
        'ytd-open-in-app-banner',
        'ytm-open-in-app-banner',
        'ytd-mobile-app-banner-renderer',
        'ytm-mobile-app-banner',
        'ytd-guide-entry-point',
        'ytd-download-promo-renderer',
        '#open-in-app',
        '.open-in-app',
        '[data-open-in-app]',
        'ytmusic-guide-entry-point',
        'ytmusic-open-in-app',
        'ytmusic-navigation-button-renderer [data-open-in-app]',
        '[aria-label*="open" i][aria-label*="app" i]',
        '[aria-label*="open" i][aria-label*="youtube" i]',
        '[aria-label*="open" i][aria-label*="music" i]',
        '[aria-label*="get" i][aria-label*="app" i]',
        '[aria-label*="get" i][aria-label*="youtube" i]',
        '[aria-label*="get" i][aria-label*="music" i]',
        '[aria-label*="download" i][aria-label*="app" i]'
      ].join(',') + ' { display: none !important; visibility: hidden !important; height: 0 !important; }';
      (document.head || document.documentElement).appendChild(style);

      var linkSchemes = /^(youtube|vnd\\.youtube|yt|intent|market):/i;

      function isAppPrompt(el) {
        var t = (el.textContent || '').toLowerCase();
        if (!t) {
          var l = (el.getAttribute('aria-label') || '').toLowerCase();
          t = l;
        }
        if (!t) return false;
        return /open[^a-z0-9]{0,30}(the )?(youtube )?(music )?(yt )?app/.test(t) ||
               /open[^a-z0-9]{0,30}(in|the)[^a-z0-9]{0,30}(youtube|yt music|music)?[^a-z0-9]{0,30}app/.test(t) ||
               /(get|download|install|watch)[^a-z0-9]{0,20}(the )?(youtube )?(music )?app/.test(t) ||
               /(yt|youtube) music[^a-z0-9]{0,20}app/.test(t) ||
               t.indexOf('open in the youtube') > -1 ||
               t.indexOf('open in youtube') > -1 ||
               t.indexOf('get youtube music') > -1;
      }

      function removeAppUI() {
        document.querySelectorAll('a[href], button[data-url], [href]').forEach(function(el) {
          var href = el.getAttribute('href') || el.getAttribute('data-url') || '';
          if (linkSchemes.test(href)) el.remove();
        });
        document.querySelectorAll('button, a, ytd-button-renderer, ytm-button-renderer, ytm-pivot-bar-item-renderer, ytd-compact-link-renderer, yt-chip-cloud-chip-renderer, ytmusic-navigation-button-renderer, ytmusic-open-in-app, ytmusic-guide-entry-point').forEach(function(el) {
          if (isAppPrompt(el)) el.remove();
        });
      }

      removeAppUI();

      // Debounce: removeAppUI() scans every element with an href/aria-label and
      // reads textContent (forces layout). Running it synchronously on every DOM
      // mutation freezes YouTube Music, whose SPA re-renders constantly.
      var removeScheduled = false;
      function requestRemove() {
        if (removeScheduled) return;
        removeScheduled = true;
        requestAnimationFrame(function() {
          removeScheduled = false;
          removeAppUI();
        });
      }

      new MutationObserver(requestRemove)
        .observe(document.documentElement, { childList: true, subtree: true });
    })();
  ''';

  /// Removes YouTube's "Tap to unmute" popup that overlays the player when a
  /// video starts (autoplay) muted. Keeps stripping the widget on an interval
  /// too, because the player re-renders it after every SPA navigation. The
  /// actual unmuting is left to the Dart-side `_unmuteVideo` bridge, so the
  /// popup is gone without ever breaking the mute toggle the user controls.
  static const String unmutePopupRemoverScript = '''
    (function() {
      if (location.hostname.indexOf('youtube.com') === -1) return;
      function hidePopups() {
        try {
          document.querySelectorAll('.ytp-unmute-widget, [class*="unmute"]').forEach(function(el) {
            try {
              el.style.setProperty('display', 'none', 'important');
              el.style.setProperty('visibility', 'hidden', 'important');
            } catch (e) {}
          });
        } catch (e) {}
      }
      hidePopups();
      new MutationObserver(hidePopups).observe(document.documentElement, { childList: true, subtree: true });
      setInterval(hidePopups, 1000);
    })();
  ''';

  static const String playerControlsScript = '''
    (function() {
      if (location.hostname.indexOf('youtube.com') === -1) return;

      var BAR_ID = '__mrplay_player_controls';

      // Icon path data. YouTube enforces Trusted Types, so `innerHTML` throws:
      // the SVGs are built node by node instead.
      var ICONS = {
        cc: ['M2 7a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2z',
             'M10 9.5a2 2 0 0 0-2.5 2.5A2 2 0 0 0 10 14.5',
             'M16 9.5a2 2 0 0 0-2.5 2.5 2 2 0 0 0 2.5 2.5'],
        fs: ['M8 3H3v5', 'M21 8V3h-5', 'M3 16v5h5', 'M16 21h5v-5']
      };

      function makeIcon(paths) {
        var NS = 'http://www.w3.org/2000/svg';
        var svg = document.createElementNS(NS, 'svg');
        svg.setAttribute('width', '20');
        svg.setAttribute('height', '20');
        svg.setAttribute('viewBox', '0 0 24 24');
        svg.setAttribute('fill', 'none');
        svg.setAttribute('stroke', '#fff');
        svg.setAttribute('stroke-width', '2');
        svg.setAttribute('stroke-linecap', 'round');
        for (var i = 0; i < paths.length; i++) {
          var p = document.createElementNS(NS, 'path');
          p.setAttribute('d', paths[i]);
          svg.appendChild(p);
        }
        return svg;
      }

      function makeButton(action, title, icon) {
        var btn = document.createElement('button');
        btn.type = 'button';
        btn.title = title;
        btn.setAttribute('aria-label', title);
        btn.appendChild(makeIcon(icon));
        btn.style.cssText = 'width:34px;height:34px;border-radius:50%;border:none;background:rgba(0,0,0,0.55);display:flex;align-items:center;justify-content:center;cursor:pointer;margin:0;padding:0;pointer-events:auto;';
        btn.addEventListener('click', function(e) {
          e.preventDefault();
          e.stopPropagation();
          if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
            window.flutter_inappwebview.callHandler('playerControl', { action: action });
          }
        });
        return btn;
      }

      function ensureBar() {
        var player = document.querySelector('#movie_player');
        if (!player) return;
        var pos = getComputedStyle(player).position;
        if (pos !== 'absolute' && pos !== 'relative' && pos !== 'fixed') {
          player.style.position = 'relative';
        }
        var bar = document.getElementById(BAR_ID);
        if (bar && player.contains(bar)) return;
        if (bar) bar.remove();
        bar = document.createElement('div');
        bar.id = BAR_ID;
        bar.style.cssText = 'position:absolute;top:10px;left:10px;z-index:100;display:flex;gap:6px;pointer-events:none;';
        var items = [
          { action: 'toggleCaptions', title: 'Captions', icon: ICONS.cc },
          { action: 'fullscreen', title: 'Fullscreen', icon: ICONS.fs }
        ];
        for (var i = 0; i < items.length; i++) {
          bar.appendChild(makeButton(items[i].action, items[i].title, items[i].icon));
        }
        player.appendChild(bar);
      }

      var controlsScheduled = false;
      function requestEnsureBar() {
        if (controlsScheduled) return;
        controlsScheduled = true;
        requestAnimationFrame(function() {
          controlsScheduled = false;
          ensureBar();
        });
      }

      new MutationObserver(requestEnsureBar)
        .observe(document.documentElement, { childList: true, subtree: true });

      ensureBar();
    })();
  ''';

  /// Forces YouTube to stream H.264 (avc1) instead of VP9/AV1 on Android.
  ///
  /// With the Chrome-Android user agent, YouTube serves VP9 — and HDR VP9 for
  /// capable displays. On some devices (observed on a OnePlus 15 / Snapdragon
  /// 8 Elite running the Oplus VPP/ToneMapper HDR pipeline) the VP9/HDR decoder
  /// cannot bind to the texture-layer WebView surface: it loops recreating the
  /// decoder and emits empty (black) output buffers, so the player shows a
  /// loader, then a black screen, then "Something went wrong. Tap to retry."
  /// H.264 is the universally supported baseline codec (SDR, no tonemap path),
  /// so declining VP9/VP8/AV1 here makes YouTube pick avc1, which decodes
  /// reliably on every device. The only trade-off is a 1080p ceiling (1440p+
  /// and HDR are VP9/AV1 only) — imperceptible on a phone and worth the
  /// rock-solid playback. iOS already gets H.264 via its Safari UA, so this is
  /// scoped to Android and changes nothing there.
  static const String forceH264CodecScript = '''
    (function() {
      if (location.hostname.indexOf('youtube.com') === -1) return;
      if (!/Android/.test(navigator.userAgent)) return;

      // Video codecs to decline so the player falls back to H.264 (avc1).
      var BLOCK = /vp0?9|vp8|av01/i;

      // 1) Media Source Extensions probing (the main HTML5 player path).
      try {
        if (window.MediaSource && MediaSource.isTypeSupported) {
          var mseOrig = MediaSource.isTypeSupported.bind(MediaSource);
          MediaSource.isTypeSupported = function(type) {
            if (type && BLOCK.test(type)) return false;
            return mseOrig(type);
          };
        }
      } catch (e) {}

      // 2) <video>.canPlayType fallback probing.
      try {
        var cptOrig = HTMLMediaElement.prototype.canPlayType;
        HTMLMediaElement.prototype.canPlayType = function(type) {
          if (type && BLOCK.test(type)) return '';
          return cptOrig.call(this, type);
        };
      } catch (e) {}

      // 3) Media Capabilities API (modern codec negotiation).
      try {
        var mc = navigator.mediaCapabilities;
        if (mc && mc.decodingInfo) {
          var mcOrig = mc.decodingInfo.bind(mc);
          mc.decodingInfo = function(cfg) {
            try {
              var ct = cfg && cfg.video && cfg.video.contentType;
              if (ct && BLOCK.test(ct)) {
                return Promise.resolve(
                    { supported: false, smooth: false, powerEfficient: false });
              }
            } catch (e) {}
            return mcOrig(cfg);
          };
        }
      } catch (e) {}
    })();
  ''';

}

/// Scripts exclusive to the video tab (the dedicated /watch playback WebView).
class VideoTabJS {
  /// Hides the masthead/logo/search/topbar so the tab is a clean playback
  /// surface. Re-applies as YouTube re-renders.
  static const String headerRemoverScript = '''
    (function() {
      var SEL = [
        '#masthead',
        '#masthead-container',
        'ytd-masthead',
        'ytm-masthead',
        'ytd-topbar-logo-renderer',
        'ytm-topbar-logo-renderer',
        '.mobile-topbar-header',
        'ytm-topbar',
        'ytd-banner-promo-renderer',
        'ytd-ad-slot-renderer',
        '#tabsContainer'
      ];
      function hide(el) {
        el.style.display = 'none';
        el.style.visibility = 'hidden';
      }
      function sweep() {
        for (var i = 0; i < SEL.length; i++) {
          var els = document.querySelectorAll(SEL[i]);
          for (var j = 0; j < els.length; j++) hide(els[j]);
        }
      }
      sweep();
      new MutationObserver(sweep)
        .observe(document.documentElement, { childList: true, subtree: true });
    })();
  ''';

  /// Swipe-down-to-collapse detection. WKWebView/WebView eat native touches, so
  /// JS listens and bridges to Dart via the 'videoTabSwipe' handler. Collapses
  /// when a downward drag (dy>60, |dx|<40) starts on the video player OR when
  /// the page is at the top (so scrolling comments still works elsewhere).
  static const String swipeCollapseScript = '''
    (function() {
      var gesture = null;

      function isVideoTarget(el) {
        while (el && el.tagName) {
          var tag = el.tagName.toUpperCase();
          if (tag === 'VIDEO') return true;
          if (el.id === 'movie_player' || el.id === 'video-stream') return true;
          if (el.className && typeof el.className === 'string' &&
              el.className.indexOf('html5-video') !== -1) return true;
          el = el.parentNode;
        }
        return false;
      }

      function collapse() {
        gesture = null;
        if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
          window.flutter_inappwebview.callHandler('videoTabSwipe');
        }
      }

      // Capture phase so YouTube's own gesture handlers / the page scroll
      // can't swallow the touch before this listener sees it.
      document.addEventListener('touchstart', function(e) {
        var t = e.touches[0];
        gesture = { y: t.clientY, x: t.clientX, target: e.target };
      }, { capture: true, passive: true });

      document.addEventListener('touchmove', function(e) {
        if (!gesture) return;
        var t = e.touches[0];
        var dy = t.clientY - gesture.y;
        var dx = Math.abs(t.clientX - gesture.x);
        if (dy > 60 && dx < 40 && isVideoTarget(gesture.target)) {
          collapse();
        } else if (dy > 70 && dx < 50 && (window.scrollY || 0) <= 2) {
          collapse();
        }
      }, { capture: true, passive: true });

      document.addEventListener('touchend', function() { gesture = null; }, { capture: true, passive: true });
      document.addEventListener('touchcancel', function() { gesture = null; }, { capture: true, passive: true });
    })();
  ''';

  /// Hides the comment / related-video sections so the Android activity PiP
  /// window shows mostly the video. Restored when PiP exits.
  static const String pipClutterHideScript = '''
    (function() {
      var s = document.getElementById('__mrplay_pip_clutter');
      if (!s) {
        s = document.createElement('style');
        s.id = '__mrplay_pip_clutter';
        s.textContent = '#comments, [id="comments"], #related, #secondary, ' +
          'ytd-comments, yt-comments, ytd-item-section-renderer { ' +
          'display: none !important; }';
        (document.head || document.documentElement).appendChild(s);
      }
      window.scrollTo(0, 0);
    })();
  ''';

  static const String pipClutterRestoreScript = '''
    (function() {
      var s = document.getElementById('__mrplay_pip_clutter');
      if (s && s.parentNode) s.parentNode.removeChild(s);
    })();
  ''';
}