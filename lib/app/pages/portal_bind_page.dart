import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/design/prism.dart';

/// 统一身份认证绑定与 AHPU Next 通行密钥导入/导出页。
class PortalBindPage extends StatefulWidget {
  const PortalBindPage({super.key, required this.authEngine});

  final AhpuAuthEngine authEngine;

  @override
  State<PortalBindPage> createState() => _PortalBindPageState();
}

class _PortalBindPageState extends State<PortalBindPage> {
  final TextEditingController _sidCtrl = TextEditingController();
  final TextEditingController _pwdCtrl = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final PortalCredential? cred = widget.authEngine.credential.value;
    if (cred != null) {
      _sidCtrl.text = cred.studentId;
    }
  }

  @override
  void dispose() {
    _sidCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.authEngine.bindCredentials(
        studentId: _sidCtrl.text,
        password: _pwdCtrl.text,
      );
      if (!mounted) return;
      _pwdCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('统一身份认证绑定成功')),
      );
    } on CampusException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '登录校验失败，请检查学号密码及网络后重试');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _unbind() async {
    await widget.authEngine.unbind();
    if (!mounted) return;
    _sidCtrl.clear();
    _pwdCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已解除绑定并清理本机 Cookie 与凭据')),
    );
  }

  void _showExportPasskeySheet() {
    final String token = widget.authEngine.exportPasskey();
    showPrismSheet<void>(
      context: context,
      title: '导出 AHPU Next 通行密钥',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: QrImageView(
                  data: token,
                  size: 196,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: PrismSpacing.md),
              Text(
                '通行密钥采用 AES-128 加密，包含你的统一门户凭据，请仅在自己的设备间转移，切勿分享给他人。',
                textAlign: TextAlign.center,
                style: PrismTypography.footnote.copyWith(color: p.textSecondary),
              ),
              const SizedBox(height: PrismSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: token));
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制通行密钥到剪贴板')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('复制加密密钥'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showImportPasskeySheet() {
    final TextEditingController ctrl = TextEditingController();
    showPrismSheet<void>(
      context: context,
      title: '导入 AHPU Next 通行密钥',
      builder: (BuildContext ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: '粘贴以 ahpukey1: 开头的加密密钥',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: PrismSpacing.md),
              FilledButton(
                onPressed: () async {
                  final String raw = ctrl.text;
                  Navigator.of(ctx).pop();
                  setState(() {
                    _submitting = true;
                    _error = null;
                  });
                  try {
                    await widget.authEngine.importPasskey(raw);
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('通行密钥导入并验证成功')),
                    );
                  } on CampusException catch (e) {
                    if (!mounted) return;
                    setState(() => _error = e.message);
                  } finally {
                    if (mounted) setState(() => _submitting = false);
                  }
                },
                child: const Text('导入并验证'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('统一身份认证')),
      body: ValueListenableBuilder<PortalCredential?>(
        valueListenable: widget.authEngine.credential,
        builder: (BuildContext context, PortalCredential? cred, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              PrismSpacing.xxl,
            ),
            children: <Widget>[
              if (cred != null) ...<Widget>[
                PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          PrismIconTile(
                            icon: Icons.verified_user_rounded,
                            tint: p.success,
                            size: 44,
                            iconSize: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '已绑定统一门户',
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  '学号 ${cred.maskedStudentId}',
                                  style: PrismTypography.footnote.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _showExportPasskeySheet,
                              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                              label: const Text('导出通行密钥'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _unbind,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.danger,
                                side: BorderSide(
                                  color: p.danger.withValues(alpha: 0.4),
                                ),
                              ),
                              child: const Text('解除绑定'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: PrismSpacing.cardGap),
              ],
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      cred == null ? '绑定学号与密码' : '更新密码或切换账号',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '凭据仅通过 Android Keystore 加密保存在本机，直连学校金智统一认证中心。',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.md),
                    TextField(
                      controller: _sidCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '学号 / 工号',
                        filled: true,
                        fillColor: p.surfaceBlock,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(PrismRadius.md),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    TextField(
                      controller: _pwdCtrl,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: '统一身份认证密码',
                        filled: true,
                        fillColor: p.surfaceBlock,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(PrismRadius.md),
                          borderSide: BorderSide.none,
                        ),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: PrismSpacing.sm),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: ShapeDecoration(
                          color: p.dangerContainer,
                          shape: PrismShape.rounded(PrismRadius.sm),
                        ),
                        child: Text(
                          _error!,
                          style: PrismTypography.footnote.copyWith(
                            color: p.onDangerContainer,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: PrismSpacing.md),
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('验证并保存'),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    OutlinedButton.icon(
                      onPressed: _submitting ? null : _showImportPasskeySheet,
                      icon: const Icon(Icons.key_rounded, size: 18),
                      label: const Text('从通行密钥导入'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
