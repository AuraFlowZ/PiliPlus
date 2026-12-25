import 'dart:convert';
import 'dart:math' as math;

import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;

typedef _ScoreEntry = ({double score, int updatedAt});
typedef _UpMeta = ({String uname, String face});

/// Local-first ranking for the dynamics followed-UP sidebar:
///
/// Tier 0: Frequent UPs with unread updates (red dot)
/// Tier 1: Other non-muted UPs with unread updates (allowed to rise when frequent UPs have no updates)
/// Tier 2: Frequent UPs without unread updates
/// Tier 3: Other non-muted UPs without unread updates
/// Tier 4: Muted ("不再推上来") UPs, always sunk to the bottom regardless of updates
///
/// Frequent UPs come from:
/// 1. Manually pinned UPs ("设为常看")
/// 2. Locally tracked visit/watch scores with 30-day half-life decay (>= [frequentThreshold])
/// 3. Cold-start fallback from official "最常访问" until local frequent UPs reach [coldStartTargetCount]
class DynUpRank {
  static const double frequentThreshold = 3.0;
  static const double halfLifeSeconds = 30 * 86400;
  static const int coldStartTargetCount = 15;
  static const int maxStoredScores = 500;
  static const int staleDropSeconds = 180 * 86400;

  static final DynUpRank instance = DynUpRank._storage();

  final int Function() _nowSec;
  final String? Function()? _loadRaw;
  final void Function(String raw)? _saveRaw;

  final List<int> _pinned = <int>[];
  final Set<int> _pinnedSet = <int>{};
  final Map<int, _UpMeta> _pinnedMeta = <int, _UpMeta>{};
  final Set<int> _muted = <int>{};
  final Map<int, _ScoreEntry> _scores = <int, _ScoreEntry>{};

  bool _loaded = false;

  DynUpRank._storage()
    : _nowSec = _defaultNowSec,
      _loadRaw = _readFromSetting,
      _saveRaw = _writeToSetting;

  /// Pure in-memory instance for deterministic unit testing.
  DynUpRank.inMemory({int Function()? nowSec, String? initialJson})
    : _nowSec = nowSec ?? _defaultNowSec,
      _loadRaw = null,
      _saveRaw = null {
    _loaded = true;
    if (initialJson != null && initialJson.isNotEmpty) {
      _decodeJson(initialJson);
    }
  }

