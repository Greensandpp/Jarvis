import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Offline, renderer-only WebView. This widget owns no native command,
/// microphone, audio, trading credential or network monitoring service.
class OneNeoRenderer extends StatefulWidget {
  const OneNeoRenderer({super.key, this.command = false, this.intro,
      this.introSound = true, this.onIntroLine, this.onIntroDone});
  final bool command;

  /// When set (en / ta / tanglish) the page runs the original cinematic intro.
  final String? intro;
  final bool introSound;

  /// The page reports only fixed line keys; the host speaks its own copy.
  final void Function(String field)? onIntroLine;

  /// Called once: intro finished, skipped, or could not load.
  final VoidCallback? onIntroDone;

  static const introLanguages = {'en', 'ta', 'tanglish'};
  static const introFields = {'greeting', 'activation', 'security',
    'connecting', 'allInit', 'unverified', 'operational', 'warning', 'welcome'};
  @override
  State<OneNeoRenderer> createState() => _OneNeoRendererState();
}

class _OneNeoRendererState extends State<OneNeoRenderer>
    with WidgetsBindingObserver {
  static const _host = 'appassets.androidplatform.net';
  static const _path = '/assets/flutter_assets/assets/one_web/native.html';
  bool _ready = false;
  bool _resumed = true;
  String? _error;

  bool get _isIntro => OneNeoRenderer.introLanguages.contains(widget.intro);
  String get _view => _isIntro ? 'intro' : widget.command ? 'command' : 'visual';
  Map<String, String> get _query => _isIntro
      ? {'view': 'intro', 'lang': widget.intro!, 'sound': widget.introSound ? '1' : '0'}
      : {'view': _view};
  Uri get _uri => Uri.https(_host, _path, _query);
  bool _trusted(Uri? uri) {
    if (uri == null || uri.scheme != 'https' || uri.host != _host ||
        uri.port != 443 || uri.userInfo.isNotEmpty || uri.path != _path ||
        uri.fragment.isNotEmpty) {
      return false;
    }
    final q = _query, all = uri.queryParametersAll;
    return all.length == q.length &&
        q.entries.every((e) => all[e.key]?.length == 1 && all[e.key]!.single == e.value);
  }

  bool _introEnded = false;
  void _endIntro() {
    if (_introEnded || !_isIntro) return;
    _introEnded = true;
    // Never notify synchronously: a failure can surface while the parent is
    // building (initState), where the parent's setState would be rejected.
    final done = widget.onIntroDone;
    if (done != null) scheduleMicrotask(done);
  }

  /// Only `GS_INTRO:line:<known field>` and `GS_INTRO:done` are accepted.
  void _onConsole(String message) {
    if (!_isIntro || _introEnded || !message.startsWith('GS_INTRO:')) return;
    final signal = message.substring(9);
    if (signal == 'done') {
      _endIntro();
    } else if (signal.startsWith('line:')) {
      final field = signal.substring(5);
      if (OneNeoRenderer.introFields.contains(field)) widget.onIntroLine?.call(field);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resumed = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      if (!Platform.isAndroid) throw StateError('Android QA host required');
      final manifest = jsonDecode(await rootBundle.loadString(
          'assets/one_web/build-manifest.json'));
      if (manifest is! Map || manifest['schema'] != 'gs.one.native.assets.v1' ||
          manifest['ready'] != true) {
        throw StateError('Native renderer build not staged');
      }
      await rootBundle.loadString('assets/one_web/native.html');
      // WebViewAssetLoader is the androidx.webkit request interceptor: it is a
      // library shim, not a WebView feature, so no feature probe applies.
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      _endIntro(); // never hold the owner on an intro that cannot load
      if (mounted) setState(() =>
          _error = 'Original NEO renderer build is not staged or supported. '
              'Choose an original native model while build QA is pending.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // As in the original intro: leaving the app ends it (no orphan narration).
    if (state != AppLifecycleState.resumed) _endIntro();
    if (mounted) setState(() => _resumed = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Center(child: Padding(
      padding: const EdgeInsets.all(20), child: Text(_error!, textAlign: TextAlign.center)));
    if (!_ready) return const Center(child: CircularProgressIndicator());
    // Dispose hidden renderers instead of running a second animation engine.
    if (!_resumed || ModalRoute.of(context)?.isCurrent == false) {
      return const ColoredBox(color: Colors.black);
    }
    return InAppWebView(
      key: ValueKey(_view),
      initialUrlRequest: URLRequest(url: WebUri(_uri.toString())),
      initialUserScripts: UnmodifiableListView<UserScript>([
        UserScript(source: '''
          try {
            if (navigator.serviceWorker) {
              navigator.serviceWorker.register = () =>
                Promise.reject(new Error('Service worker disabled'));
            }
          } catch (_) {}
        ''', injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true),
      ]),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        // The intro's synthesized stage sounds (Web Audio, no media files)
        // start without a tap; every other view still requires a gesture.
        mediaPlaybackRequiresUserGesture: !_isIntro,
        javaScriptCanOpenWindowsAutomatically: false,
        supportMultipleWindows: false,
        useShouldOverrideUrlLoading: true,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        cacheMode: CacheMode.LOAD_NO_CACHE,
        useHybridComposition: true,
        webViewAssetLoader: WebViewAssetLoader(
          pathHandlers: [AssetsPathHandler(path: '/assets/')],
        ),
      ),
      onCreateWindow: (_, __) async => false,
      shouldOverrideUrlLoading: (_, action) async {
        final raw = action.request.url;
        return action.isForMainFrame &&
            _trusted(raw == null ? null : Uri.tryParse(raw.toString()))
            ? NavigationActionPolicy.ALLOW : NavigationActionPolicy.CANCEL;
      },
      // No JavaScript bridge registration. No token or sensitive action
      // crosses this renderer boundary.
      onConsoleMessage: (_, msg) => _onConsole(msg.message),
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true) _endIntro();
        if (request.isForMainFrame == true && mounted) {
          setState(() => _error = 'NEO local renderer load failed. Build QA required.');
        }
      },
    );
  }
}
