import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Whether the app can reach its backend (FT-058).
///
/// The network interface alone isn't enough: Wi-Fi with no internet, a
/// captive portal, or the iOS simulator after the Mac goes offline all
/// still report a connection. So while an interface is up, the app also
/// checks it can reach Supabase: any HTTP answer counts, a timeout or
/// socket error doesn't. It checks again when the interface changes, when
/// the app comes back to the foreground, every 5 seconds while offline (to
/// notice recovery quickly) and every minute while online.
///
/// Unknown (no plugin, no config, tests) reads as online.
final onlineProvider = StreamProvider<bool>((ref) {
  final controller = StreamController<bool>();
  final url = _probeUrl();
  final connectivity = Connectivity();
  var hasInterface = true;
  bool? last;
  Timer? next;
  var checking = false;

  void emit(bool online) {
    if (online == last || controller.isClosed) return;
    last = online;
    controller.add(online);
  }

  Future<void> check() async {
    if (checking || controller.isClosed) return;
    checking = true;
    next?.cancel();
    final online =
        hasInterface && (url == null || await reachable(http.Client(), url));
    checking = false;
    if (controller.isClosed) return;
    emit(online);
    if (url != null) {
      next = Timer(
        online ? const Duration(minutes: 1) : const Duration(seconds: 5),
        check,
      );
    }
  }

  bool anyInterface(List<ConnectivityResult> r) =>
      r.any((c) => c != ConnectivityResult.none);

  StreamSubscription<List<ConnectivityResult>>? sub;
  AppLifecycleListener? lifecycle;
  unawaited(() async {
    try {
      hasInterface = anyInterface(await connectivity.checkConnectivity());
    } catch (_) {
      // No plugin (tests): stay "online" and don't listen for changes.
      emit(true);
      return;
    }
    if (controller.isClosed) return;
    sub = connectivity.onConnectivityChanged.listen((r) {
      hasInterface = anyInterface(r);
      check();
    }, onError: (Object _) {});
    lifecycle = AppLifecycleListener(onResume: check);
    await check();
  }());

  ref.onDispose(() {
    next?.cancel();
    sub?.cancel();
    lifecycle?.dispose();
    controller.close();
  });
  return controller.stream;
});

/// Supabase's auth health endpoint, or null when there's no config to
/// probe (tests, config error screen).
Uri? _probeUrl() {
  try {
    final base = AppConfig.supabaseUrl;
    if (base.isEmpty) return null;
    return Uri.parse(base).replace(path: '/auth/v1/health');
  } catch (_) {
    return null;
  }
}

/// True when [url] answers at all within [timeout]. The status code doesn't
/// matter: a 401 still proves the server is reachable.
@visibleForTesting
Future<bool> reachable(
  http.Client client,
  Uri url, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  try {
    await client.head(url).timeout(timeout);
    return true;
  } catch (_) {
    return false;
  } finally {
    client.close();
  }
}

extension OnlineRead on WidgetRef {
  bool get isOnline => watch(onlineProvider).valueOrNull ?? true;
}
