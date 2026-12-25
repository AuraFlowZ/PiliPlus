import 'dart:async';

import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/common/common_data_controller.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/dyn_up_rank.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show TabController;

class DynamicsController
    extends CommonDataController<FollowUpModel, FollowUpModel>
    with GetSingleTickerProviderStateMixin, AccountMixin {
  late final TabController tabController;

  final Set<int> tempBannedList = <int>{};

  String? _offset;
  late int _page = 1;
  late bool _isEnd = false;
  final Map<int, int> _upOrigOrder = <int, int>{};
  List<UpItem>? _officialAttentionItems;
  late int hostMid = -1, currentMid = -1;
  late bool showLiveUp = Pref.expandDynLivePanel;
  late final _showAllUp = Pref.dynamicsShowAllFollowedUp;

  final upPanelPosition = Pref.upPanelPosition;

  @override
  final AccountService accountService = Get.find<AccountService>();

  DynamicsTabController? get controller {
    try {
      return Get.find<DynamicsTabController>(
        tag: DynamicsTabType.values[tabController.index].name,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void onInit() {
    super.onInit();
    tabController = TabController(
      vsync: this,
      length: DynamicsTabType.values.length,
      initialIndex: Pref.defaultDynamicTypeIndex,
    );
    queryData();
  }

  void _jumpToTab(int mid) {
    tabController.index = mid == -1 ? 0 : 4;
  }

  void onSelectUp(int mid) {
    if (currentMid == mid) {
      _jumpToTab(mid);
      if (mid == -1) {
        singleRefresh();
      }
      controller?.onReload();
      return;
    }

    if (mid != -1) {
      hostMid = mid;
      if (mid != Accounts.main.mid) {
        DynUpRank.instance.recordVisit(mid, weight: 2.0);
      }
      try {
        Get.find<DynamicsTabController>(
          tag: DynamicsTabType.up.name,
        ).onReload();
      } catch (_) {}
    }

    currentMid = mid;
    _jumpToTab(mid);
  }

  Future<void> singleRefresh() {
    if (_showAllUp) {
      _page = 1;
    }
    _offset = null;
    _isEnd = false;
    return super.onRefresh();
  }

  @override
  Future<void> onRefresh() {
    final controller = this.controller;
    if (controller != null) {
      singleRefresh();
      return controller.onRefresh();
    }
    return singleRefresh();
  }

  @override
  Future<void> showRefresh() {
    final controller = this.controller;
    if (controller != null) {
      singleRefresh();
      return controller.showRefresh();
    }
    return singleRefresh();
  }

  @override
  void animateToTop() {
    controller?.animateToTop();
    scrollController.animToTop();
  }

  @override
  void toTopOrRefresh() {
    final ctr = controller;
    if (ctr?.scrollController.hasClients == true) {
      if (ctr!.scrollController.position.pixels == 0) {
        if (scrollController.hasClients &&
            scrollController.position.pixels != 0) {
          scrollController.animToTop();
        }
        EasyThrottle.throttle(
          'topOrRefresh',
          const Duration(milliseconds: 500),
          showRefresh,
        );
      } else {
        animateToTop();
      }
    } else {
      super.toTopOrRefresh();
    }
  }

  @override
  void onClose() {
    tabController.dispose();
    super.onClose();
  }

  @override
  void onChangeAccount(bool isLogin) {
    _officialAttentionItems = null;
    _upOrigOrder.clear();
    onReload();
  }

  void _sortUpList(List<UpItem>? upList) {
    if (upList == null || upList.length <= 1) return;
    DynUpRank.instance.sortUpList(
      upList,
      origOrder: _upOrigOrder,
      officialAttentionMids: _officialAttentionItems
          ?.map((e) => e.mid)
          .toList(growable: false),
    );
  }

  void resortUpList() {
    if (loadingState.value case Success(:final response)) {
      if (response.upList case final upList? when upList.isNotEmpty) {
        _sortUpList(upList);
        loadingState.refresh();
      }
    }
  }

  Future<void> _ensureOfficialAttentionFallback() async {
    if (_officialAttentionItems != null || !Accounts.main.isLogin) {
      return;
    }
    try {
      final res = await DynamicsHttp.followings(
        vmid: Accounts.main.mid,
        pn: 1,
        ps: 50,
        orderType: 'attention',
      );
      if (res case Success(:final response)) {
        _officialAttentionItems = response.upList
            ?.where((e) => e.mid > 0)
            .toList(growable: false);
      }
    } catch (_) {}
  }

  @override
  Future<LoadingState<FollowUpModel>> customGetData() async {
    if (_offset == null) {
      late final LoadingState<FollowUpModel> followUpRes;
      await Future.wait([
        DynamicsHttp.followUp().then((res) => followUpRes = res),
        _ensureOfficialAttentionFallback(),
      ]);
      return followUpRes;
    }
    if (_showAllUp) {
      return DynamicsHttp.followings(
        vmid: Accounts.main.mid,
        pn: _page,
        orderType: 'attention',
        ps: 50,
      );
    } else {
      return DynamicsHttp.dynUpList(_offset);
    }
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    if (!isRefresh && _isEnd) return Future.value();
    return super.queryData(isRefresh);
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<FollowUpModel> response) {
    final res = response.response;

    if (_showAllUp) {
      if (res.upList?.isNotEmpty != true) {
        _isEnd = true;
      }
    } else {
      _offset = res.offset;
      if (res.hasMore != true || _offset.isNullOrEmpty) {
        _isEnd = true;
      }
    }

    if (isRefresh) {
      _upOrigOrder.clear();
      final portalList = res.upList ?? <UpItem>[];
      final supplemental = <UpItem>[
        ...?_officialAttentionItems?.map(
          (e) => UpItem(
            mid: e.mid,
            uname: e.uname,
            face: e.face,
            hasUpdate: false,
          ),
        ),
        ...DynUpRank.instance.cachedPinnedUpItems(),
      ];
      final merged = DynUpRank.mergeUpLists(
        primary: portalList,
        supplemental: supplemental,
      );
      DynUpRank.instance.syncPinnedMeta(merged);
      for (final item in merged) {
        _upOrigOrder.putIfAbsent(item.mid, () => _upOrigOrder.length);
      }
      _sortUpList(merged);
      res.upList = merged;
      if (_showAllUp) {
        _offset = '';
      }
      loadingState.value = response;
    } else {
      if (_showAllUp) {
        _page++;
      }

      if (res.upList case final upList? when upList.isNotEmpty) {
        final currentList = loadingState.value.data.upList ?? <UpItem>[];
        final merged = DynUpRank.mergeUpLists(
          primary: currentList,
          supplemental: upList,
        );
        DynUpRank.instance.syncPinnedMeta(upList);
        for (final item in merged) {
          _upOrigOrder.putIfAbsent(item.mid, () => _upOrigOrder.length);
        }
        _sortUpList(merged);
        loadingState.value.data.upList = merged;
        loadingState.refresh();
      }
    }

    return true;
  }
}
