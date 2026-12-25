import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PosKasirApp());
}

class PosKasirApp extends StatelessWidget {
  const PosKasirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'POS Kasir Sembako',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        useMaterial3: true,
      ),
      home: const PosWebViewPage(),
    );
  }
}

class PosOfflineStore {
  static const String _fileName = 'pos_sembako_offline_store.json';

  Future<File> _resolveFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_fileName');
    } catch (_) {
      return File('${Directory.systemTemp.path}/$_fileName');
    }
  }

  Future> load() async {
    try {
      final file = await _resolveFile();
      if (!await file.exists()) {
        return {'queue': <dynamic>[], 'bootstrap': <String, dynamic>{}};
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return {
          'queue': List<dynamic>.from(decoded['queue'] ?? const []),
          'bootstrap': Map<String, dynamic>.from(decoded['bootstrap'] ?? const {}),
        };
      }
    } catch (_) {}
    return {'queue': <dynamic>[], 'bootstrap': <String, dynamic>{}};
  }

  Future<void> save({
    required List<dynamic> queue,
    required Map<String, dynamic> bootstrap,
  }) async {
    try {
      final file = await _resolveFile();
      await file.writeAsString(
        jsonEncode({'queue': queue, 'bootstrap': bootstrap}),
        flush: true,
      );
    } catch (e) {
      debugPrint('Gagal menyimpan offline store: $e');
    }
  }
}

class PosWebViewPage extends StatefulWidget {
  const PosWebViewPage({super.key});

  @override
  State<PosWebViewPage> createState() => _PosWebViewPageState();
}

