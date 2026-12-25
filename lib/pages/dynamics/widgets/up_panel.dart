import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/live_follow/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/dyn_up_rank.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class UpPanel extends StatefulWidget {
  const UpPanel({
    super.key,
    required this.upData,
    required this.dynamicsController,
  });

  final FollowUpModel upData;
  final DynamicsController dynamicsController;

  @override
  State<UpPanel> createState() => _UpPanelState();
}

class _UpPanelState extends State<UpPanel> {
  late final controller = widget.dynamicsController;
  late final isTop = controller.upPanelPosition == UpPanelPosition.top;

  void toFollowPage() => Get.to(const LiveFollowPage());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final upData = widget.upData;
    final upList = upData.upList;
    final liveList = upData.liveUsers?.items;
    return CustomScrollView(
      scrollDirection: isTop ? .horizontal : .vertical,
      physics: const AlwaysScrollableScrollPhysics(),
      controller: controller.scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: InkWell(
            onTap: () => setState(() {
              controller.showLiveUp = !controller.showLiveUp;
            }),
            onLongPress: toFollowPage,
            onSecondaryTap: PlatformUtils.isMobile ? null : toFollowPage,
            child: Container(
              alignment: .center,
              height: isTop ? 76 : 60,
              padding: isTop ? const .only(left: 12, right: 6) : null,
              child: Text.rich(
                textAlign: .center,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.primary,
                ),
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Live(${upData.liveUsers?.count ?? 0})',
                    ),
                    if (!isTop) ...[
                      const TextSpan(text: '\n'),
                      WidgetSpan(
                        alignment: .middle,
                        child: Icon(
                          controller.showLiveUp
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 12,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ] else
                      WidgetSpan(
                        alignment: .middle,
                        child: Icon(
                          controller.showLiveUp
                              ? Icons.keyboard_arrow_right
                              : Icons.keyboard_arrow_left,
                          color: theme.colorScheme.primary,
                          size: 14,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (controller.showLiveUp && liveList != null && liveList.isNotEmpty)
          SliverList.builder(
            itemCount: liveList.length,
            itemBuilder: (context, index) {
              return upItemBuild(theme, liveList[index]);
            },
          ),
        SliverToBoxAdapter(
          child: upItemBuild(theme, UpItem(face: '', uname: '全部动态', mid: -1)),
        ),
        SliverToBoxAdapter(
          child: Obx(
            () => upItemBuild(
              theme,
              UpItem(
                uname: '我',
                face: controller.accountService.face.value,
                mid: Accounts.main.mid,
              ),
            ),
          ),
        ),
        if (upList != null && upList.isNotEmpty)
          SliverList.builder(
            itemCount: upList.length,
            itemBuilder: (context, index) {
              return upItemBuild(theme, upList[index]);
            },
          ),
        if (!isTop) const SliverToBoxAdapter(child: SizedBox(height: 200)),
      ],
    );
  }

  void _onSelect(UpItem item) {
    item.hasUpdate = false;
    controller.onSelectUp(item.mid);
    setState(() {});
  }

  void _showUpMenu(BuildContext context, UpItem item, Offset offset) {
    final isPinned = DynUpRank.instance.isPinned(item.mid);
    final isMuted = DynUpRank.instance.isMuted(item.mid);
    showMenu(
      context: context,
      position: PageUtils.menuPosition(offset),
      items: <PopupMenuEntry<Never>>[
        PopupMenuItem(
          height: 42,
          onTap: () => Get.toNamed('/member?mid=${item.mid}'),
          child: const Row(
            spacing: 8,
            children: [
              Icon(Icons.person_outline, size: 18),
              Text('进入空间', style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
        PopupMenuItem(
          height: 42,
          onTap: () {
            final pinned = DynUpRank.instance.togglePinned(
              item.mid,
              uname: item.uname,
              face: item.face,
            );
            controller.resortUpList();
            SmartDialog.showToast(pinned ? '已设为常看 UP' : '已取消常看');
          },
          child: Row(
            spacing: 8,
            children: [
              Icon(isPinned ? Icons.star : Icons.star_outline, size: 18),
              Text(
                isPinned ? '取消常看' : '设为常看',
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          height: 42,
          onTap: () {
            final muted = DynUpRank.instance.toggleMuted(item.mid);
            controller.resortUpList();
            SmartDialog.showToast(muted ? '以后不再将该 UP 推上来' : '已恢复推荐该 UP');
          },
          child: Row(
            spacing: 8,
            children: [
              Icon(
                isMuted ? Icons.restore : Icons.vertical_align_bottom,
                size: 18,
              ),
              Text(
                isMuted ? '恢复推荐' : '不再推上来',
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget upItemBuild(ThemeData theme, UpItem item) {
    final currentMid = controller.currentMid;
    final isLive = item is LiveUserItem;
    final isCurrent = isLive || currentMid == item.mid || currentMid == -1;

    final isAll = item.mid == -1;
    final isSelf = !isAll && !isLive && item.mid == Accounts.main.mid;
    final canManage = !isAll && !isSelf && !isLive;
    final isPinned = canManage && DynUpRank.instance.isPinned(item.mid);
    final isMuted = canManage && DynUpRank.instance.isMuted(item.mid);
    void toMemberPage() => Get.toNamed('/member?mid=${item.mid}');

    Widget avatar;
    if (isAll) {
      avatar = DecoratedBox(
        decoration: const BoxDecoration(
          shape: .circle,
          color: Color(0xFF5CB67B),
        ),
        child: Image.asset(
          width: 38,
          height: 38,
          cacheWidth: 38.cacheSize(context),
          Assets.logo2,
          color: Colors.white,
        ),
      );
    } else {
      avatar = Padding(
        padding: const .symmetric(horizontal: 4),
        child: NetworkImgLayer(
          width: 38,
          height: 38,
          src: item.face,
          type: .avatar,
        ),
      );
      if (isLive) {
        avatar = Stack(
          clipBehavior: .none,
          children: [
            avatar,
            Positioned(
              top: isLive && !isTop ? -5 : 0,
              right: -6,
              child: Badge(
                label: const Text(' Live '),
                textColor: theme.colorScheme.onSecondaryContainer,
                backgroundColor: theme.colorScheme.secondaryContainer
                    .withValues(alpha: 0.75),
              ),
            ),
          ],
        );
      } else if ((!isMuted && (item.hasUpdate ?? false)) || isPinned) {
        avatar = Stack(
          clipBehavior: .none,
          children: [
            avatar,
            if (!isMuted && (item.hasUpdate ?? false))
              Positioned(
                top: 0,
                right: 4,
                child: Badge(
                  smallSize: 8.5,
                  backgroundColor: Colors.redAccent,
                ),
              ),
            if (isPinned)
              Positioned(
                bottom: -2,
                right: 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: theme.colorScheme.surface,
                  ),
                  child: Icon(
                    Icons.star_rounded,
                    size: 13,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
          ],
        );
      }
    }

    return SizedBox(
      height: 76,
      width: isTop ? 70 : null,
      child: Builder(
        builder: (itemContext) => InkWell(
          onTap: () {
            feedBack();
            if (isLive) {
              PageUtils.toLiveRoom(item.roomId);
            } else {
              _onSelect(item);
            }
          },
          // onDoubleTap: isLive ? () => _onSelect(data) : null,
          onLongPress: canManage
              ? (PlatformUtils.isMobile
                    ? () {
                        final box =
                            itemContext.findRenderObject() as RenderBox?;
                        if (box != null) {
                          _showUpMenu(
                            itemContext,
                            item,
                            box.localToGlobal(box.size.center(Offset.zero)),
                          );
                        }
                      }
                    : null)
              : (!isAll ? toMemberPage : null),
          onSecondaryTap: !canManage && !isAll && !PlatformUtils.isMobile
              ? toMemberPage
              : null,
          onSecondaryTapUp: canManage && !PlatformUtils.isMobile
              ? (details) =>
                    _showUpMenu(itemContext, item, details.globalPosition)
              : null,
          child: Opacity(
            opacity: isMuted ? 0.45 : (isCurrent ? 1 : 0.6),
            child: Column(
              spacing: 4,
              mainAxisSize: .min,
              mainAxisAlignment: .center,
              children: [
                avatar,
                Padding(
                  padding: const .symmetric(horizontal: 4),
                  child: Text(
                    isTop ? '${item.uname}\n' : item.uname!,
                    maxLines: 2,
                    textAlign: .center,
                    overflow: .ellipsis,
                    style: TextStyle(
                      color: currentMid == item.mid
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                      height: 1.1,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
