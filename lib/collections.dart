import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// 用户自己建的剧集合集（像鹿谷的「专辑」），只存本地，按用户隔离。
class DramaCollection {
  DramaCollection({
    required this.id,
    required this.name,
    List<Drama>? dramas,
  }) : dramas = dramas ?? <Drama>[];

  final String id;
  String name;
  final List<Drama> dramas;

  int get count => dramas.length;

  bool contains(String dramaId) => dramas.any((drama) => drama.id == dramaId);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'dramas': [for (final drama in dramas) drama.toJson()],
  };

  factory DramaCollection.fromJson(Map<String, dynamic> json) {
    final rawName = (json['name'] as String? ?? '').trim();
    return DramaCollection(
      id: json['id'] as String,
      name: rawName.isEmpty ? '合集' : rawName,
      dramas: [
        for (final row in (json['dramas'] as List? ?? const []))
          if (row is Map) Drama.fromJson(Map<String, dynamic>.from(row)),
      ],
    );
  }
}

class CollectionsController extends ChangeNotifier {
  CollectionsController(this.profileId);

  final String profileId;
  List<DramaCollection> _items = <DramaCollection>[];
  bool _loaded = false;

  List<DramaCollection> get items => List<DramaCollection>.unmodifiable(_items);
  bool get loaded => _loaded;
  bool get isEmpty => _items.isEmpty;

  static String _key(String profileId) => 'collections.v1.$profileId';

  static Future<List<DramaCollection>> _read(String profileId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(profileId));
    if (raw == null || raw.isEmpty) return <DramaCollection>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return [
          for (final row in decoded)
            if (row is Map)
              DramaCollection.fromJson(Map<String, dynamic>.from(row)),
        ];
      }
    } catch (_) {}
    return <DramaCollection>[];
  }

  Future<void> load() async {
    if (_loaded) return;
    _items = await _read(profileId);
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(profileId),
      jsonEncode([for (final item in _items) item.toJson()]),
    );
  }

  String _newId() =>
      'c${DateTime.now().microsecondsSinceEpoch}${_items.length % 97}';

  DramaCollection? byId(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  bool contains(String dramaId) =>
      _items.any((collection) => collection.contains(dramaId));

  Future<DramaCollection> create(String name) async {
    final trimmed = name.trim();
    final collection = DramaCollection(
      id: _newId(),
      name: trimmed.isEmpty ? '合集' : trimmed,
    );
    _items = [..._items, collection];
    notifyListeners();
    await _persist();
    return collection;
  }

  Future<void> rename(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final target = byId(id);
    if (target == null) return;
    target.name = trimmed;
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String id) async {
    _items = [
      for (final item in _items)
        if (item.id != id) item,
    ];
    notifyListeners();
    await _persist();
  }

  /// 加入或移出，返回操作后是否包含这部剧。
  Future<bool> toggle(String collectionId, Drama drama) async {
    final target = byId(collectionId);
    if (target == null) return false;
    final index = target.dramas.indexWhere((item) => item.id == drama.id);
    if (index >= 0) {
      target.dramas.removeAt(index);
      notifyListeners();
      await _persist();
      return false;
    }
    target.dramas.insert(0, drama);
    notifyListeners();
    await _persist();
    return true;
  }

  Future<void> removeDrama(String collectionId, String dramaId) async {
    final target = byId(collectionId);
    if (target == null) return;
    target.dramas.removeWhere((item) => item.id == dramaId);
    notifyListeners();
    await _persist();
  }
}