  static int _defaultNowSec() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  static String? _readFromSetting() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.dynUpRankData);
      return raw is String ? raw : null;
    } catch (_) {
      return null;
    }
  }

  static void _writeToSetting(String raw) {
    try {
      GStorage.setting.put(SettingBoxKey.dynUpRankData, raw);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('DynUpRank save failed: $e');
      }
    }
  }

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    final raw = _loadRaw?.call();
    if (raw != null && raw.isNotEmpty) {
      _decodeJson(raw);
    }
  }

  void _decodeJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final pinned = decoded['pinned'];
      if (pinned is List) {
        for (final v in pinned) {
          final mid = v is int ? v : int.tryParse(v.toString());
          if (mid != null && mid > 0 && _pinnedSet.add(mid)) {
            _pinned.add(mid);
          }
        }
      }

      final muted = decoded['muted'];
      if (muted is List) {
        for (final v in muted) {
          final mid = v is int ? v : int.tryParse(v.toString());
          if (mid != null && mid > 0 && !_pinnedSet.contains(mid)) {
            _muted.add(mid);
          }
        }
      }

      final pinnedMeta = decoded['pinnedMeta'];
      if (pinnedMeta is Map) {
        for (final entry in pinnedMeta.entries) {
          final mid = int.tryParse(entry.key.toString());
          final value = entry.value;
          if (mid != null &&
              _pinnedSet.contains(mid) &&
              value is List &&
              value.length >= 2) {
            final uname = value[0]?.toString() ?? '';
            final face = value[1]?.toString() ?? '';
            if (uname.isNotEmpty) {
              _pinnedMeta[mid] = (uname: uname, face: face);
            }
          }
        }
      }

      final scores = decoded['scores'];
      if (scores is Map) {
        for (final entry in scores.entries) {
          final mid = int.tryParse(entry.key.toString());
          final value = entry.value;
          if (mid != null && mid > 0 && value is List && value.length >= 2) {
            final score = (value[0] as num?)?.toDouble();
            final updatedAt = (value[1] as num?)?.toInt();
            if (score != null &&
                score > 0 &&
                updatedAt != null &&
                updatedAt > 0) {
              _scores[mid] = (score: score, updatedAt: updatedAt);
            }
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('DynUpRank decode failed: $e');
      }
    }
  }

  String encodeJson() {
    _ensureLoaded();
    return jsonEncode({
      'pinned': _pinned,
      'pinnedMeta': {
        for (final e in _pinnedMeta.entries)
          e.key.toString(): [e.value.uname, e.value.face],
      },
      'muted': _muted.toList(growable: false),
      'scores': {
        for (final e in _scores.entries)
          e.key.toString(): [
            double.parse(e.value.score.toStringAsFixed(3)),
            e.value.updatedAt,
          ],
      },
    });
  }

  void _save() {
    _saveRaw?.call(encodeJson());
  }

  bool isPinned(int mid) {
    _ensureLoaded();
    return _pinnedSet.contains(mid);
  }

  bool isMuted(int mid) {
    _ensureLoaded();
    return _muted.contains(mid);
  }

  double effectiveScore(int mid, [int? nowSec]) {
    _ensureLoaded();
    final entry = _scores[mid];
    if (entry == null) return 0.0;
    final now = nowSec ?? _nowSec();
    final elapsed = now - entry.updatedAt;
    if (elapsed <= 0) return entry.score;
    return entry.score * math.pow(0.5, elapsed / halfLifeSeconds);
  }

  int localFrequentCount([int? nowSec]) {
    _ensureLoaded();
    final now = nowSec ?? _nowSec();
    final frequent = <int>{};
    for (final mid in _pinned) {
      if (!_muted.contains(mid)) {
        frequent.add(mid);
      }
    }
    for (final mid in _scores.keys) {
      if (!_muted.contains(mid) &&
          !frequent.contains(mid) &&
          effectiveScore(mid, now) >= frequentThreshold) {
        frequent.add(mid);
      }
    }
    return frequent.length;
  }

  bool needsColdStartFallback([int? nowSec]) =>
      localFrequentCount(nowSec) < coldStartTargetCount;

  /// Record a user interaction with an UP (e.g., selecting in sidebar or watching a video).
  void recordVisit(int mid, {double weight = 1.0, int? nowSec}) {
    if (mid <= 0 || weight <= 0) return;
    _ensureLoaded();
    final now = nowSec ?? _nowSec();
    final current = effectiveScore(mid, now);
    _scores[mid] = (score: current + weight, updatedAt: now);
    _pruneScores(now);
    _save();
  }

  void _pruneScores(int now) {
    if (_scores.length <= maxStoredScores) return;
    _scores.removeWhere(
      (_, entry) => now - entry.updatedAt > staleDropSeconds,
    );
    if (_scores.length <= maxStoredScores) return;
    final entries = _scores.entries.toList()
      ..sort(
        (a, b) => effectiveScore(b.key, now).compareTo(
          effectiveScore(a.key, now),
        ),
      );
    _scores
      ..clear()
      ..addEntries(entries.take(maxStoredScores));
  }

  /// Toggle manual "设为常看". Pinning automatically clears muted state.
  bool togglePinned(int mid, {String? uname, String? face}) {
    if (mid <= 0) return false;
    _ensureLoaded();
    if (_pinnedSet.remove(mid)) {
      _pinned.remove(mid);
      _pinnedMeta.remove(mid);
      _save();
      return false;
    }
    _pinnedSet.add(mid);
    _pinned.add(mid);
    if (uname != null && uname.isNotEmpty) {
      _pinnedMeta[mid] = (uname: uname, face: face ?? '');
    }
    _muted.remove(mid);
    _save();
    return true;
  }

  /// Refresh cached avatar/name for already-pinned UPs when fresh items arrive.
  void syncPinnedMeta(Iterable<UpItem> items) {
    _ensureLoaded();
    if (_pinnedSet.isEmpty) return;
    bool changed = false;
    for (final item in items) {
      final mid = item.mid;
      if (!_pinnedSet.contains(mid)) continue;
      final uname = item.uname ?? '';
      if (uname.isEmpty) continue;
      final face = item.face ?? '';
      final prev = _pinnedMeta[mid];
      if (prev == null || prev.uname != uname || prev.face != face) {
        _pinnedMeta[mid] = (uname: uname, face: face);
        changed = true;
      }
    }
    if (changed) _save();
  }

  /// Return cached UpItem placeholders for pinned UPs so they remain visible
  /// even when omitted from the first portal page.
  List<UpItem> cachedPinnedUpItems() {
    _ensureLoaded();
    final items = <UpItem>[];
    for (final mid in _pinned) {
      final meta = _pinnedMeta[mid];
      if (meta != null) {
        items.add(
          UpItem(
            mid: mid,
            uname: meta.uname,
            face: meta.face,
            hasUpdate: false,
          ),
        );
      }
    }
    return items;
  }

  /// Merge supplemental UP lists into [primary] by mid without duplicates.
  /// If a supplemental entry carries `hasUpdate == true`, upgrade the existing
  /// entry's `hasUpdate` flag so unread indicators are never lost on pagination.
  static List<UpItem> mergeUpLists({
    required List<UpItem> primary,
    required Iterable<UpItem> supplemental,
  }) {
    final result = <UpItem>[];
    final byMid = <int, UpItem>{};
    for (final item in primary) {
      if (item.mid <= 0) continue;
      final existing = byMid[item.mid];
      if (existing == null) {
        byMid[item.mid] = item;
        result.add(item);
      } else if (item.hasUpdate == true) {
        existing.hasUpdate = true;
      }
    }
    for (final item in supplemental) {
      if (item.mid <= 0) continue;
      final existing = byMid[item.mid];
      if (existing == null) {
        byMid[item.mid] = item;
        result.add(item);
      } else {
        if (item.hasUpdate == true) {
          existing.hasUpdate = true;
        }
        if ((existing.uname == null || existing.uname!.isEmpty) &&
            item.uname != null &&
            item.uname!.isNotEmpty) {
          existing.uname = item.uname;
        }
        if ((existing.face == null || existing.face!.isEmpty) &&
            item.face != null &&
            item.face!.isNotEmpty) {
          existing.face = item.face;
        }
      }
    }
    return result;
  }

  /// Toggle "不再推上来". Muting automatically clears pinned state.
  bool toggleMuted(int mid) {
    if (mid <= 0) return false;
    _ensureLoaded();
    if (_muted.remove(mid)) {
      _save();
      return false;
    }
    _muted.add(mid);
    if (_pinnedSet.remove(mid)) {
      _pinned.remove(mid);
      _pinnedMeta.remove(mid);
    }
    _save();
    return true;
  }

  void sortUpList(
    List<UpItem> upList, {
    Map<int, int>? origOrder,
    List<int>? officialAttentionMids,
    int? nowSec,
  }) {
    if (upList.length <= 1) return;
    _ensureLoaded();
    final now = nowSec ?? _nowSec();
    final localCount = localFrequentCount(now);

    final officialFallbackRank = <int, int>{};
    if (localCount < coldStartTargetCount &&
        officialAttentionMids != null &&
        officialAttentionMids.isNotEmpty) {
      final need = coldStartTargetCount - localCount;
      for (final mid in officialAttentionMids) {
        if (mid <= 0 ||
            _muted.contains(mid) ||
            _pinnedSet.contains(mid) ||
            effectiveScore(mid, now) >= frequentThreshold ||
            officialFallbackRank.containsKey(mid)) {
          continue;
        }
        officialFallbackRank[mid] = officialFallbackRank.length;
        if (officialFallbackRank.length >= need) break;
      }
    }

    final pinnedOrder = <int, int>{
      for (int i = 0; i < _pinned.length; i++) _pinned[i]: i,
    };
    final fallbackIdx = <int, int>{
      for (int i = 0; i < upList.length; i++) upList[i].mid: i,
    };

    int tierOf(UpItem item) {
      final mid = item.mid;
      if (_muted.contains(mid)) return 4;
      final hasUpdate = item.hasUpdate ?? false;
      final isFrequent =
          pinnedOrder.containsKey(mid) ||
          effectiveScore(mid, now) >= frequentThreshold ||
          officialFallbackRank.containsKey(mid);
      if (hasUpdate && isFrequent) return 0;
      if (hasUpdate) return 1;
      if (isFrequent) return 2;
      return 3;
    }

    int origOf(int mid) => origOrder?[mid] ?? fallbackIdx[mid] ?? 0;

    upList.sort((a, b) {
      final tierA = tierOf(a);
      final tierB = tierOf(b);
      if (tierA != tierB) return tierA.compareTo(tierB);

      final midA = a.mid;
      final midB = b.mid;

      if (tierA == 0 || tierA == 2) {
        final pinA = pinnedOrder[midA];
        final pinB = pinnedOrder[midB];
        if (pinA != null || pinB != null) {
          if (pinA == null) return 1;
          if (pinB == null) return -1;
          return pinA.compareTo(pinB);
        }

        final scoreA = effectiveScore(midA, now);
        final scoreB = effectiveScore(midB, now);
        final autoA = scoreA >= frequentThreshold;
        final autoB = scoreB >= frequentThreshold;
        if (autoA != autoB) return autoA ? -1 : 1;
        if (autoA && (scoreA - scoreB).abs() > 1e-9) {
          return scoreB.compareTo(scoreA);
        }

        final offA = officialFallbackRank[midA];
        final offB = officialFallbackRank[midB];
        if (offA != null && offB != null && offA != offB) {
          return offA.compareTo(offB);
        }
        return origOf(midA).compareTo(origOf(midB));
      }

      if (tierA == 1 || tierA == 3) {
        final scoreA = effectiveScore(midA, now);
        final scoreB = effectiveScore(midB, now);
        if ((scoreA - scoreB).abs() > 1e-9) {
          return scoreB.compareTo(scoreA);
        }
        return origOf(midA).compareTo(origOf(midB));
      }

      return origOf(midA).compareTo(origOf(midB));
    });
  }
}
