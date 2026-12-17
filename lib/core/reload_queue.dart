/// Aynı anda tek okuma. Okurken gelen tüm olaylar için tek ek okuma.
class ReloadQueue {
  Future<void>? _running;
  bool _pending = false;

  Future<void> run(Future<void> Function() read) {
    _pending = true;
    return _running ??= _drain(read);
  }

  Future<void> _drain(Future<void> Function() read) async {
    try {
      while (_pending) {
        _pending = false;
        await read();
      }
    } finally {
      _running = null;
    }
  }
}
