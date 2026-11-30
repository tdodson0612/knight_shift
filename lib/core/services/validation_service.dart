// lib/core/services/validation_service.dart

class ValidationService {
  static String? validateEmail(String email) {
    final value = email.trim();

    if (value.isEmpty) return "Email is required";

    final regex = RegExp(r'^[^@]+@[^@]+\.[^@]+');
    if (!regex.hasMatch(value)) return "Invalid email format";

    return null;
  }

  static String? validateRole(String role) {
    // 'accountant' added: read-only bookkeeper seat, scoped to
    // payroll viewing only. Deliberately excluded from
    // RoleService.isManager() — see that file's comment.
    const allowed = ['employee', 'manager', 'admin', 'accountant'];

    if (!allowed.contains(role)) {
      return "Invalid role";
    }

    return null;
  }

  static String? validateCompanyId(String? companyId) {
    if (companyId == null || companyId.isEmpty) {
      return "Missing company context";
    }
    return null;
  }

  static String? validateUserId(String? userId) {
    if (userId == null || userId.isEmpty) {
      return "Missing user context";
    }
    return null;
  }

  /// Overnight shifts are fine (end on the next day); anything from
  /// 15 minutes up to 24 hours is accepted.
  static String? validateShiftTime(DateTime start, DateTime end) {
    if (!end.isAfter(start)) {
      return "Shift end must be after start";
    }
    final minutes = end.difference(start).inMinutes;
    if (minutes < 15) {
      return "Shift must be at least 15 minutes";
    }
    if (minutes > 24 * 60) {
      return "Shift too long (24 hours max)";
    }
    return null;
  }

  /// The first problem with a sign-up form, or null if it's all valid.
  static String? validateSignup({
    required String name,
    required String email,
    required String password,
  }) {
    if (name.trim().isEmpty) return "Enter your name";
    final emailError = validateEmail(email);
    if (emailError != null) return emailError;
    if (password.length < 8) {
      return "Use at least 8 characters for your password";
    }
    return null;
  }
}
