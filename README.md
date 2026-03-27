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
   - 自介 (userinfo) 編輯與展示支援
   - 大頭貼片上傳與原生位元組 (Bytes) 即時渲染
   - 資料編輯功能與直覺式儲存操作

4. **介面與體驗優化**
   - 支援多達 8 種客製化主題 (包含櫻花粉、海洋微風等)
   - 融入現代化柔和陰影、圓角卡片與漸層動態背景
   - 精細還原的高質感使用者設定頁面 (SettingsPage)

5. **即時私人聊天 (Private Chat)**
   - 專屬 `ChatRoomPage`：支援獨立對話氣泡與流暢的飛入彈出動畫 (AnimatedList)
   - 採用輪詢同步機制 (Polling) 保證連線穩定與節省效能
   - 獨立的房間路由設計，確保 A 與 B 的對話其他使用者無法讀取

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

### 2026-03-26 (UI & UX 重大更新與私密聊天)
- UI 全面美化：新增櫻花粉、海洋微風、薄荷綠、夕陽金等四款全新主題。
- 柔化全域卡片樣式、新增漸層與動畫背景 (GradientBackground, TweenAnimationBuilder)。
- 修正 Appwrite/Ngrok 環境下大頭貼無法顯示之問題 (改用 `getFileView` 獲取原生圖檔 Bytes)。
- 重新設計「個人設定頁面 (SettingsPage)」，支援雙色疊層背景與自介卡片。
- 個人編輯頁面新增一目瞭然的「儲存修改」漸層大按鈕。
- 串接並支援 500 字上限的「自介 (userinfo)」資料庫欄位儲存與讀取。
- **[全新]** 實作 `ChatService` 與 Appwrite `chat_messages` 資料表，支援一對一私密聊天室。
- **[全新]** 開發 `ChatListPage` 聊天對象列表與 `ChatRoomPage` 高質感氣泡聊天室。
- **[優化]** 解決 Appwrite SDK WebSocket 連線異常導致 App 卡死之 Bug，重構為穩定高效的自動輪詢 (Polling) 機制。
- **[優化]** 在聊天室導入 `AnimatedList`，只有當處於聊天室內時，新訊息才會觸發流暢的由下而上飛入放大動畫。

### 2026-03-22
- 初始版本建立
- 完成 Email/密碼認證
- 完成 Google OAuth 整合
- 完成資料補充流程

## 致謝

感謝使用本應用程式！

---

**開發者**: Edwin Chu  
**版本**: 1.1.1  
**最後更新**: 2026-03-26
