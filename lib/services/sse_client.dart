import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Lightweight native SSE stream subscriber with exponential backoff reconnect
/// (`2s -> 4s -> 8s -> 16s -> 30s`), matching BaoCode's micro-kernel transport style.
class BaoSseSubscription {
  BaoSseSubscription({required this.uriBuilder, required this.onData});

  final Uri Function() uriBuilder;
  final void Function(String payload) onData;

  HttpClient? _client;
  StreamSubscription<String>? _lineSub;
  Timer? _retryTimer;
  bool _disposed = false;
  int _attempt = 0;

  void start() {
    if (_disposed) return;
    _connect();
  }

  Future<void> _connect() async {
    _cleanupSocket();
    if (_disposed) return;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(minutes: 10);
    _client = client;

    try {
      final req = await client.getUrl(uriBuilder());
      req.headers.set('Accept', 'text/event-stream');
      req.headers.set('Cache-Control', 'no-cache');
      final res = await req.close();

      if (res.statusCode != 200) {
        _scheduleReconnect();
        return;
      }

      // Do NOT reset the backoff here: a server that accepts (200) and then
      // closes immediately would otherwise be retried every 2s forever. The
      // counter is reset once the stream actually delivers a frame.
      final dataLines = <String>[];

      _lineSub = res
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (line.isEmpty) {
                if (dataLines.isNotEmpty) {
                  final joined = dataLines.join('\n').trim();
                  dataLines.clear();
                  if (joined.isNotEmpty) {
                    _attempt = 0;
                    onData(joined);
                  }
                }
              } else if (line.startsWith('data:')) {
                dataLines.add(line.substring(5).trimLeft());
              }
            },
            onError: (_) => _scheduleReconnect(),
            onDone: _scheduleReconnect,
            cancelOnError: true,
          );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _cleanupSocket();
    if (_disposed) return;
    final delaySec = (1 << (_attempt + 1)).clamp(2, 30);
    _attempt = (_attempt + 1).clamp(0, 5);
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: delaySec), _connect);
  }

  void _cleanupSocket() {
    _lineSub?.cancel();
    _lineSub = null;
    _client?.close(force: true);
    _client = null;
  }

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _cleanupSocket();
  }
}
