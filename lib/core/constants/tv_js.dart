/// Page scripts injected only on Android TV (see TvMode.isTv).
class TvJS {
  TvJS._();

  /// On the wide TV layout YouTube's invisible controls layer
  /// (.player-controls-background) sits above MrPlay's captions / fullscreen
  /// buttons, so a click there never reaches them. Forward clicks that land
  /// inside one of those buttons to the button itself.
  static const String playerButtonsClickFix = '''
    (function() {
      if (window.__mrplayTvClickFix) return;
      window.__mrplayTvClickFix = true;
      document.addEventListener('click', function(e) {
        var bar = document.getElementById('__mrplay_player_controls');
        if (!bar || bar.contains(e.target)) return;
        var buttons = bar.querySelectorAll('button');
        for (var i = 0; i < buttons.length; i++) {
          var r = buttons[i].getBoundingClientRect();
          if (e.clientX >= r.left && e.clientX <= r.right &&
              e.clientY >= r.top && e.clientY <= r.bottom) {
            e.preventDefault();
            e.stopPropagation();
            buttons[i].click();
            return;
          }
        }
      }, true);
    })();
  ''';
}
