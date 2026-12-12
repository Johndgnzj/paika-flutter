import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../providers/game_provider.dart';
import '../services/auth_service.dart';
import '../services/tv_keyboard_service.dart' as tv;
import '../widgets/animation_helpers.dart';
import 'home_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isRegister = false;
  bool _obscurePassword = true;
  bool _tvMode = false;
  String _version = '';

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _nameFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _tvMode = tv.isTvBrowser(); // 自動偵測 TV 瀏覽器
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    });
  }

  void _handleTvInput(TextEditingController controller, String label) {
    final result = tv.promptInput('請輸入 $label', controller.text);
    if (result != null) {
      setState(() {
        controller.text = result;
      });
    }
  }

  void _requestFocus(FocusNode node) {
    node.requestFocus();
    SystemChannels.textInput.invokeMethod('TextInput.show');
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final authService = context.read<AuthService>();
    final gameProvider = context.read<GameProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      if (_isRegister) {
        // 先設定 pending name，確保 register 觸發 onAuthChanged 時能建立玩家檔案
        gameProvider.createSelfProfileAfterRegister(_nameController.text);
        await authService.register(
          _emailController.text,
          _passwordController.text,
          _nameController.text,
        );
      } else {
        await authService.login(
          _emailController.text,
          _passwordController.text,
        );
      }
      navigator.pop(); // 關閉 loading
      navigator.pushReplacement(FadeSlidePageRoute(page: const HomeScreen()));
    } catch (e) {
      navigator.pop(); // 關閉 loading
      messenger.showSnackBar(
        SnackBar(
          content: Text(e is ArgumentError ? e.message.toString() : '$e'),
        ),
      );
    }
  }

  void _showPasswordResetDialog() {
    final emailCtrl = TextEditingController(text: _emailController.text);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重設密碼'),
        content: TextField(
          controller: emailCtrl,
          decoration: const InputDecoration(
            labelText: 'Email',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.emailAddress,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              final navigator = Navigator.of(context);
              final messenger = ScaffoldMessenger.of(this.context);
              try {
                await this.context.read<AuthService>().sendPasswordReset(
                  emailCtrl.text,
                );
                navigator.pop();
                messenger.showSnackBar(
                  const SnackBar(content: Text('重設密碼信已寄出，請檢查信箱')),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      e is ArgumentError ? e.message.toString() : '$e',
                    ),
                  ),
                );
              }
            },
            child: const Text('寄送'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(
                          'assets/images/paika-logo.png',
                          width: 120,
                          height: 120,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '牌咖 Paika',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await context
                                  .read<AuthService>()
                                  .continueAsGuest();
                              if (!context.mounted) return;
                              Navigator.pushAndRemoveUntil(
                                context,
                                FadeSlidePageRoute(page: const HomeScreen()),
                                (route) => false,
                              );
                            },
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('免註冊，開始記牌'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text('免費記分與結算，紀錄保存在這台裝置。'),
                        const SizedBox(height: 24),

                        // Email
                        TextFormField(
                          controller: _emailController,
                          focusNode: _emailFocusNode,
                          onTap: () => _requestFocus(_emailFocusNode),
                          decoration: InputDecoration(
                            labelText: 'Email',
                            prefixIcon: const Icon(Icons.email),
                            border: const OutlineInputBorder(),
                            suffixIcon: _tvMode
                                ? IconButton(
                                    icon: const Icon(
                                      Icons.keyboard,
                                      color: Colors.orange,
                                    ),
                                    tooltip: 'TV 鍵盤輸入',
                                    onPressed: () => _handleTvInput(
                                      _emailController,
                                      'Email',
                                    ),
                                  )
                                : null,
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofocus: true,
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return '請輸入 Email';
                            }
                            if (!v.contains('@') || !v.contains('.')) {
                              return 'Email 格式不正確';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        // 密碼
                        TextFormField(
                          controller: _passwordController,
                          focusNode: _passwordFocusNode,
                          onTap: () => _requestFocus(_passwordFocusNode),
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: '密碼',
                            prefixIcon: const Icon(Icons.lock),
                            border: const OutlineInputBorder(),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_tvMode)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.keyboard,
                                      color: Colors.orange,
                                    ),
                                    tooltip: 'TV 鍵盤輸入',
                                    onPressed: () => _handleTvInput(
                                      _passwordController,
                                      '密碼',
                                    ),
                                  ),
                                IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          textInputAction: _isRegister
                              ? TextInputAction.next
                              : TextInputAction.done,
                          onFieldSubmitted: _isRegister
                              ? null
                              : (_) => _submit(),
                          validator: (v) {
                            if (v == null || v.isEmpty) return '請輸入密碼';
                            if (v.length < 6) return '密碼至少需要 6 碼';
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),

                        // 忘記密碼（僅登入時顯示）
                        if (!_isRegister)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _showPasswordResetDialog,
                              child: const Text('忘記密碼？'),
                            ),
                          ),

                        // 顯示名稱（僅註冊時顯示）
                        if (_isRegister) ...[
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _nameController,
                            focusNode: _nameFocusNode,
                            onTap: () => _requestFocus(_nameFocusNode),
                            decoration: InputDecoration(
                              labelText: '顯示名稱',
                              prefixIcon: const Icon(Icons.person),
                              border: const OutlineInputBorder(),
                              suffixIcon: _tvMode
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.keyboard,
                                        color: Colors.orange,
                                      ),
                                      tooltip: 'TV 鍵盤輸入',
                                      onPressed: () => _handleTvInput(
                                        _nameController,
                                        '顯示名稱',
                                      ),
                                    )
                                  : null,
                            ),
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? '請輸入顯示名稱'
                                : null,
                          ),
                          const SizedBox(height: 16),
                        ],

                        const SizedBox(height: 8),

                        // TV 模式切換按鈕 (供非自動偵測到的設備手動開啟)
                        if (kIsWeb)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  setState(() => _tvMode = !_tvMode),
                              icon: Icon(_tvMode ? Icons.tv_off : Icons.tv),
                              label: Text(_tvMode ? '切換為正常模式' : '開啟 TV 鍵盤模式'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _tvMode ? Colors.orange : null,
                              ),
                            ),
                          ),

                        // 登入/註冊按鈕
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _submit,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                            ),
                            child: Text(
                              _isRegister ? '註冊' : '登入',
                              style: const TextStyle(fontSize: 18),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 切換模式
                        TextButton(
                          onPressed: () => setState(() {
                            _isRegister = !_isRegister;
                            _nameController.clear();
                          }),
                          child: Text(
                            _isRegister ? '已有帳號？登入' : '沒有帳號？註冊',
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 版權與版號（固定在底部，不隨表單捲動）
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                children: [
                  Text(
                    '© ${DateTime.now().year} Paika. All rights reserved.',
                    style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                  ),
                  if (_version.isNotEmpty)
                    Text(
                      'v$_version',
                      style: TextStyle(fontSize: 12, color: Colors.grey[400]),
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
