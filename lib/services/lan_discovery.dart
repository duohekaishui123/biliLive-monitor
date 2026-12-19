import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A biliLive-tools backend found on the local network.
class LanServer {
  const LanServer({required this.host, this.version});

  /// `192.168.1.10:18010`
  final String host;
  final String? version;

  String get url => 'http://$host';
}

/// Finds biliLive-tools backends (port 18010) on the phone's Wi-Fi subnet.
/// Probes every address of each private /24 the phone is on, then confirms
/// each open port really answers like biliLive-tools (`/common/version`).
class LanDiscovery {
  LanDiscovery._();

  static const int port = 18010;

  static bool get _isTest => Platform.environment.containsKey('FLUTTER_TEST');

  /// Results of the last scan, so re-entering the login page does not re-probe
  /// 254 addresses again.
  static final List<LanServer> _cache = <LanServer>[];
  static List<LanServer> get cached => List<LanServer>.unmodifiable(_cache);

  static Stream<LanServer> scan({
    Duration connectTimeout = const Duration(milliseconds: 450),
    int concurrency = 48,
  }) async* {
    if (_isTest) return;
    if (_cache.isNotEmpty) {
      yield* Stream<LanServer>.fromIterable(_cache);
      return;
    }

    final List<String> prefixes;
    try {
      prefixes = await _privatePrefixes();
    } catch (_) {
      return;
    }
    if (prefixes.isEmpty) return;

    var cancelled = false;
    final out = StreamController<LanServer>(
      onCancel: () {
        // Stop walking the remaining /24 batches as soon as the caller
        // unsubscribes (the old code kept probing for another ~5s).
        cancelled = true;
      },
    );
    final seen = <String>{};

    Future<void> probe(String ip) async {
      if (cancelled) return;
      Socket? sock;
      try {
        sock = await Socket.connect(ip, port, timeout: connectTimeout);
      } catch (_) {
        return;
      } finally {
        sock?.destroy();
      }
      final server = await _confirm(ip);
      if (server != null && seen.add(server.host) && !out.isClosed) {
        _cache.add(server);
        out.add(server);
      }
    }

    () async {
      final targets = [
        for (final p in prefixes)
          for (var i = 1; i < 255; i++) '$p.$i',
      ];
      for (var i = 0; i < targets.length; i += concurrency) {
        if (cancelled) break;
        final end = (i + concurrency).clamp(0, targets.length);
        await Future.wait(targets.sublist(i, end).map(probe));
      }
      if (!out.isClosed) await out.close();
    }();

    yield* out.stream;
  }

  static Future<List<String>> _privatePrefixes() async {
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final prefixes = <String>{};
    for (final iface in ifaces) {
      // Skip mobile-data / VPN style interfaces; Wi-Fi is wlan*/en*/eth*.
      final name = iface.name.toLowerCase();
      if (name.startsWith('rmnet') ||
          name.startsWith('ccmni') ||
          name.startsWith('tun') ||
          name.startsWith('pdp')) {
        continue;
      }
      for (final addr in iface.addresses) {
        final p = addr.address.split('.');
        if (p.length != 4) continue;
        final a = int.tryParse(p[0]) ?? 0;
        final b = int.tryParse(p[1]) ?? 0;
        final private =
            a == 10 ||
            (a == 192 && b == 168) ||
            (a == 172 && b >= 16 && b <= 31);
        if (private) prefixes.add('${p[0]}.${p[1]}.${p[2]}');
      }
    }
    return prefixes.take(2).toList();
  }

  /// biliLive-tools answers `/common/version` with a version string, or 401
  /// when a passkey is required. A web page (3000 frontend) or anything else
  /// is ignored.
  static Future<LanServer?> _confirm(String ip) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final req = await client
          .getUrl(Uri.parse('http://$ip:$port/common/version'))
          .timeout(const Duration(milliseconds: 1500));
      final res = await req.close().timeout(const Duration(milliseconds: 1500));
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(milliseconds: 1500));
      final host = '$ip:$port';
      if (res.statusCode == 401 || res.statusCode == 403) {
        return LanServer(host: host);
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final text = body.trim();
        if (text.contains('<html') || text.contains('<!DOCTYPE')) return null;
        var ver = text;
        if (ver.startsWith('"') && ver.endsWith('"') && ver.length >= 2) {
          ver = ver.substring(1, ver.length - 1);
        }
        final looksLikeVersion = RegExp(r'^v?\d+(\.\d+)+').hasMatch(ver);
        return LanServer(host: host, version: looksLikeVersion ? ver : null);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
