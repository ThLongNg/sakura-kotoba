import 'dart:ui';
import 'package:flutter/material.dart';
import 'store.dart';

class AuthGlassCard extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  const AuthGlassCard({
    super.key,
    required this.child,
    this.radius = 26,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.78),
                const Color(0xFFFFEEF5).withValues(alpha: 0.64),
              ],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFC45E8A).withValues(alpha: 0.16),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class AuthAccountScreen extends StatefulWidget {
  final KotobaStore store;
  final VoidCallback onChanged;

  const AuthAccountScreen({
    super.key,
    required this.store,
    required this.onChanged,
  });

  @override
  State<AuthAccountScreen> createState() => _AuthAccountScreenState();
}

class _AuthAccountScreenState extends State<AuthAccountScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _isRegister = false;
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  bool _busy = false;
  String _error = '';

  static const _ink = Color(0xFF381E2C);
  static const _inkSoft = Color(0xFF755365);
  static const _pink = Color(0xFFE65B93);
  static const _pinkDeep = Color(0xFFCC3C78);

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = widget.store.cloudEmail;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim().toLowerCase();
    final pass = _passCtrl.text;
    final confirm = _confirmCtrl.text;

    if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Vui lòng nhập địa chỉ email hợp lệ.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Mật khẩu phải có ít nhất 6 ký tự.');
      return;
    }
    if (_isRegister && pass != confirm) {
      setState(() => _error = 'Mật khẩu xác nhận không khớp.');
      return;
    }

    setState(() {
      _busy = true;
      _error = '';
    });

    final err = await widget.store.cloudAuth(
      email: email,
      password: pass,
      isRegister: _isRegister,
    );

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }

    widget.onChanged();
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isRegister
              ? '🌸 Tạo tài khoản & đồng bộ thành công!'
              : '☁️ Đã đăng nhập & đồng bộ ${widget.store.words.length} từ',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        backgroundColor: _pinkDeep,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
    Navigator.of(context).pop(true);
  }

  Future<void> _syncNow() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final ok = await widget.store.syncWithCloud();
    widget.onChanged();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? '☁️ Đã đồng bộ ${widget.store.words.length} từ' : 'Không kết nối được Cloudflare',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        backgroundColor: _pinkDeep,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }

  Future<void> _logout() async {
    await widget.store.logoutCloud();
    widget.onChanged();
    if (!mounted) return;
    setState(() {
      _passCtrl.clear();
      _confirmCtrl.clear();
      _error = '';
    });
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: _inkSoft.withValues(alpha: 0.7), fontSize: 14),
      prefixIcon: Icon(icon, color: _pinkDeep.withValues(alpha: 0.8), size: 20),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.78),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.9)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.9)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: _pink, width: 1.5),
      ),
    );
  }

  Widget _buildLoggedInProfile() {
    final email = widget.store.cloudEmail;
    final initial = email.isNotEmpty ? email[0].toUpperCase() : 'S';
    final total = widget.store.words.length;
    final mastered = widget.store.words.where((w) => w.mastery == 2).length;
    final syncedStr = widget.store.lastSyncedAt.length >= 19
        ? widget.store.lastSyncedAt.replaceFirst('T', ' ').substring(0, 19)
        : 'Vừa xong';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 74,
          height: 74,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [Color(0xFFF68BB8), Color(0xFFE24E8C)]),
            boxShadow: [
              BoxShadow(
                color: _pink.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Colors.white),
          ),
        ),
        const SizedBox(height: 14),
        Text(email, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: _ink)),
        const SizedBox(height: 4),
        Text('Cloudflare D1 • Đồng bộ: $syncedStr', style: const TextStyle(fontSize: 12, color: _inkSoft)),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Text('$total', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
                    const Text('Tổng từ', style: TextStyle(fontSize: 12, color: _inkSoft)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Text('$mastered', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _pinkDeep)),
                    const Text('Đã thuộc', style: TextStyle(fontSize: 12, color: _inkSoft)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _pink,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _busy ? null : _syncNow,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('☁️ Đồng bộ ngay', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              side: BorderSide(color: _pink.withValues(alpha: 0.35)),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            onPressed: _busy ? null : _logout,
            child: const Text('Đăng xuất', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _pinkDeep)),
          ),
        ),
      ],
    );
  }

  Widget _buildAuthForm() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Segmented Switch: Đăng nhập | Đăng ký
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.52),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.85)),
          ),
          child: Row(
            children: [
              _modeTab('Đăng nhập', !_isRegister, () => setState(() {
                _isRegister = false;
                _error = '';
              })),
              _modeTab('Đăng ký', _isRegister, () => setState(() {
                _isRegister = true;
                _error = '';
              })),
            ],
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration(hint: 'Email của bạn', icon: Icons.mail_outline_rounded),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _passCtrl,
          obscureText: _obscurePass,
          textInputAction: _isRegister ? TextInputAction.next : TextInputAction.done,
          onSubmitted: (_) {
            if (!_isRegister && !_busy) _submit();
          },
          decoration: _fieldDecoration(
            hint: 'Mật khẩu (tối thiểu 6 ký tự)',
            icon: Icons.lock_outline_rounded,
            suffix: IconButton(
              icon: Icon(
                _obscurePass ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                color: _inkSoft,
                size: 20,
              ),
              onPressed: () => setState(() => _obscurePass = !_obscurePass),
            ),
          ),
        ),
        if (_isRegister) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _confirmCtrl,
            obscureText: _obscureConfirm,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!_busy) _submit();
            },
            decoration: _fieldDecoration(
              hint: 'Nhập lại mật khẩu',
              icon: Icons.verified_user_outlined,
              suffix: IconButton(
                icon: Icon(
                  _obscureConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  color: _inkSoft,
                  size: 20,
                ),
                onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
          ),
        ],
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFD6E2).withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE05282).withValues(alpha: 0.35)),
            ),
            child: Text(
              _error,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFB31B4D)),
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: _pink,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(vertical: 15),
            elevation: 0,
          ),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(
                  _isRegister ? 'Tạo tài khoản & Đồng bộ' : 'Đăng nhập',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
        ),
      ],
    );
  }

  Widget _modeTab(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: active ? const LinearGradient(colors: [Color(0xFFF47AB0), Color(0xFFE45290)]) : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : _inkSoft,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFF6FA), Color(0xFFFCE2ED), Color(0xFFF8D6E7)],
              ),
            ),
          ),
          Positioned(
            top: -90,
            right: -60,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFFF9EC7).withValues(alpha: 0.38),
              ),
            ),
          ),
          Positioned(
            bottom: -100,
            left: -70,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFF7BCE4).withValues(alpha: 0.36),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Top Back Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _ink, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Text(
                        widget.store.isLoggedIn ? 'Tài khoản Cloud' : 'Đồng bộ tài khoản',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!widget.store.isLoggedIn) ...[
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(22),
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Color(0xFFFFEDF4), Color(0xFFF68BB8)],
                                ),
                                border: Border.all(color: Colors.white, width: 1.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: _pink.withValues(alpha: 0.3),
                                    blurRadius: 20,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: const Text('🌸', style: TextStyle(fontSize: 32)),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Sakura Kotoba',
                              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _ink),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Đồng bộ từ vựng & thẻ nhớ giữa Mac và Android',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: _inkSoft),
                            ),
                            const SizedBox(height: 22),
                          ],
                          AuthGlassCard(
                            radius: 28,
                            padding: const EdgeInsets.all(22),
                            child: widget.store.isLoggedIn ? _buildLoggedInProfile() : _buildAuthForm(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