class _PosWebViewPageState extends State<PosWebViewPage>
    with WidgetsBindingObserver {
  static const String _wrapperUrl = 'https://headofficer25-code.github.io/';
  static const String _syncEndpointUrl =
      'https://script.google.com/macros/s/AKfycbyEU4oeNm-x-vqxHGpBjFxICAHO5e01aPUVLwioYHMg9KbJ_7XQojRHB9dZ2jS8CSCD/exec';

  late final WebViewController _controller;
  final PosOfflineStore _store = PosOfflineStore();

  Timer? _syncTimer;
  bool _pageLoaded = false;
  bool _isSyncing = false;
  bool _btConnected = false;
  String _btDeviceName = 'Thermal 58mm';

  List<dynamic> _offlineQueue = [];
  Map<String, dynamic> _cachedBootstrap = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0F766E))
      ..addJavaScriptChannel(
        'DartPosChannel',
        onMessageReceived: _handleJsChannelMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            _pageLoaded = true;
            await _initOfflineState();
            await _pushLifecycleToWeb(isBackground: false);
            await _pushBtStatusToWeb();
            unawaited(flushOfflineQueue(silent: true));
          },
          onWebResourceError: (error) {
            debugPrint('WebView error: ${error.description}');
            _pushQueueStatusToWeb(online: false);
          },
        ),
      )
      ..loadRequest(Uri.parse(_wrapperUrl));

    // Matikan overscroll bounce Android WebView agar tarikan refresh tidak menggeser navigasi
    if (controller.platform is AndroidWebViewController) {
      final androidCtrl = controller.platform as AndroidWebViewController;
      androidCtrl.setOverScrollMode(WebViewOverScrollMode.never);
      AndroidWebViewController.enableDebugging(false);
    }

    _controller = controller;
    _syncTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(flushOfflineQueue(silent: true)),
    );
  }

  Future<void> _initOfflineState() async {
    final data = await _store.load();
    _offlineQueue = List<dynamic>.from(data['queue'] ?? const []);
    _cachedBootstrap = Map<String, dynamic>.from(data['bootstrap'] ?? const {});
    await _pushQueueStatusToWeb();
    if (_cachedBootstrap.isNotEmpty) {
      await _postToWeb({
        'type': 'DART_BOOTSTRAP_CACHE',
        'bootstrap': _cachedBootstrap,
      });
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isBackground = state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached;
    _pushLifecycleToWeb(isBackground: isBackground);
    if (!isBackground && _pageLoaded) {
      unawaited(_pushBtStatusToWeb());
      unawaited(_pushQueueStatusToWeb());
      unawaited(flushOfflineQueue(silent: true));
    }
  }

  Future<void> _handleJsChannelMessage(JavaScriptMessage message) async {
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) return;

      final type = (decoded['type'] as String?) ?? '';
      switch (type) {
        case 'DART_CHECK_BT':
          await _pushBtStatusToWeb();
          break;

        case 'DART_CONNECT_BT':
          if (decoded['forceNew'] == true) {
            _btDeviceName = 'Thermal 58mm (Baru)';
          }
          await _pushBtStatusToWeb();
          break;

        case 'DART_DISCONNECT_BT':
          _btConnected = false;
          await _pushBtStatusToWeb();
          break;

        case 'DART_PRINT_ESC':
          final text = (decoded['text'] as String?) ?? '';
          await _postToWeb({
            'type': 'DART_PRINT_RESULT',
            'ok': text.trim().isNotEmpty,
            'error': text.trim().isEmpty ? 'Teks struk kosong' : '',
          });
          break;

        case 'DART_CACHE_BOOTSTRAP':
          final boot = decoded['bootstrap'];
          if (boot is Map<String, dynamic>) {
            _cachedBootstrap = boot;
            await _store.save(queue: _offlineQueue, bootstrap: _cachedBootstrap);
          }
          break;

        case 'DART_ENQUEUE_TRX':
          final payload = decoded['payload'];
          if (payload is Map<String, dynamic>) {
            final localId = (payload['localId'] as String?) ??
                'OFF-${DateTime.now().millisecondsSinceEpoch}';
            final exists = _offlineQueue.any(
              (item) => item is Map && item['localId'] == localId,
            );
            if (!exists) {
              _offlineQueue.add({
                'localId': localId,
                'queuedAt': DateTime.now().toIso8601String(),
                'payload': payload,
              });
              await _store.save(
                queue: _offlineQueue,
                bootstrap: _cachedBootstrap,
              );
            }
            await _pushQueueStatusToWeb();
            unawaited(flushOfflineQueue(silent: true));
          }
          break;

        case 'DART_FLUSH_QUEUE':
          await flushOfflineQueue(silent: false);
          break;

        case 'DART_BG_SYNC':
          await _pushQueueStatusToWeb();
          break;

        default:
          break;
      }
    } catch (e) {
      debugPrint('Error channel Dart: $e');
    }
  }

  Future<void> flushOfflineQueue({required bool silent}) async {
    if (_isSyncing) return;
    if (_offlineQueue.isEmpty) {
      await _pushQueueStatusToWeb();
      return;
    }

    _isSyncing = true;
    final remaining = <dynamic>[];
    var syncedCount = 0;
    var hasNetworkError = false;

    try {
      for (final entry in List<dynamic>.from(_offlineQueue)) {
        if (hasNetworkError) {
          remaining.add(entry);
          continue;
        }
        final ok = await _sendEntryToServer(entry);
        if (ok) {
          syncedCount++;
        } else {
          hasNetworkError = true;
          remaining.add(entry);
        }
      }

      _offlineQueue = remaining;
      await _store.save(queue: _offlineQueue, bootstrap: _cachedBootstrap);
      await _pushQueueStatusToWeb(online: !hasNetworkError);

      if (!silent || syncedCount > 0) {
        await _postToWeb({
          'type': 'DART_SYNC_RESULT',
          'synced': syncedCount,
          'pending': _offlineQueue.length,
          'online': !hasNetworkError,
        });
      }
    } finally {
      _isSyncing = false;
    }
  }

  Future<bool> _sendEntryToServer(dynamic entry) async {
    try {
      final response = await http
          .post(
            Uri.parse(_syncEndpointUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'action': 'syncTransaksi',
              'entry': entry,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final body = response.body.trim();
      if (body.startsWith('{')) {
        final jsonBody = jsonDecode(body);
        if (jsonBody is Map && jsonBody['ok'] == false) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pushQueueStatusToWeb({bool? online}) async {
    if (!_pageLoaded) return;
    await _postToWeb({
      'type': 'DART_QUEUE_STATUS',
      'pending': _offlineQueue.length,
      'syncing': _isSyncing,
      'online': online ?? true,
    });
  }

  Future<void> _pushLifecycleToWeb({required bool isBackground}) async {
    if (!_pageLoaded) return;
    await _postToWeb({
      'type': 'DART_BG_STATE',
      'background': isBackground,
      'btConnected': _btConnected,
      'name': _btDeviceName,
      'pendingQueue': _offlineQueue.length,
    });
  }

  Future<void> _pushBtStatusToWeb() async {
    if (!_pageLoaded) return;
    await _postToWeb({
      'type': 'DART_BT_STATUS',
      'connected': _btConnected,
      'name': _btDeviceName,
    });
  }

  Future<void> _postToWeb(Map<String, dynamic> payload) async {
    if (!mounted || !_pageLoaded) return;
    final encoded = jsonEncode(payload);
    final js = '''
      (function() {
        try {
          if (typeof window.handleBridgeMessage === 'function') {
            window.handleBridgeMessage($encoded);
          }
          var frame = document.getElementById('appFrame');
          if (frame && frame.contentWindow) {
            frame.contentWindow.postMessage($encoded, '*');
          }
        } catch (e) {}
      })();
    ''';
    try {
      await _controller.runJavaScript(js);
    } on PlatformException catch (e) {
      debugPrint('runJavaScript skipped: ${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _controller.canGoBack()) {
          await _controller.goBack();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F766E),
        body: SafeArea(
          child: WebViewWidget(controller: _controller),
        ),
      ),
    );
  }
}
