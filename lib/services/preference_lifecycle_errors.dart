import 'ayue_v3_api_service.dart';

bool stalePreferenceError(Object error) =>
    error is AyueV3ApiException &&
    {
      'stale_source',
      'stale_preview',
      'source_receipt_expired',
      'preview_expired',
      'preference_source_superseded',
    }.contains(error.code);

String preferenceErrorMessage(Object error) {
  if (stalePreferenceError(error)) return '偏好來源或預覽已變更／到期，請重新讀取後再次檢視與確認；未強行提交。';
  if (error is AyueV3ApiException) {
    if (error.statusCode == 401 || error.code == 'owner_auth_required') {
      return '登入身分已失效，請重新登入；沒有以其他帳號繼續操作。';
    }
    if (error.code == 'preference_bootstrap_disabled') {
      return '後端尚未啟用偏好完整集合確認；目前只供檢視，不會自動遷移。';
    }
    if (error.code == 'owner_disabled' ||
        error.code?.contains('profile') == true ||
        error.code?.contains('identity') == true ||
        error.code == 'preference_owner_not_ready') {
      return '帳號、個人資料或偏好身分尚未能唯一確認。請重新讀取或聯絡管理員，不能繼續提交。';
    }
    if (error.code?.contains('projection_pending') == true) {
      return '偏好資料正在同步，請稍後重新讀取；不要重複提交。';
    }
    if (error.code == 'untrusted_owner_api') return error.message;
    if (error.code == 'invalid_preference_text' ||
        error.code == 'invalid_preference_set') {
      return error.message;
    }
    if (error.statusCode == 422) {
      return '後端無法安全採用這份內容。請逐筆檢視完整文字與喜好／不喜歡方向，不會自動拆分或改寫。';
    }
    if (error.statusCode == 409) return '偏好狀態已變更，請重新讀取；不能沿用舊預覽提交。';
  }
  if (error is FormatException) return '後端未提供可驗證的完整偏好資料，目前不能確認或修改。';
  return '暫時無法確認處理結果。請重新讀取狀態，不要重複提交；已儲存的偏好不會因向量仍在準備而算失敗。';
}
