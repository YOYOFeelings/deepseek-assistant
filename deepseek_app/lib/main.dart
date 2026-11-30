// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_colors.dart';
import 'core/app_log.dart';
import 'core/app_prefs.dart';
import 'core/certificate_guard.dart';
import 'core/native_bridge.dart';
import 'core/provenance.dart';
import 'core/service_locator.dart';
import 'core/web_session.dart';
import 'pages/login_page.dart';
import 'widgets/home_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 装证书守卫：拒绝抓包用的自签名/私有 CA，防止令牌与请求被中间人截获。
  CertificateGuard.install();

  // 先装日志与全局异常兜底，后面任何一步出错都能留下记录，
  // 不会出现「点一下就闪退、什么都没有」的情况。
  AppLog.installGlobalHandlers();
  await AppLog.instance.load();
  await appPrefs.load();

  appLog.info('Boot', 'Deepseek KRY ${Provenance.appVersion} 启动');
  debugPrint(Provenance.bootBanner);

  // 注册原生 5 线程下载的进度回调（原生→Dart 单向推送）。
  NativeBridge.installProgressListener();

  await deepSeekApi.restore();
  await dataCache.init();
  runApp(const DeepSeekApp());
}

class DeepSeekApp extends StatelessWidget {
  const DeepSeekApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueNotifierBuilder(
      builder: (context, themeMode, setTheme) => MaterialApp(
        title: Provenance.appName,
        debugShowCheckedModeBanner: false,
        // 日期选择器等系统组件跟随中文，否则会出现英文的 Cancel / OK。
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        themeMode: themeMode,
        theme: _buildTheme(AppColors.lightScheme()),
        darkTheme: _buildTheme(AppColors.darkScheme()),
        home: const AuthGate(),
      ),
    );
  }

  ThemeData _buildTheme(ColorScheme colorScheme) => ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        appBarTheme: const AppBarTheme(centerTitle: true),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: AppStyles.cardBorderRadius,
          ),
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            // 统一用淡入 + 轻微上移，比默认的整屏横推轻一些。
            TargetPlatform.android: _FadeThroughTransitionBuilder(),
            TargetPlatform.iOS: _FadeThroughTransitionBuilder(),
          },
        ),
      );
}

/// 页面切换动画：淡入 + 8px 上移，曲线偏缓，不会有生硬的推屏感。
class _FadeThroughTransitionBuilder extends PageTransitionsBuilder {
  const _FadeThroughTransitionBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// 主题模式状态，避免在工程里引入额外的状态管理依赖。
///
/// 监听全局 notifier，设置页改完立即生效；同时写回本地，下次启动还是这个模式。
class ValueNotifierBuilder extends StatelessWidget {
  final Widget Function(BuildContext, ThemeMode, void Function(ThemeMode))
      builder;

  const ValueNotifierBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, mode, _) => builder(context, mode, (next) {
        themeModeNotifier.value = next;
        appPrefs.themeMode = next;
        appPrefs.save();
      }),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late bool _isLoggedIn;

  /// 与 API 层共用同一份幂等门闩：同一凭证的多次 401 只清一次会话。
  String? _clearedToken;

  @override
  void initState() {
    super.initState();
    _isLoggedIn = deepSeekApi.isLoggedIn;
    // 任何接口拿到 401 / 凭证失效，都自动退回登录页，而不是留在一堆报错的页面里。
    deepSeekApi.onAuthExpired = _handleAuthExpired;
  }

  @override
  void dispose() {
    deepSeekApi.onAuthExpired = null;
    super.dispose();
  }

  void _handleAuthExpired(String? token) {
    // 换账号时旧凭证的 401 带的是旧 token，不能清掉刚登录的新会话。
    if (token != deepSeekApi.token) return;
    if (_clearedToken == token) return;
    _clearedToken = token;
    // 可能在任意异步回调里触发，等这一帧结束再改状态。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _isLoggedIn = false);
      dataCache.clear();
      WebSession.clear();
      appLog.warn('Auth', '凭证失效，已自动退回登录页');
    });
  }

  /// 登录成功后按新 token 重新加载缓存，避免换账号串数据。
  Future<void> _handleLogin() async {
    _clearedToken = null;
    await dataCache.init();
    if (mounted) setState(() => _isLoggedIn = true);
  }

  /// 退出登录要把三份状态一起清掉，否则会「退不干净」：
  /// 1. 内存里的 token；2. 本地缓存快照；3. 内嵌网页的 cookie / localStorage。
  Future<void> _handleLogout() async {
    setState(() => _isLoggedIn = false);
    await Future.wait([
      dataCache.clear(),
      WebSession.clear(),
    ]);
    appLog.info('Auth', '已退出登录');
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      child: _isLoggedIn
          ? HomeShell(key: const ValueKey('home'), onLogout: _handleLogout)
          : LoginPage(key: const ValueKey('login'), onLogin: _handleLogin),
    );
  }
}
