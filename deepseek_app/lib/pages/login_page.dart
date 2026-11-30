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
import '../core/input_validation.dart';
import '../core/service_locator.dart';
import '../core/web_sms_login.dart';
import '../core/web_session.dart';
import '../core/web_token.dart';
import '../core/wechat_qr.dart';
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
    if (!isValidSmsCode(_codeController.text)) {
      setState(() => _errorMessage = '请输入 6 位数字短信验证码');
      return;
    }
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      // 接口本身要过 PoW 与请求体加密，交给隐藏网页去提交；
      // 界面这一侧仍然只有原生输入框。
      final token = await WebSmsLogin.submit(
        context,
        phone: _phoneController.text.trim(),
        code: _codeController.text.trim(),
      );
      await deepSeekApi.login(token);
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
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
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
                    validator: (v) => isValidMobile((v ?? '').trim())
                        ? null
                        : '请输入正确的 11 位手机号',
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
              maxLength: 6,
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
              '点「获取验证码」只会弹出人机验证，通过后短信直接发到你手机；'
              '小窗会自动关闭，把收到的验证码填进来即可。',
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
              validator: (v) {
                final value = (v ?? '').trim();
                if (value.isEmpty) return '请输入手机号或邮箱';
                if (!isValidMobile(value) && !isValidEmail(value)) {
                  return '请输入正确的手机号或邮箱';
                }
                return null;
              },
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
              validator: (v) => (v ?? '').trim().isEmpty ? '请输入密码' : null,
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

  /// 二维码由 App 自己画，不整块塞一个网页。
  ///
  /// 官方手机版登录页不渲染微信扫码，所以只有把桌面版的二维码单独取回来，
  /// 才能在自己的界面里显示得干净、尺寸也可控。
  Widget _buildWechatView(ColorScheme scheme) {
    return _WechatQrView(onLoggedIn: widget.onLogin);
  }
}

/// 人机验证小窗。
///
/// 只做人机验证这一件事：加载官方登录页后立刻填好手机号、点一次「发送验证码」，
/// 等数美验证码卡片弹出来，再把页面其余部分全部隐藏，只留那张卡片。
/// 验证通过后官方前端自己会发短信，这里通过拦截接口响应把结果带回原生。
class _VerifyDialog extends StatefulWidget {
  final String phone;

  const _VerifyDialog({required this.phone});

  @override
  State<_VerifyDialog> createState() => _VerifyDialogState();
}

class _VerifyDialogState extends State<_VerifyDialog> {
  late final WebViewController _controller;
  Timer? _watchdog;
  Timer? _watchTimer;

