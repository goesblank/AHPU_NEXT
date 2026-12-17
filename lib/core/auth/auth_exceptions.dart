/// AHPU Next 统一校园网络与鉴权异常分层。
///
/// 跨层包装时必须保留原始 [cause] 与 [originalStackTrace]，便于脱敏诊断定位。
class CampusException implements Exception {
  const CampusException(
    this.message, {
    required this.code,
    this.stage,
    this.statusCode,
    this.cause,
    this.originalStackTrace,
  });

  final String message;
  final String code;
  final String? stage;
  final int? statusCode;
  final Object? cause;
  final StackTrace? originalStackTrace;

  @override
  String toString() =>
      '$runtimeType($code${stage != null ? '@$stage' : ''}): $message';
}

/// 网络超时、断网、DNS 或 TLS 握手失败。
class CampusNetworkError extends CampusException {
  const CampusNetworkError(
    super.message, {
    super.code = 'network_error',
    super.stage,
    super.statusCode,
    super.cause,
    super.originalStackTrace,
  });
}

/// 学号/密码缺失、错误、账号被锁定或网页会话已失效。
class CampusCredentialError extends CampusException {
  const CampusCredentialError(
    super.message, {
    super.code = 'credential_invalid',
    super.stage,
    super.statusCode,
    super.cause,
    super.originalStackTrace,
  });
}

/// CAS 认证流程异常（例如触发验证码、重定向过多或 WebVPN 换票被拒）。
class CampusAuthError extends CampusException {
  const CampusAuthError(
    super.message, {
    super.code = 'auth_failed',
    super.stage,
    super.statusCode,
    super.cause,
    super.originalStackTrace,
  });
}

/// 校内业务接口返回 5xx、意外 HTML 或格式错误。
class CampusServiceError extends CampusException {
  const CampusServiceError(
    super.message, {
    super.code = 'service_error',
    super.stage,
    super.statusCode,
    super.cause,
    super.originalStackTrace,
  });
}
