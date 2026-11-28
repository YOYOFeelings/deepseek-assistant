// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/deepseek_api.dart';
import '../core/api_exception.dart';
import '../core/service_locator.dart';
import '../core/web_session.dart';
import '../widgets/skeleton.dart';

/// 登录页：网页登录与手机号登录两个入口。
///
/// 网页登录不再需要点按钮，页面里一旦写入 userToken 就自动校验并进入。
/// 手机号登录：原生输入手机号 → 弹出内嵌网页完成人机验证 → 输入短信验证码，
/// 登录成功后同样自动进入。
class LoginPage extends StatefulWidget {
  final VoidCallback onLogin;

  const LoginPage({super.key, required this.onLogin});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _webMode = true;
  final _phoneController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _errorMessage;

  /// 进入登录页先把网页会话清干净。
  ///
  /// 退出登录时已经清过一次，这里兜底：如果那次因为机型或时序没清掉，
  /// 官方网页 localStorage 里的旧 userToken 会被轮询到，出现「刚退出又自
  /// 动登录」。网页登录视图等这个 Future 完成后再加载，避免清到一半又写回去。
  late final Future<void> _sessionReset;

  @override
  void initState() {
    super.initState();
    _sessionReset = WebSession.clear();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  void _onLoggedIn() {
    if (!mounted) return;
    widget.onLogin();
  }

  Future<void> _openSmsVerification() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _errorMessage = null);
    final phone = _phoneController.text.trim();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.92,
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _SheetHeader(
                  title: '验证并登录',
                  onClose: () => Navigator.pop(sheetContext),
                ),
                Expanded(
                  child: _WebLoginView(
                    prefillPhone: phone,
                    onLoggedIn: () {
                      Navigator.pop(sheetContext);
                      _onLoggedIn();
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showManualInput() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动粘贴凭证'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('在浏览器登录 platform.deepseek.com 后，打开 F12 控制台执行：\n'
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
    try {
      await deepSeekApi.login(token);
      _onLoggedIn();
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('登录 DeepSeek')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.language, size: 18),
                    label: Text('网页登录'),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.phone_iphone, size: 18),
                    label: Text('手机号登录'),
                  ),
                ],
                selected: {_webMode},
                onSelectionChanged: (v) => setState(() {
                  _webMode = v.first;
                  _errorMessage = null;
                }),
              ),
            ),
            if (_errorMessage != null)
              Container(
                width: double.infinity,
                color: scheme.errorContainer,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  _errorMessage!,
                  style: TextStyle(color: scheme.onErrorContainer, fontSize: 13),
                ),
              ),
            Expanded(
              child: _webMode
                  ? FutureBuilder<void>(
                      future: _sessionReset,
                      builder: (context, snapshot) {
                        // 会话没清完之前不加载网页，否则旧 cookie 会再登录一次。
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: M3Progress(size: 32, strokeWidth: 3),
                          );
                        }
                        return Column(
                          children: [
                            const _AutoLoginHint(),
                            Expanded(child: _WebLoginView(onLoggedIn: _onLoggedIn)),
                            SafeArea(
                              top: false,
                              child: TextButton(
                                onPressed: _showManualInput,
                                child: const Text('无法自动获取？手动粘贴凭证'),
                              ),
                            ),
                          ],
                        );
                      },
                    )
                  : _buildMobileForm(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileForm() {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.phone_iphone, size: 56, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              '用手机号登录',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              '输入手机号后点「获取验证码」，在弹出的窗口里完成人机验证并填写短信验证码。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),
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
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _openSmsVerification,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              icon: const Icon(Icons.sms_outlined),
              label: const Text('获取验证码'),
            ),
            const SizedBox(height: 16),
            Text(
              '人机验证需要本人拖动完成，App 不做自动化破解。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final String title;
  final VoidCallback onClose;

  const _SheetHeader({required this.title, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close),
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }
}

class _AutoLoginHint extends StatelessWidget {
  const _AutoLoginHint();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.bolt, size: 16, color: scheme.onPrimaryContainer),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '在网页里完成登录后会自动进入，无需再点按钮',
              style: TextStyle(
                color: scheme.onPrimaryContainer,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 内嵌网页登录视图：加载官方登录页，轮询 localStorage 里的 userToken，
/// 一旦拿到就自动校验并回调，不需要用户点「完成登录」。
class _WebLoginView extends StatefulWidget {
  final VoidCallback onLoggedIn;
  final String? prefillPhone;

  const _WebLoginView({required this.onLoggedIn, this.prefillPhone});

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
        onPageFinished: _handlePageFinished,
        onWebResourceError: (e) {
          if (e.errorCode != -3) {
            _safeSetState(() =>
                _errorMessage = '页面加载异常（${e.errorCode}）：${e.description}');
          }
        },
      ))
      ..loadRequest(Uri.parse(ApiConfig.webLoginUrl));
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

  Future<void> _handlePageFinished(String url) async {
    _safeSetState(() => _isLoading = false);
    if (widget.prefillPhone != null) {
      await _prefillPhone(widget.prefillPhone!);
    }
  }

  /// 尝试把手机号填进官方登录页的输入框，失败不影响手动输入。
  Future<void> _prefillPhone(String phone) async {
    final script = '''
(function(){
  try {
    var inputs = document.querySelectorAll('input');
    for (var i = 0; i < inputs.length; i++) {
      var el = inputs[i];
      var type = (el.getAttribute('type') || 'text').toLowerCase();
      if (type === 'tel' || type === 'number' ||
          (type === 'text' && (el.inputMode === 'numeric' || el.inputMode === 'tel'))) {
        var setter = Object.getOwnPropertyDescriptor(
            window.HTMLInputElement.prototype, 'value').set;
        setter.call(el, '${phone.replaceAll("'", "")}');
        el.dispatchEvent(new Event('input', {bubbles: true}));
        el.dispatchEvent(new Event('change', {bubbles: true}));
        el.focus();
        return 'ok';
      }
    }
  } catch (e) {}
  return '';
})()
''';
    try {
      await _controller.runJavaScript(script);
    } catch (_) {
      // 预填失败无所谓，用户手动输入。
    }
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
      if (mounted) widget.onLoggedIn();
    } on ApiException {
      _failCount++;
      // 刚写入的 token 可能还没生效，允许重新尝试几次。
      if (_failCount < 3) _triedToken = null;
    } catch (_) {
      if (_failCount < 3) _triedToken = null;
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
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
                const Center(child: M3Progress(size: 32, strokeWidth: 3)),
            ],
          ),
        ),
        if (_errorMessage != null)
          Container(
            width: double.infinity,
            color: scheme.errorContainer,
            padding: const EdgeInsets.all(12),
            child: Text(
              _errorMessage!,
              style: TextStyle(color: scheme.onErrorContainer, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
