// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/deepseek_api.dart';
import '../core/api_exception.dart';
import '../core/app_log.dart';
import '../core/service_locator.dart';
import '../core/web_session.dart';
import '../widgets/skeleton.dart';

/// 登录方式。
enum LoginMode { sms, password, wechat }

/// 登录页。
///
/// 三种方式各自对应官方的一条真实路径：
/// - 验证码：原生输入手机号 → 小窗完成人机验证并由官方发出短信 →
///   原生调用 login_by_mobile_sms；
/// - 密码：走 /users/login，部分账号未开通，失败会如实提示；
/// - 微信：内嵌官方登录页，扫码后轮询 localStorage 里的 userToken 自动进入。
class LoginPage extends StatefulWidget {
  final VoidCallback onLogin;

  const LoginPage({super.key, required this.onLogin});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  LoginMode _mode = LoginMode.sms;

  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _accountController = TextEditingController();
  final _passwordController = TextEditingController();
  final _smsFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  final _codeFocus = FocusNode();

  bool _submitting = false;
  String? _errorMessage;
  String? _infoMessage;
  int _countdown = 0;
  Timer? _countdownTimer;

  /// 进页面先把网页会话清干净，避免残留 userToken 又把旧账号登回来。
  late final Future<void> _sessionReset;

  @override
  void initState() {
    super.initState();
    _sessionReset = WebSession.clear();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _accountController.dispose();
    _passwordController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _switchMode(LoginMode mode) {
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      _errorMessage = null;
      _infoMessage = null;
    });
  }

  // ---------- 验证码登录 ----------

  Future<void> _requestCode() async {
    if (!(_smsFormKey.currentState?.validate() ?? false)) return;
    final phone = _phoneController.text.trim();
    setState(() {
      _errorMessage = null;
      _infoMessage = null;
    });

    // 人机验证只在这么小的一个弹窗里做，不铺满整屏。
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _VerifyDialog(phone: phone),
    );
    if (!mounted || sent != true) return;

    _startCountdown();
    setState(() => _infoMessage = '验证码已发送，请查看短信并填入下方');
    _codeFocus.requestFocus();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdown = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_countdown <= 1) {
        timer.cancel();
        setState(() => _countdown = 0);
      } else {
        setState(() => _countdown--);
      }
    });
  }

  Future<void> _submitSms() async {
    if (!(_smsFormKey.currentState?.validate() ?? false)) return;
    if (_codeController.text.trim().length < 4) {
      setState(() => _errorMessage = '请输入收到的短信验证码');
      return;
    }
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await deepSeekApi.loginBySms(
        mobile: _phoneController.text.trim(),
        code: _codeController.text.trim(),
      );
      appLog.info('Auth', '短信验证码登录成功');
      if (mounted) widget.onLogin();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
      appLog.warn('Auth', '短信登录失败：${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = '登录失败：$e');
      appLog.error('Auth', '短信登录异常', e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ---------- 密码登录 ----------

  Future<void> _submitPassword() async {
    if (!(_passwordFormKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await deepSeekApi.loginWithPassword(
        account: _accountController.text.trim(),
        password: _passwordController.text,
      );
      if (mounted) widget.onLogin();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = '登录失败：$e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ---------- 公共 ----------

  void _showManualInput() {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动粘贴凭证'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('在浏览器登录 platform.deepseek.com 后，打开开发者工具执行：\n'
              'JSON.parse(localStorage.userToken).value\n把结果粘贴到下方：'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: '粘贴凭证',
              border: OutlineInputBorder(),
            ),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final token = controller.text.trim();
              Navigator.pop(ctx);
              if (token.isEmpty) return;
              _submitManualToken(token);
            },
            child: const Text('登录'),
          ),
        ],
      ),
    );
  }

  Future<void> _submitManualToken(String token) async {
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await deepSeekApi.login(token);
      if (mounted) widget.onLogin();
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openFullWebLogin() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.9,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                child: Row(
                  children: [
                    const Expanded(child: Text('网页登录')),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: FutureBuilder<void>(
                  future: _sessionReset,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: M3Progress(size: 28, strokeWidth: 3),
                      );
                    }
                    return _WebLoginView(
                      url: ApiConfig.webLoginUrl,
                      onLoggedIn: () {
                        Navigator.pop(ctx);
                        widget.onLogin();
                      },
                    );
                  },
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _showManualInput();
                },
                child: const Text('无法自动获取？手动粘贴凭证'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _brandHeader(scheme),
            _modeTabs(scheme),
            if (_errorMessage != null)
              _banner(
                text: _errorMessage!,
                background: scheme.errorContainer,
                foreground: scheme.onErrorContainer,
                icon: Icons.error_outline,
                action: _mode == LoginMode.sms
                    ? TextButton(
                        onPressed: () => _switchMode(LoginMode.wechat),
                        child: const Text('用微信登录'),
                      )
                    : null,
              ),
            if (_infoMessage != null)
              _banner(
                text: _infoMessage!,
                background: scheme.secondaryContainer,
                foreground: scheme.onSecondaryContainer,
                icon: Icons.mark_email_read_outlined,
              ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) {
                  final offset = Tween<Offset>(
                    begin: const Offset(0.06, 0),
                    end: Offset.zero,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: offset, child: child),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(_mode),
                  child: switch (_mode) {
                    LoginMode.sms => _buildSmsForm(scheme),
                    LoginMode.password => _buildPasswordForm(scheme),
                    LoginMode.wechat => FutureBuilder<void>(
                        future: _sessionReset,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState != ConnectionState.done) {
                            return const Center(
                              child: M3Progress(size: 32, strokeWidth: 3),
                            );
                          }
                          return _buildWechatView(scheme);
                        },
                      ),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brandHeader(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.bolt, color: scheme.onPrimary, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Deepseek KRY',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  '登录后查看余额、用量与密钥',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeTabs(ColorScheme scheme) {
    final items = <(LoginMode, String, IconData)>[
      (LoginMode.sms, '验证码', Icons.sms_outlined),
      (LoginMode.password, '密码', Icons.password),
      (LoginMode.wechat, '微信', Icons.qr_code_2),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            for (final item in items)
              Expanded(
                child: GestureDetector(
                  onTap: () => _switchMode(item.$1),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: _mode == item.$1
                          ? scheme.surface
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          item.$3,
                          size: 16,
                          color: _mode == item.$1
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item.$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _mode == item.$1
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: _mode == item.$1
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _banner({
    required String text,
    required Color background,
    required Color foreground,
    required IconData icon,
    Widget? action,
  }) {
    return Container(
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: foreground, fontSize: 12.5, height: 1.4),
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }

  // ---------- 验证码表单 ----------

  Widget _buildSmsForm(ColorScheme scheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Form(
        key: _smsFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 56,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.outline),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text('+86', style: TextStyle(fontSize: 16)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    maxLength: 11,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: '手机号',
                      hintText: '请输入 11 位手机号',
                      counterText: '',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.smartphone),
                    ),
                    validator: (v) {
                      final value = (v ?? '').trim();
                      if (value.length != 11 || !value.startsWith('1')) {
                        return '请输入正确的 11 位手机号';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _codeController,
              focusNode: _codeFocus,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 8,
              decoration: InputDecoration(
                labelText: '验证码',
                hintText: '短信里的数字',
                counterText: '',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.pin_outlined),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: TextButton(
                    onPressed: _countdown > 0 ? null : _requestCode,
                    child: Text(
                      _countdown > 0 ? '${_countdown}s' : '获取验证码',
                    ),
                  ),
                ),
                suffixIconConstraints: const BoxConstraints(minWidth: 96),
              ),
              onFieldSubmitted: (_) => _submitSms(),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _submitting ? null : _submitSms,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Text('登录'),
            ),
            const SizedBox(height: 12),
            Text(
              '点「获取验证码」会在小窗里打开官方人机验证，'
              '验证通过后官方会给你发短信；关掉小窗、把验证码填进来即可。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: _openFullWebLogin,
              child: const Text('用完整网页登录'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 密码表单 ----------

  Widget _buildPasswordForm(ColorScheme scheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Form(
        key: _passwordFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _accountController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: '手机号或邮箱',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? '请输入手机号或邮箱' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.lock_outline),
              ),
              onFieldSubmitted: (_) => _submitPassword(),
              validator: (v) => (v ?? '').isEmpty ? '请输入密码' : null,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _submitting ? null : _submitPassword,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Text('登录'),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline,
                      size: 15, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '官方开放平台的账号体系以后两者为准，密码登录只在部分账号上开通。'
                      '如果提示未开通，请改用验证码或微信扫码。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.55,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 微信扫码 ----------

  Widget _buildWechatView(ColorScheme scheme) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
          child: Text(
            '用微信扫下方二维码，扫码确认后会自动登录',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: _WebLoginView(
            url: ApiConfig.webSignInUrl,
            onLoggedIn: widget.onLogin,
            compact: true,
          ),
        ),
      ],
    );
  }
}

/// 小窗人机验证。
///
/// 尺寸刻意做小（不到整屏一半），只放官方登录页本身；
/// 用户在里面填手机号、拖滑块，点发送后关掉即可。
class _VerifyDialog extends StatefulWidget {
  final String phone;

  const _VerifyDialog({required this.phone});

  @override
  State<_VerifyDialog> createState() => _VerifyDialogState();
}

class _VerifyDialogState extends State<_VerifyDialog> {
  late final WebViewController _controller;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) async {
          if (mounted) setState(() => _loading = false);
          await _prefill();
        },
      ))
      ..loadRequest(Uri.parse(ApiConfig.webSignInUrl));
  }

  /// 把手机号填进官方页面的输入框，并尝试切到手机号登录页签。
  /// 失败无所谓，用户自己点两下也能到。
  Future<void> _prefill() async {
    final phone = widget.phone.replaceAll("'", '');
    final script = '''
(function(){
  try {
    var tabs = document.querySelectorAll('div,span,button,a');
    for (var i = 0; i < tabs.length; i++) {
      var t = (tabs[i].innerText || '').trim();
      if (t === '手机号登录' || t === '验证码登录') { tabs[i].click(); break; }
    }
    setTimeout(function(){
      var inputs = document.querySelectorAll('input');
      for (var i = 0; i < inputs.length; i++) {
        var el = inputs[i];
        var type = (el.getAttribute('type') || 'text').toLowerCase();
        if (type === 'tel' || type === 'number' || el.inputMode === 'numeric') {
          var setter = Object.getOwnPropertyDescriptor(
              window.HTMLInputElement.prototype, 'value').set;
          setter.call(el, '$phone');
          el.dispatchEvent(new Event('input', {bubbles: true}));
          el.dispatchEvent(new Event('change', {bubbles: true}));
          el.focus();
          break;
        }
      }
    }, 600);
  } catch (e) {}
  return 'ok';
})()
''';
    try {
      await _controller.runJavaScript(script);
    } catch (e) {
      appLog.warn('Login', '预填手机号失败', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: size.width * 0.92,
        height: size.height * 0.62,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '完成人机验证',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: '关闭',
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Stack(
                children: [
                  WebViewWidget(controller: _controller),
                  if (_loading)
                    const ColoredBox(
                      color: Colors.white,
                      child: Center(
                        child: M3Progress(size: 28, strokeWidth: 2.6),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '在这里填手机号、完成滑块并点「发送验证码」',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('我已发送'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 内嵌官方登录页，轮询 localStorage.userToken，拿到就自动登录。
class _WebLoginView extends StatefulWidget {
  final String url;
  final VoidCallback onLoggedIn;
  final bool compact;

  const _WebLoginView({
    required this.url,
    required this.onLoggedIn,
    this.compact = false,
  });

  @override
  State<_WebLoginView> createState() => _WebLoginViewState();
}

class _WebLoginViewState extends State<_WebLoginView> {
  late final WebViewController _controller;
  Timer? _pollTimer;
  bool _isLoading = true;
  int _progress = 0;
  bool _busy = false;
  int _failCount = 0;
  String? _triedToken;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _safeSetState(() => _isLoading = true),
        onProgress: (p) => _safeSetState(() => _progress = p),
        onPageFinished: (_) => _safeSetState(() => _isLoading = false),
        onWebResourceError: (e) {
          if (e.errorCode != -3) {
            _safeSetState(() =>
                _errorMessage = '页面加载异常（${e.errorCode}）：${e.description}');
          }
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
    _startPolling();
  }

  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => _pollToken(),
    );
  }

  Future<String?> _readWebToken() async {
    const script = r'''
(function(){
  var keys = ['userToken','deepseek_session','token'];
  for (var i = 0; i < keys.length; i++) {
    var raw = localStorage.getItem(keys[i]);
    if (!raw) continue;
    try {
      var obj = JSON.parse(raw);
      if (obj && typeof obj === 'object' && obj.value) return obj.value;
      if (typeof obj === 'string' && obj.length > 20) return obj;
    } catch (e) {
      if (raw.length > 20) return raw;
    }
  }
  return '';
})()
''';
    try {
      final result = await _controller.runJavaScriptReturningResult(script);
      var value = result.toString().trim();
      if (value.startsWith('"') && value.endsWith('"')) {
        try {
          value = jsonDecode(value) as String;
        } catch (_) {
          value = value.substring(1, value.length - 1);
        }
      }
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pollToken() async {
    if (_busy) return;
    final token = await _readWebToken();
    if (token == null || token == _triedToken) return;
    _busy = true;
    _triedToken = token;
    try {
      await deepSeekApi.login(token);
      appLog.info('Auth', '网页登录成功');
      if (mounted) widget.onLoggedIn();
    } on ApiException catch (e) {
      _failCount++;
      appLog.warn('Auth', '网页凭证校验失败：${e.message}');
      // 刚写入的 token 可能还没生效，允许重新尝试几次。
      if (_failCount < 3) _triedToken = null;
    } catch (_) {
      if (_failCount < 3) _triedToken = null;
    } finally {
      _busy = false;
    }
  }

  void _reload() {
    _controller.reload();
    _safeSetState(() {
      _isLoading = true;
      _errorMessage = null;
      _triedToken = null;
      _failCount = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (!widget.compact)
          LinearProgressIndicator(
            value: _progress / 100,
            color: scheme.primary,
            backgroundColor: Colors.transparent,
          )
        else if (_isLoading)
          LinearProgressIndicator(
            value: _progress / 100,
            color: scheme.primary,
            backgroundColor: Colors.transparent,
          ),
        Expanded(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_isLoading)
                const Center(child: M3Progress(size: 30, strokeWidth: 3)),
              Positioned(
                right: 8,
                bottom: 8,
                child: Material(
                  color: scheme.surfaceContainerHighest,
                  shape: const CircleBorder(),
                  child: IconButton(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh, size: 20),
                    tooltip: '刷新页面',
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_errorMessage != null)
          Container(
            width: double.infinity,
            color: scheme.errorContainer,
            padding: const EdgeInsets.all(10),
            child: Text(
              _errorMessage!,
              style: TextStyle(color: scheme.onErrorContainer, fontSize: 12),
            ),
          ),
      ],
    );
  }
}
