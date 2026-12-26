import 'dart:io';

import 'package:flutter/services.dart';

/// What came of running one action.
class ActionOutcome {
  const ActionOutcome(this.ok, [this.error, this.data]);
  final bool ok;
  final String? error;
  final Map<String, dynamic>? data;
  Map<String, dynamic> toJson() => {
        'ok': ok,
        if (error != null) 'error': error,
        if (data != null) 'data': data,
      };
}

/// Runs the actions a paired phone asks for, on Windows, macOS or Linux.
///
/// Each action uses the system's own tools: PowerShell on Windows,
/// osascript on macOS, and xdg-open, xdotool, playerctl, pactl and
/// loginctl on Linux. An action with no way to run on this system answers
/// "not on this computer" instead of failing silently.
class DesktopActions {
  DesktopActions({this.runner = _run});

  final Future<ProcessResult> Function(String exe, List<String> args) runner;

  static Future<ProcessResult> _run(String exe, List<String> args) =>
      Process.run(exe, args, runInShell: false);

  static bool get _win => Platform.isWindows;
  static bool get _mac => Platform.isMacOS;

  /// Action types this computer can run, sent to the phone on connect.
  static const supported = [
    'launchApp', 'openUrl', 'smartSwitch', 'pastePhoneClipboard',
    'lockPc', 'sleepPc', 'screenOff',
    'toggleMute', 'volumeUp', 'volumeDown', 'setVolume',
    'mediaPlayPause', 'mediaNext', 'mediaPrev', 'mediaStop',
    'minimizeAll', 'switchWindow', 'closeWindow', 'taskView',
    'copy', 'paste', 'cut', 'selectAll', 'undo', 'redo', 'zoomIn', 'zoomOut',
    'screenshot', 'openFileExplorer', 'openBrowser', 'openTerminal',
    'openCalculator', 'openSettings', 'openSearch', 'getIp',
  ];

