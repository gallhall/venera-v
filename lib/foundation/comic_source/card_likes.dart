part of 'comic_source.dart';

extension SourceCardLikes on ComicSource {
  static final _stores = Expando<CardLikes>();
  CardLikes? get cardLikes => _stores[this];
  set cardLikes(CardLikes? value) => _stores[this] = value;
}

/// Owned by a single source instance, discarded when that source reloads.
class CardLikes {
  CardLikes(this._load);
  final Future<int?> Function(String) _load;
  final _values = <String, ({int count, DateTime expires})>{};
  final _listeners = <String, Set<VoidCallback>>{};
  final _pending = <String, Set<bool Function()>>{};
  final _active = <String>{};

  int? read(String id) {
    final entry = _values[id];
    if (entry == null || DateTime.now().isAfter(entry.expires)) return null;
    return entry.count;
  }

  void publish(String id, int? count) {
    if (count == null) return;
    _values.remove(id);
    if (_values.length >= 500) _values.remove(_values.keys.first);
    _values[id] = (
      count: count,
      expires: DateTime.now().add(const Duration(minutes: 2)),
    );
    _pending.remove(id);
    for (final notify in _listeners[id]?.toList() ?? <VoidCallback>[]) {
      notify();
    }
  }

  void listen(String id, VoidCallback fn) => (_listeners[id] ??= {}).add(fn);

  void remove(String id, VoidCallback fn, bool Function() ready) {
    _listeners[id]?.remove(fn);
    if (_listeners[id]?.isEmpty == true) _listeners.remove(id);
    _pending[id]?.remove(ready);
    if (_pending[id]?.isEmpty == true) _pending.remove(id);
  }

  void request(String id, bool Function() ready) {
    if (read(id) != null || _active.contains(id)) return;
    (_pending[id] ??= {}).add(ready);
    _pump();
  }

  void _pump() {
    while (_active.length < 2 && _pending.isNotEmpty) {
      final id = _pending.keys.first;
      if (!_pending.remove(id)!.any((ready) => ready())) continue;
      _active.add(id);
      unawaited(_resolve(id));
    }
  }

  Future<void> _resolve(String id) async {
    try {
      final count = await _load(id);
      // A detail view or a successful like may have won the race.
      if (read(id) == null) publish(id, count);
    } catch (_) {
      // Never replace an unavailable count with zero.
    } finally {
      _active.remove(id);
      if (read(id) == null) {
        for (final notify in _listeners[id]?.toList() ?? <VoidCallback>[]) {
          notify();
        }
      }
      _pump();
    }
  }
}
