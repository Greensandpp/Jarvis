import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Offline, renderer-only WebView. This widget owns no native command,
/// microphone, audio, trading credential or network monitoring service.
class OneNeoRenderer extends StatefulWidget {
  const OneNeoRenderer({super.key, this.command = false});
  final bool command;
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

  String get _view => widget.command ? 'command' : 'visual';
  Uri get _uri => Uri.https(_host, _path, {'view': _view});
  bool _trusted(Uri? uri) => uri != null &&
      uri.scheme == 'https' && uri.host == _host && uri.port == 443 &&
      uri.userInfo.isEmpty && uri.path == _path && uri.fragment.isEmpty &&
      uri.queryParametersAll.length == 1 &&
      uri.queryParametersAll['view']?.length == 1 &&
      uri.queryParameters['view'] == _view;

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
      final supported = await WebViewFeature.isFeatureSupported(
          WebViewFeature.WEB_VIEW_ASSET_LOADER);
      if (!supported) throw StateError('Android WebView asset loader unavailable');
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() =>
          _error = 'Original NEO renderer build is not staged or supported. '
              'Choose an original native model while build QA is pending.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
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
        mediaPlaybackRequiresUserGesture: true,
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
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true && mounted) {
          setState(() => _error = 'NEO local renderer load failed. Build QA required.');
        }
      },
    );
  }
}