  Future<ActionOutcome> run(String action, Map<String, dynamic> params) async {
    try {
      switch (action) {
        case 'launchApp':
          return await _launch(params);
        case 'openUrl':
          return await _open((params['url'] ?? '').toString());
        case 'smartSwitch':
          return await _smartSwitch(params);
        case 'pastePhoneClipboard':
          final text = (params['text'] ?? '').toString();
          if (text.isEmpty) return const ActionOutcome(false, 'Nothing to paste');
          await Clipboard.setData(ClipboardData(text: text));
          return await _keys('paste');
        case 'lockPc':
          return await _sys(
            win: ['rundll32.exe', 'user32.dll,LockWorkStation'],
            mac: ['pmset', 'displaysleepnow'],
            linux: ['loginctl', 'lock-session'],
          );
        case 'sleepPc':
          return await _sys(
            win: ['rundll32.exe', 'powrprof.dll,SetSuspendState', '0,1,0'],
            mac: ['pmset', 'sleepnow'],
            linux: ['systemctl', 'suspend'],
          );
        case 'screenOff':
          return await _sys(
            win: _ps('(Add-Type -MemberDefinition \'[DllImport("user32.dll")] public static extern int SendMessage(int h,int m,int w,int l);\' -Name W -PassThru)::SendMessage(0xffff,0x0112,0xF170,2)'),
            mac: ['pmset', 'displaysleepnow'],
            linux: ['xset', 'dpms', 'force', 'off'],
          );
        case 'toggleMute':
        case 'volumeUp':
        case 'volumeDown':
          return await _volumeKey(action);
        case 'setVolume':
          return await _setVolume(params['level'] ?? params['volume'] ?? params['value']);
        case 'mediaPlayPause':
        case 'mediaNext':
        case 'mediaPrev':
        case 'mediaStop':
          return await _media(action);
        case 'minimizeAll':
        case 'switchWindow':
        case 'closeWindow':
        case 'taskView':
        case 'copy':
        case 'paste':
        case 'cut':
        case 'selectAll':
        case 'undo':
        case 'redo':
        case 'zoomIn':
        case 'zoomOut':
        case 'screenshot':
        case 'openSearch':
          return await _keys(action);
        case 'openFileExplorer':
          return await _sys(win: ['explorer.exe'], mac: ['open', Platform.environment['HOME'] ?? '/'], linux: ['xdg-open', Platform.environment['HOME'] ?? '/']);
        case 'openBrowser':
          return await _open('https://');
        case 'openTerminal':
          return await _sys(win: ['cmd.exe', '/c', 'start', 'wt'], mac: ['open', '-a', 'Terminal'], linux: ['x-terminal-emulator']);
        case 'openCalculator':
          return await _sys(win: ['calc.exe'], mac: ['open', '-a', 'Calculator'], linux: ['gnome-calculator']);
        case 'openSettings':
          return await _sys(win: ['cmd.exe', '/c', 'start', 'ms-settings:'], mac: ['open', '-b', 'com.apple.systempreferences'], linux: ['gnome-control-center']);
        case 'getIp':
          final ips = [
            for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
              for (final a in i.addresses) a.address
          ];
          return ActionOutcome(true, null, {'ips': ips});
        default:
          return const ActionOutcome(false, 'Not on this computer yet');
      }
    } catch (e) {
      return ActionOutcome(false, '$e');
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────

  Future<ActionOutcome> _exec(List<String> cmd) async {
    if (cmd.isEmpty) return const ActionOutcome(false, 'Not on this computer yet');
    try {
      final r = await runner(cmd.first, cmd.sublist(1));
      return r.exitCode == 0
          ? const ActionOutcome(true)
          : ActionOutcome(false, (r.stderr as Object?).toString().trim().isEmpty
              ? 'Exit code ${r.exitCode}'
              : r.stderr.toString().trim());
    } on ProcessException catch (e) {
      return ActionOutcome(false, '${cmd.first} isn\'t installed (${e.message})');
    }
  }

  Future<ActionOutcome> _sys({List<String>? win, List<String>? mac, List<String>? linux}) =>
      _exec((_win ? win : _mac ? mac : linux) ?? const []);

  static List<String> _ps(String script) =>
      ['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', script];

  Future<ActionOutcome> _open(String url) {
    if (url.isEmpty) return Future.value(const ActionOutcome(false, 'No address'));
    final u = url.contains('://') ? url : 'https://$url';
    final scheme = Uri.tryParse(u)?.scheme ?? '';
    if (!{'http', 'https', 'mailto', 'tel', 'spotify', 'whatsapp'}.contains(scheme)) {
      return Future.value(ActionOutcome(false, 'Won\'t open $scheme: links'));
    }
    return _sys(win: ['rundll32.exe', 'url.dll,FileProtocolHandler', u], mac: ['open', u], linux: ['xdg-open', u]);
  }

  Future<ActionOutcome> _smartSwitch(Map<String, dynamic> p) {
    var url = (p['url'] ?? '').toString();
    final pos = p['positionMs'];
    if (url.isNotEmpty && pos is num && pos > 0 && (p['kind'] == 'youtube' || url.contains('youtu'))) {
      url += '${url.contains('?') ? '&' : '?'}t=${pos ~/ 1000}';
    }
    if (url.isEmpty && (p['text'] ?? '').toString().isNotEmpty) {
      Clipboard.setData(ClipboardData(text: p['text'].toString()));
      return Future.value(const ActionOutcome(true, null, {'copied': true}));
    }
    return _open(url);
  }

  Future<ActionOutcome> _launch(Map<String, dynamic> p) {
    final app = (p['path'] ?? p['name'] ?? '').toString().trim();
    final target = (p['target'] ?? '').toString().trim();
    if (app.isEmpty) return Future.value(const ActionOutcome(false, 'No app given'));
    if (app.contains(RegExp(r'[&|;<>`$^%"]')) || target.contains(RegExp(r'[&|;<>`$^%"]'))) {
      return Future.value(const ActionOutcome(false, 'That app name isn\'t allowed'));
    }
    final win = ['cmd.exe', '/c', 'start', '""', app, if (target.isNotEmpty) target];
    final mac = ['open', '-a', app, if (target.isNotEmpty) target];
    final linux = [app, if (target.isNotEmpty) target];
    return _sys(win: win, mac: mac, linux: linux);
  }

  Future<ActionOutcome> _volumeKey(String a) {
    // Windows: the virtual media keys through WScript.
    final code = {'toggleMute': 173, 'volumeDown': 174, 'volumeUp': 175}[a]!;
    return _sys(
      win: _ps('(New-Object -ComObject WScript.Shell).SendKeys([char]$code)'),
      mac: ['osascript', '-e', switch (a) {
        'toggleMute' => 'set volume output muted not (output muted of (get volume settings))',
        'volumeUp' => 'set volume output volume ((output volume of (get volume settings)) + 6)',
        _ => 'set volume output volume ((output volume of (get volume settings)) - 6)',
      }],
      linux: ['pactl', 'set-sink-${a == 'toggleMute' ? 'mute' : 'volume'}', '@DEFAULT_SINK@',
        switch (a) { 'toggleMute' => 'toggle', 'volumeUp' => '+5%', _ => '-5%' }],
    );
  }

  Future<ActionOutcome> _setVolume(Object? v) {
    final n = v is num ? v.round().clamp(0, 100) : int.tryParse('$v')?.clamp(0, 100);
    if (n == null) return Future.value(const ActionOutcome(false, 'No volume given'));
    return _sys(
      win: _ps('\$w=New-Object -ComObject WScript.Shell; 1..50|%{\$w.SendKeys([char]174)}; '
          '${n >= 2 ? '1..${n ~/ 2}|%{\$w.SendKeys([char]175)}' : ''}'),
      mac: ['osascript', '-e', 'set volume output volume $n'],
      linux: ['pactl', 'set-sink-volume', '@DEFAULT_SINK@', '$n%'],
    );
  }

  Future<ActionOutcome> _media(String a) {
    final code = {'mediaPlayPause': 179, 'mediaNext': 176, 'mediaPrev': 177, 'mediaStop': 178}[a]!;
    final player = {'mediaPlayPause': 'play-pause', 'mediaNext': 'next', 'mediaPrev': 'previous', 'mediaStop': 'stop'}[a]!;
    final macKey = {'mediaPlayPause': 'playpause', 'mediaNext': 'next track', 'mediaPrev': 'previous track', 'mediaStop': 'pause'}[a]!;
    return _sys(
      win: _ps('(New-Object -ComObject WScript.Shell).SendKeys([char]$code)'),
      mac: ['osascript', '-e', 'tell application "Music" to $macKey'],
      linux: ['playerctl', player],
    );
  }

  /// Keyboard shortcuts, per system.
  Future<ActionOutcome> _keys(String a) {
    // Windows SendKeys syntax: ^ Ctrl, % Alt, + Shift. Win-key combos use
    // keybd_event since SendKeys has no Windows key.
    const winSend = {
      'switchWindow': '%{TAB}', 'closeWindow': '%{F4}', 'copy': '^c', 'paste': '^v',
      'cut': '^x', 'selectAll': '^a', 'undo': '^z', 'redo': '^y', 'zoomIn': '^{+}', 'zoomOut': '^-',
    };
    const winKey = {'minimizeAll': 0x44, 'taskView': 0x09, 'screenshot': 0x53, 'openSearch': 0x53};
    const macCombo = {
      'minimizeAll': 'key code 103', // F11 shows the desktop
      'switchWindow': 'keystroke tab using {command down}',
      'closeWindow': 'keystroke "w" using {command down}',
      'taskView': 'key code 160', // Mission Control
      'copy': 'keystroke "c" using {command down}', 'paste': 'keystroke "v" using {command down}',
      'cut': 'keystroke "x" using {command down}', 'selectAll': 'keystroke "a" using {command down}',
      'undo': 'keystroke "z" using {command down}', 'redo': 'keystroke "z" using {command down, shift down}',
      'zoomIn': 'keystroke "+" using {command down}', 'zoomOut': 'keystroke "-" using {command down}',
      'screenshot': 'keystroke "4" using {command down, shift down}',
      'openSearch': 'keystroke space using {command down}',
    };
    const linuxKeys = {
      'minimizeAll': 'super+d', 'switchWindow': 'alt+Tab', 'closeWindow': 'alt+F4', 'taskView': 'super',
      'copy': 'ctrl+c', 'paste': 'ctrl+v', 'cut': 'ctrl+x', 'selectAll': 'ctrl+a', 'undo': 'ctrl+z',
      'redo': 'ctrl+shift+z', 'zoomIn': 'ctrl+plus', 'zoomOut': 'ctrl+minus', 'screenshot': 'Print',
      'openSearch': 'super',
    };
    List<String>? win;
    if (winSend.containsKey(a)) {
      win = _ps("(New-Object -ComObject WScript.Shell).SendKeys('${winSend[a]}')");
    } else if (winKey.containsKey(a)) {
      const typeDef = 'Add-Type \'using System.Runtime.InteropServices;public class K{'
          '[DllImport("user32.dll")]public static extern void keybd_event(byte b,byte s,int f,int e);}\';';
      final k = winKey[a];
      final shiftDown = a == 'screenshot' ? '[K]::keybd_event(0x10,0,0,0);' : '';
      final shiftUp = a == 'screenshot' ? '[K]::keybd_event(0x10,0,2,0);' : '';
      win = _ps('$typeDef[K]::keybd_event(0x5B,0,0,0);$shiftDown'
          '[K]::keybd_event($k,0,0,0);[K]::keybd_event($k,0,2,0);'
          '$shiftUp[K]::keybd_event(0x5B,0,2,0)');
    }
    return _sys(
      win: win,
      mac: macCombo.containsKey(a)
          ? ['osascript', '-e', 'tell application "System Events" to ${macCombo[a]}']
          : null,
      linux: linuxKeys.containsKey(a) ? ['xdotool', 'key', '--clearmodifiers', linuxKeys[a]!] : null,
    );
  }
}