  bool _loading = true;
  bool _captchaShown = false;
  bool _autoSent = false;
  bool _sentSms = false;
  bool _checking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(ApiConfig.webUserAgent)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel('DsVerify', onMessageReceived: _onJsMessage)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
          _installHooks();
          _prefillAndSend();
        },
        onWebResourceError: (e) {
          if (e.errorCode == -3) return;
          if (mounted) {
            setState(() => _error = '页面加载失败（${e.errorCode}）');
          }
        },
      ))
      ..loadRequest(Uri.parse(ApiConfig.webSignInUrl));

    // 兜底：页面结构变了导致没找到弹窗时，把页面露出来让用户自己点。
    _watchdog = Timer(const Duration(seconds: 15), () {
      if (!mounted || _captchaShown) return;
      _revealPage();
      if (mounted) {
        setState(() => _error = '没等到验证码弹窗，请直接在下面手动完成');
      }
    });
    _watchCaptcha();
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _watchTimer?.cancel();
    super.dispose();
  }

  void _onJsMessage(JavaScriptMessage message) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(message.message) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (data['t']) {
      case 'shown':
        _watchdog?.cancel();
        if (mounted && !_captchaShown) {
          setState(() => _captchaShown = true);
        }
        break;
      case 'sms':
        if (data['ok'] == true) {
          _sentSms = true;
          _watchTimer?.cancel();
          appLog.info('Auth', '人机验证通过，官方已发出短信');
          if (mounted) Navigator.pop(context, true);
        } else {
          appLog.warn('Auth', '短信发送失败：${data['msg'] ?? '未知原因'}');
          if (mounted) {
            setState(() => _error = '验证通过但短信没发出去：${data['msg'] ?? '请稍后重试'}');
            _revealPage();
          }
        }
        break;
    }
  }

  /// 拦截发短信的接口响应，同时盯住验证码卡片的出现与消失。
  Future<void> _installHooks() async {
    const script = r"""
(function(){
  if (window.__dsVerifyHooked) return 'ok';
  window.__dsVerifyHooked = true;

  function post(obj){ try { DsVerify.postMessage(JSON.stringify(obj)); } catch(e){} }

  function check(text){
    try {
      var j = JSON.parse(text);
      var c = j && j.data ? j.data.biz_code : -1;
      post({t:'sms', ok: c === 0, msg: (j && (j.msg || (j.data && j.data.biz_msg))) || ''});
      return true;
    } catch(e){ return false; }
  }

  var of = window.fetch;
  if (of) {
    window.fetch = function(){
      var p = of.apply(this, arguments);
      try {
        var a = arguments[0];
        var url = typeof a === 'string' ? a : ((a && a.url) || '');
        if (url.indexOf('create_sms_verification_code') >= 0) {
          p.then(function(r){ return r.clone().text(); })
           .then(function(t){ if (!check(t)) post({t:'sms', ok:false, msg:'响应格式异常'}); })
           .catch(function(){ post({t:'sms', ok:false, msg:'网络异常'}); });
        }
      } catch(e){}
      return p;
    };
  }

  var oo = XMLHttpRequest.prototype.open;
  var os = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(m, u){ this.__dsUrl = u; return oo.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function(){
    var self = this;
    try {
      if (String(self.__dsUrl || '').indexOf('create_sms_verification_code') >= 0) {
        self.addEventListener('load', function(){
          if (!check(self.responseText)) post({t:'sms', ok:false, msg:'响应格式异常'});
        });
      }
    } catch(e){}
    return os.apply(this, arguments);
  };

  return 'ok';
})()
""";
    try {
      await _controller.runJavaScript(script);
    } catch (e) {
      appLog.warn('Login', '注入验证钩子失败', e);
    }
  }

  /// 填手机号 + 点一次「发送验证码」，把用户的两步操作省掉。
  Future<void> _prefillAndSend() async {
    if (_autoSent) return;
    _autoSent = true;
    final phone = widget.phone.replaceAll("'", '');
    final script = """
(function(){
  var phone = '$phone';
  function fire(el, v){
    var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    setter.call(el, v);
    el.dispatchEvent(new Event('input', {bubbles:true}));
    el.dispatchEvent(new Event('change', {bubbles:true}));
  }
  function fill(){
    var inputs = document.querySelectorAll('input');
    for (var i = 0; i < inputs.length; i++) {
      var t = (inputs[i].getAttribute('type') || '').toLowerCase();
      if (t === 'tel' || t === 'number' || inputs[i].inputMode === 'numeric') {
        fire(inputs[i], phone);
        inputs[i].focus();
        return true;
      }
    }
    return false;
  }
  function send(){
    // 外层容器上也挂着同一段文字，点它没有反应，所以优先点真正的按钮节点。
    var nodes = document.querySelectorAll('button,.ds-button,[role=button]');
    for (var i = nodes.length - 1; i >= 0; i--) {
      var txt = (nodes[i].innerText || '').trim();
      if (txt === '发送验证码' || txt === '获取验证码') { nodes[i].click(); return true; }
    }
    var all = document.querySelectorAll('span,div');
    for (var j = all.length - 1; j >= 0; j--) {
      var t = (all[j].innerText || '').trim();
      if (t === '发送验证码' || t === '获取验证码') { all[j].click(); return true; }
    }
    return false;
  }
  if (!fill()) setTimeout(fill, 700);
  setTimeout(fill, 1200);
  setTimeout(function(){ if (!send()) setTimeout(send, 900); }, 1500);
  return 'ok';
})()
""";
    try {
      await _controller.runJavaScript(script);
    } catch (e) {
      appLog.warn('Login', '自动填写手机号失败', e);
    }
  }

  /// 盯住验证码卡片：出现就把页面其余部分藏掉，消失就把页面放回来。
  void _watchCaptcha() {
    _watchTimer?.cancel();
    _watchTimer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      if (!mounted || _checking) return;
      _checking = true;
      String state;
      try {
        state = (await _controller.runJavaScriptReturningResult(
          "document.querySelector('.ds-modal-wrapper') ? '1' : ''",
        ))
            .toString();
      } catch (_) {
        _checking = false;
        return;
      }
      _checking = false;
      final present = state.contains('1');
      if (present && !_captchaShown) {
        _watchdog?.cancel();
        await _hidePage();
        if (mounted && !_captchaShown) {
          setState(() => _captchaShown = true);
        }
      } else if (!present && _captchaShown && !_sentSms) {
        // 用户点了卡片右上角的叉，把页面还回去，别留一片空白。
        _captchaShown = false;
        await _revealPage();
        if (mounted) {
          setState(() => _error = '验证已取消，可以下面手动完成');
        }
      }
    });
  }

  /// 只留验证码卡片，背景交给原生弹窗。
  Future<void> _hidePage() async {
    const script = r"""
(function(){
  var wrap = document.querySelector('.ds-modal-wrapper');
  if (!wrap) return '';
  var kids = document.body.children;
  for (var i = 0; i < kids.length; i++) {
    var el = kids[i];
    if (el === wrap || el.tagName === 'SCRIPT') continue;
    el.style.display = 'none';
  }
  if (!document.getElementById('ds-hide-style')) {
    var st = document.createElement('style');
    st.id = 'ds-hide-style';
    st.textContent =
      'html,body{background:transparent!important;overflow:hidden!important}' +
      '.ds-modal-overlay{display:none!important}' +
      '.ds-modal{box-shadow:none!important;border-radius:16px!important;overflow:hidden!important}';
    document.head.appendChild(st);
  }
  return 'ok';
})()
""";
    try {
      await _controller.runJavaScript(script);
    } catch (_) {}
    _watchdog?.cancel();
  }

  Future<void> _revealPage() async {
    const script = r"""
(function(){
  var kids = document.body.children;
  for (var i = 0; i < kids.length; i++) {
    var el = kids[i];
    if (el.tagName === 'SCRIPT') continue;
    el.style.display = '';
  }
  var st = document.getElementById('ds-hide-style');
  if (st) st.remove();
  return 'ok';
})()
""";
    try {
      await _controller.runJavaScript(script);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - 48).clamp(280.0, 372.0);
    final height = (size.height * 0.52).clamp(320.0, 440.0);
    return Dialog(
      backgroundColor: scheme.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              child: Row(
                children: [
                  Icon(Icons.verified_user_outlined,
                      size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '人机验证',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close, size: 18),
                    visualDensity: VisualDensity.compact,
                    tooltip: '取消',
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
                    Positioned.fill(
                      child: ColoredBox(
                        color: scheme.surface,
                        child: const Center(
                          child: M3Progress(size: 24, strokeWidth: 2.6),
                        ),
                      ),
                    ),
                  if (_error != null)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: Material(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              color: scheme.onErrorContainer,
                            ),
                          ),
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
}

/// 内嵌官方登录页，轮询 localStorage.userToken，拿到就自动登录。
class _WebLoginView extends StatefulWidget {
  final String url;
  final VoidCallback onLoggedIn;

  const _WebLoginView({
    required this.url,
    required this.onLoggedIn,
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
      ..setUserAgent(ApiConfig.webUserAgent)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _safeSetState(() => _isLoading = true),
        onProgress: (p) => _safeSetState(() => _progress = p),
        onPageFinished: (_) async {
          _safeSetState(() => _isLoading = false);
          // 页面每次跳转都补一次探针：官方登录成功后会跳走，
          // 凭证常只留在请求头/Cookie，普通脚本脚本读不到。
          await WebToken.installProbe(_controller);
        },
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

  Future<void> _pollToken() async {
    if (_busy) return;
    // 统一走 WebToken：页面存储 + Cookie + 请求头探针四路合并。
    // 旧实现只读 localStorage，登录态只在 Cookie 时就会「网页已登录、原生拿不到」。
    final token = await WebToken.readOnce(_controller);
    if (token == null || token.isEmpty || token == _triedToken) return;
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
    } catch (e) {
      _failCount++;
      appLog.warn('Auth', '网页凭证校验异常', e);
      if (_failCount < 3) _triedToken = null;
    } finally {
      _busy = false;
    }
  }

  /// 用户在网页里手动登录完成后点「我已登录」，立即抓一次凭证，
  /// 不必干等轮询，也不会因为页面跳转销毁 XHR 回调而漏掉。
  Future<void> _onConfirmLoggedIn() async {
    if (_busy) return;
    _safeSetState(() => _busy = true);
    try {
      final token = await WebToken.readOnce(_controller);
      if (token == null || token.isEmpty) {
        _safeSetState(() => _errorMessage = '还没读到登录态，请在网页里完成登录后再点一次');
        return;
      }
      _triedToken = token;
      await deepSeekApi.login(token);
      appLog.info('Auth', '网页登录成功（手动确认）');
      if (mounted) widget.onLoggedIn();
    } on ApiException catch (e) {
      _safeSetState(() => _errorMessage = e.message);
    } catch (e) {
      appLog.warn('Auth', '手动确认登录异常', e);
      _safeSetState(() => _errorMessage = '登录态校验失败，请稍后重试');
    } finally {
      if (mounted && !_busy) _safeSetState(() => _busy = false);
      // onLoggedIn 会关闭页面，这里兜底复位，避免 mounted 已变 false。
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
        if (_isLoading)
          LinearProgressIndicator(
            value: _progress == 0 ? null : _progress / 100,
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
              // 网页登录完成后凭证可能只在 Cookie/请求头，自动轮询会漏。
              // 给用户一个显式按钮，点一下立即抓凭证，解决「已登录却进不去」。
              Positioned(
                left: 8,
                bottom: 8,
                child: Material(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    onTap: _busy ? null : _onConfirmLoggedIn,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (_busy)
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: scheme.onPrimaryContainer),
                          )
                        else
                          Icon(Icons.login,
                              size: 16, color: scheme.onPrimaryContainer),
                        const SizedBox(width: 6),
                        Text('我已登录',
                            style: TextStyle(
                                color: scheme.onPrimaryContainer,
                                fontSize: 12,
                                fontWeight: FontWeight.w600)),
                      ]),
                    ),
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

/// 微信扫码登录：二维码、扫码状态全部由 App 自己渲染。
///
/// 官方手机版页面没有这一块，桌面版才有；所以这里直接走同一套协议：
/// 取 uuid → 画二维码 → 长轮询扫码进度 → 拿到 code 后让内嵌网页完成换票。
/// 中间不展示任何网页，用户看到的只有一张自己的二维码卡片。
class _WechatQrView extends StatefulWidget {
  final VoidCallback onLoggedIn;

  const _WechatQrView({required this.onLoggedIn});

  @override
  State<_WechatQrView> createState() => _WechatQrViewState();
}

class _WechatQrViewState extends State<_WechatQrView> {
  WechatQrSession? _session;
  Uint8List? _qr;
  bool _loading = true;
  String? _error;
  WechatScanStatus _status = WechatScanStatus.waiting;
  bool _exchanging = false;
  bool _tokenHandled = false;
  int _pollGeneration = 0;

  WebViewController? _exchangeController;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _pollGeneration++;
    _session?.dispose();
    super.dispose();
  }

  Future<void> _restart() async {
    _pollGeneration++;
    _tokenHandled = false;
    _exchangeController = null;
    _session?.dispose();
    _session = null;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _status = WechatScanStatus.waiting;
        _qr = null;
        _exchanging = false;
      });
    }
    final generation = _pollGeneration;
    final session = WechatQrSession();
    _session = session;
    final ok = await session.open();
    if (!mounted || generation != _pollGeneration) return;
    if (!ok) {
      setState(() {
        _loading = false;
        _error = '二维码生成失败，请检查网络后重试';
      });
      return;
    }
    final image = await session.loadImage();
    if (!mounted || generation != _pollGeneration) return;
    setState(() {
      _loading = false;
      _qr = image;
      _error = image == null ? '二维码图片加载失败，点刷新重试' : null;
    });
    if (image != null) _pollLoop(generation);
  }

  Future<void> _pollLoop(int generation) async {
    while (mounted && generation == _pollGeneration && !_exchanging) {
      final session = _session;
      if (session == null) return;
      final event = await session.poll();
      if (!mounted || generation != _pollGeneration) return;
      switch (event.status) {
        case WechatScanStatus.confirmed:
          setState(() => _status = WechatScanStatus.confirmed);
          _exchange();
          return;
        case WechatScanStatus.expired:
        case WechatScanStatus.canceled:
          setState(() => _status = event.status);
          return;
        case WechatScanStatus.scanned:
          if (_status != WechatScanStatus.scanned) {
            setState(() => _status = WechatScanStatus.scanned);
          }
          break;
        case WechatScanStatus.waiting:
          break;
      }
    }
  }

  /// 扫码确认后：在不可见的网页里走官方回调，把登录态换回来。
  ///
  /// 官方回调本身是个 307：服务端校验完 code 就把登录态写进 Cookie，
  /// 然后跳 `/sign_in?provider=WECHAT&code=0`。凭证只在响应头里，
  /// 页面的 localStorage 往往是空的——这就是「明明登录了却拿不到凭证」。
  /// 所以这里既读页面存储，也读 WebView 的 Cookie 库，还监听请求头。
  void _exchange() {
    final session = _session;
    if (session == null || session.code == null) {
      _restart();
      return;
    }
    setState(() {
      _exchanging = true;
      _error = null;
    });
    _tokenHandled = false;
    late final WebViewController controller;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(ApiConfig.webUserAgent)
      ..setBackgroundColor(const Color(0xFF000000))
      ..addJavaScriptChannel(
        'DsToken',
        onMessageReceived: (message) {
          try {
            final data = jsonDecode(message.message) as Map<String, dynamic>;
            final value = data['v'];
            if (data['t'] == 'token' && value is String && value.isNotEmpty) {
              _acceptToken(value);
            }
          } catch (_) {
            // 非凭证消息，忽略。
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) =>
              WebToken.installProbe(controller, channel: 'DsToken'),
          // 回调带错误码时不必干等，直接把原因说清楚。
          onUrlChange: (change) {
            final uri = Uri.tryParse(change.url ?? '');
            if (uri == null) return;
            final message = _callbackError(uri);
            if (message != null && _exchanging) _failExchange(message);
          },
        ),
      )
      ..loadRequest(session.callbackUri);
    _exchangeController = controller;
    unawaited(_watchToken(controller));
  }

  /// 回调地址上的 `code` 非 0 就是失败，翻译成能看懂的原因。
  String? _callbackError(Uri uri) {
    if (uri.queryParameters['provider'] != 'WECHAT') return null;
    final code = uri.queryParameters['code'];
    if (code == null || code.isEmpty || code == '0') return null;
    return switch (code) {
      '2' => '微信授权码已失效（可能超时或已在别处用过），请刷新二维码重新扫码',
      '4' => '这个微信账号已被限制登录',
      '98' => '微信登录当前暂不可用，请稍后再试或改用手机号登录',
      _ => '微信登录失败（错误码 $code），请刷新二维码重试',
    };
  }

  Future<void> _watchToken(WebViewController controller) async {
    var attempts = 0;
    String lastError = '';
    while (mounted && !_tokenHandled && _exchangeController != null) {
      final token = await WebToken.wait(
        controller,
        timeout: const Duration(seconds: 35),
        isAborted: () =>
            !mounted || _tokenHandled || _exchangeController == null,
      );
      if (!mounted || _tokenHandled || _exchangeController == null) return;
      if (token == null || token.isEmpty) break;
      attempts++;
      final accepted = await _acceptToken(token);
      if (accepted) return;
      lastError = _lastAcceptError;
      if (attempts >= 2) {
        _failExchange(lastError.isEmpty
            ? '微信登录信息校验没通过，请重试或用手机号登录'
            : '微信登录没通过：$lastError');
        return;
      }
    }
    if (!mounted || _tokenHandled || _exchangeController == null) return;
    _failExchange('微信已确认登录，但没换到 App 的登录态，请重试或用手机号登录');
  }

  String _lastAcceptError = '';

  Future<bool> _acceptToken(String token) async {
    if (_tokenHandled || !mounted) return false;
    _tokenHandled = true;
    try {
      await deepSeekApi.login(token);
      appLog.info('Auth', '微信扫码登录成功');
      if (mounted) widget.onLoggedIn();
      return true;
    } on ApiException catch (e) {
      _lastAcceptError = e.message;
      appLog.warn('Auth', '微信凭证校验失败：${e.message}');
    } catch (e) {
      _lastAcceptError = '网络异常，请稍后重试';
      appLog.warn('Auth', '微信凭证校验异常：$e');
    }
    _tokenHandled = false;
    return false;
  }

  void _failExchange(String message) {
    if (!mounted) return;
    setState(() {
      _exchanging = false;
      _error = message;
      _status = WechatScanStatus.expired;
      _exchangeController = null;
    });
  }

  String get _statusText => _loading
      ? '正在获取二维码…'
      : switch (_status) {
          WechatScanStatus.waiting => '打开微信扫一扫，扫描上方二维码',
          WechatScanStatus.scanned => '已扫码，请在手机上点「确认登录」',
          WechatScanStatus.confirmed => '已确认，正在登录…',
          WechatScanStatus.expired => '二维码已过期',
          WechatScanStatus.canceled => '已取消登录',
        };

  Color _statusColor(ColorScheme scheme) => switch (_status) {
        WechatScanStatus.scanned ||
        WechatScanStatus.confirmed =>
          scheme.primary,
        WechatScanStatus.expired || WechatScanStatus.canceled => scheme.error,
        WechatScanStatus.waiting => scheme.onSurfaceVariant,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final expired = _status == WechatScanStatus.expired ||
        _status == WechatScanStatus.canceled;
    return Stack(
      // 让滚动区拿到紧约束，否则 Stack 会把宽度/高度收成内容大小，滚动失效。
      fit: StackFit.expand,
      // 换票网页放在屏幕外，不能被裁掉，否则平台视图不合成、脚本不执行。
      clipBehavior: Clip.none,
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            children: [
              const SizedBox(height: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                child: Container(
                  key: ValueKey('${_session?.uuid}-$expired'),
                  width: 236,
                  height: 236,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _qr == null
                            ? const Center(
                                child: ShimmerBlock(
                                    width: 176, height: 176, radius: 10),
                              )
                            : Image.memory(
                                _qr!,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                              ),
                      ),
                      if (expired || _exchanging)
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: _exchanging
                                  ? const M3Progress(size: 26, strokeWidth: 2.6)
                                  : TextButton.icon(
                                      onPressed: _restart,
                                      icon: const Icon(Icons.refresh, size: 18),
                                      label: const Text('刷新二维码'),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Row(
                  key: ValueKey(_statusText),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      switch (_status) {
                        WechatScanStatus.scanned => Icons.check_circle_outline,
                        WechatScanStatus.confirmed => Icons.autorenew,
                        WechatScanStatus.expired => Icons.error_outline,
                        WechatScanStatus.canceled => Icons.cancel_outlined,
                        WechatScanStatus.waiting => Icons.qr_code_scanner,
                      },
                      size: 15,
                      color: _statusColor(scheme),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _statusText,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: _statusColor(scheme),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                '二维码来自微信开放平台，与电脑端扫码登录是同一个入口。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        // 换票用的网页不展示给用户，但必须真的参与布局：
        // 尺寸为 1×1 或放在 Offstage 里时，Android 侧可能不合成，
        // 页面看似在加载、脚本却不执行。放到屏幕外是最稳的做法。
        if (_exchangeController != null)
          Positioned(
            left: -1200,
            top: 0,
            width: 400,
            height: 700,
            child: IgnorePointer(
              child: WebViewWidget(controller: _exchangeController!),
            ),
          ),
      ],
    );
  }
}
