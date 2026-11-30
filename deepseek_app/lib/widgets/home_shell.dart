// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_prefs.dart';
import '../core/app_log.dart';
import '../pages/api_keys_page.dart';
import '../pages/overview_page.dart';
import '../pages/profile_page.dart';
import '../pages/recharge_page.dart';
import '../pages/recharge_records_page.dart';
import 'glass_nav_bar.dart';
import 'liquid_nav_bar.dart';
import 'update_dialog.dart';

/// 主页壳，承载底部导航与各功能页。
///
/// 用 PageView 保活所有页面：切 tab 时页面不会被销毁重建，
/// 滚动位置、展开状态和已加载数据都保留，配合本地缓存避免重复请求。
class HomeShell extends StatefulWidget {
  final VoidCallback onLogout;

  const HomeShell({super.key, required this.onLogout});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;
  late final PageController _pageController;
  late final List<Widget> _pages;

  Timer? _updateTimer;

  /// 内容向下滚动时隐藏悬浮导航栏，向上滚动时恢复。
  bool _navHidden = false;

  /// 上一次的滚动像素，用于判断滚动方向（优先于已废弃的 notification.direction）。
  double _lastScrollPixels = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _pages = [
      const OverviewPage(),
      const RechargePage(),
      const ApiKeysPage(),
      const RechargeRecordsPage(),
      ProfilePage(onLogout: widget.onLogout),
    ];

    // 启动后延迟几秒再查更新：先让首页数据加载完，别一进来就抢带宽。
    if (appPrefs.autoCheckUpdate) {
      _updateTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        appLog.info('Update', '启动自动检查更新');
        checkForUpdate(context);
      });
    }
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _selectPage(int index) {
    if (index == _currentIndex) return;
    setState(() {
      _currentIndex = index;
      _navHidden = false;
    });
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  /// 监听任意子页的滚动，驱动悬浮导航栏隐藏/恢复。
  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      final pixels = notification.metrics.pixels;
      final delta = pixels - _lastScrollPixels;
      _lastScrollPixels = pixels;
      // pixels 变大 = 手指向上滑 / 内容上移 → 隐藏；
      // pixels 变小 = 手指向下滑 / 内容下移 → 恢复。
      // 用小阈值过滤列表回弹时的微小抖动。
      if (delta > 6 && !_navHidden) {
        setState(() => _navHidden = true);
      } else if (delta < -6 && _navHidden) {
        setState(() => _navHidden = false);
      }
    }
    // 返回 false 让子页继续处理自己的滚动。
    return false;
  }

  void _onPositionChanged(GlassNavPosition position) {
    appPrefs.navBarPosition = position;
    appPrefs.save();
  }

  static const List<NavigationDestination> _destinations = [
    NavigationDestination(
      icon: Icon(Icons.space_dashboard_outlined),
      selectedIcon: Icon(Icons.space_dashboard),
      label: '概览',
    ),
    NavigationDestination(
      icon: Icon(Icons.payments_outlined),
      selectedIcon: Icon(Icons.payments),
      label: '充值',
    ),
    NavigationDestination(
      icon: Icon(Icons.key_outlined),
      selectedIcon: Icon(Icons.key),
      label: 'API Key',
    ),
    NavigationDestination(
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long),
      label: '充值记录',
    ),
    NavigationDestination(
      icon: Icon(Icons.person_outline),
      selectedIcon: Icon(Icons.person),
      label: '我的',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: navBarStyleNotifier,
      builder: (context, style, _) {
        // liquid 与 glass 都是悬浮栏，页面需延伸到栏后并留出底部空间；
        // standard 用系统底部栏，页面不需要额外留白。
        final floating = style == 'liquid' || style == 'glass';
        final liquid = style == 'liquid';
        final glass = style == 'glass';
        final bottomPad = MediaQuery.viewPaddingOf(context).bottom;
        return Scaffold(
          // 悬浮样式下页面延伸到栏后面，玻璃才能透出下层内容。
          extendBody: floating,
          body: NotificationListener<ScrollNotification>(
            // 只有自研 glass 用手写的显隐；liquid 交给包自身的滚动折叠。
            onNotification: glass ? _onScrollNotification : null,
            child: Stack(
              children: [
                PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (final page in _pages)
                      Padding(
                        // 悬浮栏浮在页面上，给底部留出空间，
                        // 保证「我的」页最后一个退出登录卡片能完整滚出来点到。
                        padding: EdgeInsets.only(
                          bottom: floating ? 96 + bottomPad : 0,
                        ),
                        child: page,
                      ),
                  ],
                ),
                if (liquid)
                  LiquidNavBar(
                    selectedIndex: _currentIndex,
                    onDestinationSelected: _selectPage,
                    destinations: _destinations,
                  )
                else if (glass)
                  GlassNavBar(
                    selectedIndex: _currentIndex,
                    onDestinationSelected: _selectPage,
                    destinations: _destinations,
                    hidden: _navHidden,
                    position: appPrefs.navBarPosition,
                    onPositionChanged: _onPositionChanged,
                  ),
              ],
            ),
          ),
          bottomNavigationBar: floating
              ? null
              : NavigationBar(
                  selectedIndex: _currentIndex,
                  onDestinationSelected: _selectPage,
                  destinations: _destinations,
                ),
        );
      },
    );
  }
}
