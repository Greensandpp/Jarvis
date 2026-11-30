import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'assistant_activity.dart';

/// Offline, renderer-only WebView. This widget owns no native command,
/// microphone, audio, trading credential or network monitoring service.
class OneNeoRenderer extends StatefulWidget {
  const OneNeoRenderer({super.key, this.command = false, this.studio = false, this.activity});
  final bool command;
  final bool studio;
  final ValueListenable<AssistantActivity>? activity;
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
  InAppWebViewController? _controller;
  bool _pageLoaded = false;

  String get _view => widget.command ? 'command' : studioView;
  String get studioView => widget.studio ? 'studio' : 'visual';
  Uri get _uri => Uri.https(_host, _path, {'view': _view});
  bool _trusted(Uri? uri) =>
      uri != null &&
      uri.scheme == 'https' &&
      uri.host == _host &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      uri.path == _path &&
      uri.fragment.isEmpty &&
      uri.queryParametersAll.length == 1 &&
      uri.queryParametersAll['view']?.length == 1 &&
      uri.queryParameters['view'] == _view;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    widget.activity?.addListener(_publishActivity);
    _prepare();
  }

  @override
  void didUpdateWidget(OneNeoRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activity != widget.activity) {
      oldWidget.activity?.removeListener(_publishActivity);
      widget.activity?.addListener(_publishActivity);
      _publishActivity();
    }
  }

  Future<void> _publishActivity() async {
    final controller = _controller;
    final activity = widget.activity?.value;
    if (!mounted ||
        !_resumed ||
        !_pageLoaded ||
        controller == null ||
        activity == null ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    try {
      await controller.evaluateJavascript(
        source:
            'window.dispatchEvent(new CustomEvent("gs:assistant-activity",'
            '{detail:${jsonEncode(activity.name)}}));',
      );
    } on PlatformException {
      // The platform view may close while a tab or model is being switched.
    }
  }

  Future<void> _prepare() async {
    try {
      if (!Platform.isAndroid) throw StateError('Android QA host required');
      final manifest = jsonDecode(
        await rootBundle.loadString('assets/one_web/build-manifest.json'),
      );
      if (manifest is! Map ||
          manifest['schema'] != 'gs.one.native.assets.v1' ||
          manifest['ready'] != true) {
        throw StateError('Native renderer build not staged');
      }
      await rootBundle.loadString('assets/one_web/native.html');
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Original NEO renderer build is not staged or supported. '
              'Choose an original native model while build QA is pending.',
        );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => _resumed = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    widget.activity?.removeListener(_publishActivity);
    _controller = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null)
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    if (!_ready) return const Center(child: CircularProgressIndicator());
    // Dispose hidden renderers instead of running a second animation engine.
    if (!_resumed || ModalRoute.of(context)?.isCurrent == false) {
      return const ColoredBox(color: Colors.black);
    }
    return InAppWebView(
      key: ValueKey(_view),
      initialUrlRequest: URLRequest(url: WebUri(_uri.toString())),
      initialUserScripts: UnmodifiableListView<UserScript>([
        UserScript(
          source: '''
          try {
            if (navigator.serviceWorker) {
              navigator.serviceWorker.register = () =>
                Promise.reject(new Error('Service worker disabled'));
            }
          } catch (_) {}
        ''',
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true,
        ),
      ]),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        mediaPlaybackRequiresUserGesture: true,
        javaScriptCanOpenWindowsAutomatically: false,
        supportMultipleWindows: false,
        useShouldOverrideUrlLoading: true,
        useShouldInterceptRequest: true,
        allowContentAccess: false,
        allowFileAccess: false,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        geolocationEnabled: false,
        cacheMode: CacheMode.LOAD_NO_CACHE,
        useHybridComposition: true,
        webViewAssetLoader: WebViewAssetLoader(
          pathHandlers: [AssetsPathHandler(path: '/assets/')],
        ),
      ),
      onCreateWindow: (_, __) async => false,
      onWebViewCreated: (controller) {
        _controller = controller;
        _pageLoaded = false;
      },
      onLoadStart: (controller, _) {
        if (identical(controller, _controller)) _pageLoaded = false;
      },
      onLoadStop: (controller, url) async {
        if (!mounted || !identical(controller, _controller)) return;
        _pageLoaded = _trusted(
          url == null ? null : Uri.tryParse(url.toString()),
        );
        await _publishActivity();
      },
      // The plugin serves APK assets before invoking this fallback.
      shouldInterceptRequest: (_, _) async => WebResourceResponse(
        statusCode: 403,
        reasonPhrase: 'Forbidden',
        contentType: 'text/plain',
        headers: const {'Cache-Control': 'no-store'},
      ),
      shouldOverrideUrlLoading: (_, action) async {
        final raw = action.request.url;
        return action.isForMainFrame &&
                _trusted(raw == null ? null : Uri.tryParse(raw.toString()))
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      },
      // No JavaScript bridge registration. No token or sensitive action
      // crosses this renderer boundary.
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true && mounted) {
          setState(
            () => _error = 'NEO local renderer load failed. Build QA required.',
          );
        }
      },
    );
  }
}
