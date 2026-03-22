# Dating App - 交友應用程式

## 專案說明

這是一個基於 Flutter 和 Appwrite 開發的交友應用程式，支援 Email/密碼登入和 Google OAuth 登入。

## 主要功能

### ✅ 已完成功能

1. **使用者認證系統**
   - Email/密碼註冊與登入
   - Google OAuth 登入
   - 自動登入狀態管理

2. **資料管理**
   - 使用者資料儲存至 Appwrite Database
   - 登入後自動檢查資料完整性
   - 資料補充頁面（強制完成個人資料）

3. **個人資料設定**
   - 姓名、性別、電話、年齡、地區
   - 大頭貼片上傳
   - 資料編輯功能

## 技術架構

### 前端
- **框架**: Flutter 3.x
- **語言**: Dart
- **UI 設計**: Material Design 3

### 後端
- **BaaS**: Appwrite
- **資料庫**: Appwrite Database (dating_db)
- **儲存**: Appwrite Storage
- **認證**: Appwrite Auth

## 安裝與執行

### 環境需求
- Flutter SDK
- Android SDK
- Appwrite 本地端或雲端伺服器

### 配置步驟

1. **克隆專案**
   ```bash
   git clone https://github.com/edwinchu0711/DatingApp.git
   cd DatingApp
   ```

2. **安裝依賴**
   ```bash
   flutter pub get
   ```

3. **配置 Appwrite**
   - 修改 `lib/services/appwrite_config.dart`
   - 設定 endpoint 和 projectId

4. **執行應用**
   ```bash
   flutter run
   ```

## 專案結構

```
lib/
├── main.dart                 # 應用程式進入點
├── pages/                    # 頁面
│   ├── login_page.dart       # 登入頁
│   ├── register_page.dart    # 註冊頁
│   ├── profile_setup_page.dart # 資料補充頁
│   ├── main_page.dart        # 主頁面
│   ├── settings_page.dart    # 設定頁
│   └── ...
├── services/                 # 服務層
│   ├── auth_service.dart     # 認證服務
│   └── appwrite_config.dart  # Appwrite 配置
└── ...
```

## Git Branch

- **Openclaw**: 主要開發分支

## 開發日誌

### 2026-03-22
- 初始版本建立
- 完成 Email/密碼認證
- 完成 Google OAuth 整合
- 完成資料補充流程

## 致謝

感謝使用本應用程式！

---

**開發者**: Edwin Chu  
**版本**: 1.0.0  
**最後更新**: 2026-03-22
