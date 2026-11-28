import 'package:flutter/material.dart';

import 'core/app_colors.dart';
import 'core/service_locator.dart';
import 'pages/login_page.dart';
import 'widgets/home_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
        title: 'DeepSeek 助手',
        debugShowCheckedModeBanner: false,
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
      );
}

/// 主题模式状态，避免在工程里引入额外的状态管理依赖。
class ValueNotifierBuilder extends StatefulWidget {
  final Widget Function(BuildContext, ThemeMode, void Function(ThemeMode)) builder;

  const ValueNotifierBuilder({super.key, required this.builder});

  @override
  State<ValueNotifierBuilder> createState() => _ValueNotifierBuilderState();
}

class _ValueNotifierBuilderState extends State<ValueNotifierBuilder> {
  ThemeMode _mode = ThemeMode.system;

  void _setMode(ThemeMode mode) => setState(() => _mode = mode);

  @override
  Widget build(BuildContext context) => widget.builder(context, _mode, _setMode);
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late bool _isLoggedIn;

  @override
  void initState() {
    super.initState();
    _isLoggedIn = deepSeekApi.isLoggedIn;
  }

  /// 登录成功后按新 token 重新加载缓存，避免换账号串数据。
  Future<void> _handleLogin() async {
    await dataCache.init();
    if (mounted) setState(() => _isLoggedIn = true);
  }

  void _handleLogout() {
    dataCache.clear();
    setState(() => _isLoggedIn = false);
  }

  @override
  Widget build(BuildContext context) {
    return _isLoggedIn
        ? HomeShell(onLogout: _handleLogout)
        : LoginPage(onLogin: _handleLogin);
  }
}
