import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/utils/dyn_up_rank.dart';
import 'package:flutter_test/flutter_test.dart';

UpItem _up(int mid, {bool hasUpdate = false}) =>
    UpItem(mid: mid, uname: 'up_$mid', face: '', hasUpdate: hasUpdate);

void main() {
  const baseNow = 1800000000;

  test('orders 5 tiers correctly: freq+dot -> other+dot -> freq -> other -> muted', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    rank.togglePinned(10); // frequent, hasUpdate
    rank.recordVisit(20, weight: 4.0, nowSec: baseNow); // frequent, no update
    rank.toggleMuted(30); // muted, even with update

    final list = [
      _up(40, hasUpdate: false), // other, no update
      _up(30, hasUpdate: true), // muted, has update
      _up(20, hasUpdate: false), // frequent, no update
      _up(50, hasUpdate: true), // other, has update (allowed to rise)
      _up(10, hasUpdate: true), // frequent, has update
    ];

    rank.sortUpList(list, nowSec: baseNow);
    expect(list.map((e) => e.mid).toList(), [10, 50, 20, 40, 30]);
  });

  test('within frequent tiers, pinned precedes auto-frequent and higher score wins', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    rank.togglePinned(1);
    rank.togglePinned(2);
    rank.recordVisit(3, weight: 5.0, nowSec: baseNow);
    rank.recordVisit(4, weight: 8.0, nowSec: baseNow);

    final list = [
      _up(3, hasUpdate: true),
      _up(2, hasUpdate: true),
      _up(4, hasUpdate: true),
      _up(1, hasUpdate: true),
    ];

    rank.sortUpList(list, nowSec: baseNow);
    expect(list.map((e) => e.mid).toList(), [1, 2, 4, 3]);
  });

  test('cold-start fallback promotes official attention UPs and respects mute', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    rank.togglePinned(100);
    rank.toggleMuted(200);

    final list = [
      _up(300, hasUpdate: false), // other
      _up(200, hasUpdate: true), // muted (must stay at bottom despite official list)
      _up(201, hasUpdate: false), // official attention #1
      _up(202, hasUpdate: true), // official attention #2
      _up(301, hasUpdate: true), // other with red dot
      _up(100, hasUpdate: false), // pinned local frequent
    ];

    rank.sortUpList(
      list,
      officialAttentionMids: [200, 201, 202],
      nowSec: baseNow,
    );
    // Tier 0: 202 (official freq + dot)
    // Tier 1: 301 (other + dot)
    // Tier 2: 100 (pinned), 201 (official freq)
    // Tier 3: 300 (other)
    // Tier 4: 200 (muted)
    expect(list.map((e) => e.mid).toList(), [202, 301, 100, 201, 300, 200]);
  });

  test('cold-start fallback fades out once local frequent count reaches target', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    for (int i = 1; i <= DynUpRank.coldStartTargetCount; i++) {
      rank.togglePinned(i);
    }
    expect(rank.needsColdStartFallback(baseNow), isFalse);

    final list = [
      _up(900, hasUpdate: false),
      _up(901, hasUpdate: false), // in official list, should NOT be promoted
    ];
    rank.sortUpList(
      list,
      officialAttentionMids: [901],
      nowSec: baseNow,
    );
    expect(list.map((e) => e.mid).toList(), [900, 901]);
  });

  test('visit scores decay over 30-day half-life', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    rank.recordVisit(10, weight: 4.0, nowSec: baseNow);
    expect(rank.effectiveScore(10, baseNow), closeTo(4.0, 1e-6));

    final after30Days = baseNow + 30 * 86400;
    expect(rank.effectiveScore(10, after30Days), closeTo(2.0, 1e-6));
    expect(rank.localFrequentCount(after30Days), 0);
  });

  test('pin and mute are mutually exclusive and persist via JSON round-trip', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    expect(rank.togglePinned(42), isTrue);
    expect(rank.isPinned(42), isTrue);
    expect(rank.isMuted(42), isFalse);

    expect(rank.toggleMuted(42), isTrue);
    expect(rank.isMuted(42), isTrue);
    expect(rank.isPinned(42), isFalse);

    rank.recordVisit(77, weight: 3.5, nowSec: baseNow);
    final restored = DynUpRank.inMemory(
      nowSec: () => baseNow,
      initialJson: rank.encodeJson(),
    );
    expect(restored.isMuted(42), isTrue);
    expect(restored.isPinned(42), isFalse);
    expect(restored.effectiveScore(77, baseNow), closeTo(3.5, 1e-3));
  });

  test('pinned metadata persists via JSON and syncs fresh items', () {
    final rank = DynUpRank.inMemory(nowSec: () => baseNow);
    rank.togglePinned(101, uname: 'Alice', face: 'https://img/a.jpg');
    rank.togglePinned(102);
    rank.syncPinnedMeta([
      UpItem(mid: 102, uname: 'Bob', face: 'https://img/b.jpg'),
    ]);

    final restored = DynUpRank.inMemory(
      nowSec: () => baseNow,
      initialJson: rank.encodeJson(),
    );
    final cached = restored.cachedPinnedUpItems();
    expect(cached.map((e) => e.mid).toList(), [101, 102]);
    expect(cached.map((e) => e.uname).toList(), ['Alice', 'Bob']);
  });

  test('mergeUpLists deduplicates by mid and upgrades hasUpdate from later pages', () {
    final merged = DynUpRank.mergeUpLists(
      primary: [_up(1, hasUpdate: false), _up(2, hasUpdate: true)],
      supplemental: [
        _up(1, hasUpdate: true), // later uplist page reports unread update
        _up(2, hasUpdate: false), // must not downgrade existing true
        _up(3, hasUpdate: false),
      ],
    );
    expect(merged.map((e) => e.mid).toList(), [1, 2, 3]);
    expect(merged[0].hasUpdate, isTrue);
    expect(merged[1].hasUpdate, isTrue);
    expect(merged[2].hasUpdate, isFalse);
  });
}
