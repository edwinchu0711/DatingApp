/// The basic profile rules shared by registration and profile editing.
abstract final class ProfileFormValidation {
  static String? name(String? value) =>
      value?.trim().isEmpty ?? true ? '請輸入暱稱' : null;

  static String? phone(String? value) =>
      value?.trim().isEmpty ?? true ? '請輸入電話' : null;

  static String? age(String? value) {
    if (value?.trim().isEmpty ?? true) return '請輸入年齡';
    final age = int.tryParse(value!.trim());
    return age == null || age < 18 || age > 120 ? '年齡需介於 18-120' : null;
  }
}
