# 📸 Instagram 風格個人動態貼文功能技術規格與實作指南 (Posts Feature Spec)

本文檔為 **DatingApp** 專案中「Instagram 風格個人動態貼文功能」的完整技術規格、Appwrite 後端配置指南以及前端實作細節。

---

## 📋 1. 功能概述 (Feature Overview)

將個人頁面（`SettingsPage` / Profile Page）底部的「My Vibe」區塊替換為使用者自己的**動態貼文牆**。

### 核心特色：
1. **2-Column 4:5 直式縮圖網格**：個人頁面貼文牆採用雙欄 4:5 比例固定尺寸展現。
2. **全螢幕新增貼文頁面 (`CreatePostPage`)**：點擊個人頁面右下角 Dreamy Glass 浮動按鈕 (FAB) 觸發，支援上傳最多 5 張照片與內文說明。
3. **Dreamy Glass 貼文展開模態視窗 (`PostDetailModal`)**：點擊縮圖彈出高質感玻璃卡片，包含 4:5 多圖滑動輪播 (`PageView`)、頁碼點點、發布時間、發布者資訊與刪除選項。
4. **他人瀏覽專屬頁面 (`PublicProfilePage`)**：提供唯讀模式，自動隱藏右下角 FAB 與貼文刪除選項。
5. **Appwrite 雲端整合**：貼文資料存於 Appwrite Database，照片存於 Appwrite Storage Bucket。

---

## 🗄️ 2. Appwrite 後端設定指南 (Appwrite Backend Configuration)

### 2.1 Database 設定 (`dating_db`)
在 Appwrite Console -> **Databases** -> **`dating_db`** 中建立新 Collection：

- **Collection Name**: `user_posts`
- **Collection ID**: `user_posts`

#### 欄位 Schema 規格：

| 欄位名稱 (Attribute Key) | 類型 (Type) | 長度/格式 | 必填 | 說明 |
| :--- | :--- | :--- | :--- | :--- |
| `userId` | String | 64 | 是 | 發布者的 Appwrite User ID |
| `userName` | String | 128 | 是 | 發布者暱稱/顯示名稱 |
| `userPhotoId` | String | 256 | 否 | 發布者頭像圖片 ID/URL |
| `caption` | String | 2000 | 否 | 貼文內文說明文字 |
| `imageIds` | String Array | `string[]` | 是 | 上傳至 Storage 的圖片 File ID 清單 (最多 5 張) |
| `createdAt` | String | ISO-8601 | 是 | 貼文發布時間戳記 (例如：`2026-07-30T16:20:00.000Z`) |

#### 權限設定 (Permissions)：
- **Read Access**: `Any` (所有人可讀取)
- **Create Access**: `Users` (登入使用者可建立)
- **Update / Delete Access**: `User:[userId]` (僅建立者可更新與刪除)

---

### 2.2 Storage Bucket 設定 (`post_photos`)
在 Appwrite Console -> **Storage** 中建立專用 Bucket：

- **Bucket Name**: `post_photos`
- **Bucket ID**: `post_photos`
- **Maximum File Size**: `10MB`
- **Allowed File Extensions**: `jpg`, `jpeg`, `png`, `webp`

#### 權限設定 (Permissions)：
- **Read Access**: `Any` (公開預覽圖片)
- **Create / Delete Access**: `Users` (僅認證使用者可上傳與刪除檔案)

---

## 🎨 3. 前端介面與 UX 規格 (Frontend UI/UX Specifications)

```
+-------------------------------------------------------+
|  Personal Profile (SettingsPage)                      |
|                                                       |
|  [ Header / Hero Photo & User Info ]                  |
|  [ About Me Section ]                                 |
|                                                       |
|  動態貼文 (My Posts)                                   |
|  +-------------------+  +-------------------+         |
|  |                   |  |                   |         |
|  |   4:5 Thumbnail   |  |   4:5 Thumbnail   |         |
|  |    (Photo 1)      |  |    (Photo 2)      |         |
|  |                   |  |                   |         |
|  +-------------------+  +-------------------+         |
|  +-------------------+  +-------------------+         |
|  |   4:5 Thumbnail   |  |   4:5 Thumbnail   |         |
|  +-------------------+  +-------------------+         |
|                                                       |
|                                     [ + 新增貼文 ] (FAB)|
+-------------------------------------------------------+
```

### 3.1 個人頁面 (Own Profile / `SettingsPage`)
- 將原先 `My Vibe` 替換為 `動態貼文` 區塊。
- 若無貼文，顯示 Dreamy 風格空狀態提示卡片：「還沒有發布任何動態，點擊右下角發布第一篇動態吧 ✨」。
- 右下角新增固定浮動按鈕 (FAB)，點擊開啟全螢幕 `CreatePostPage`。

### 3.2 他人瀏覽頁面 (`PublicProfilePage`)
- 供配對成功或聊天對象查看該使用者的個人檔案。
- 顯示相同的 2-Column 4:5 貼文網格。
- **自動隱藏** 右下角新增按鈕 (FAB)。
- 點擊貼文展開時，**隱藏刪除按鈕**。

### 3.3 新增貼文頁面 (`CreatePostPage`)
- 全螢幕頁面，包含 Dreamy Glass 頂部導覽列 (`AppBar`)。
- 照片選擇器：支援一次多選最多 5 張圖片，顯示水平預覽條與右上角 `X` 移除按鈕。
- 內文輸入框：Dreamy Glass 質感的半透明輸入框。
- 發布按鈕：附帶上傳全域 Loading 狀態與進度指示。

### 3.4 貼文詳情彈窗 (`PostDetailModal`)
- Dreamy Glass 滿版/半版卡片彈窗。
- 頂部：發布者頭像、暱稱、相對發布時間（如：`2 小時前` / `3 天前`）。
- 中間：4:5 直式圖片輪播 (`PageView`) + 下方 Dots 分頁點。
- 下方：貼文內文說明區塊。
- 底部（限本人）：刪除按鈕 -> 觸發「確定要刪除這篇貼文嗎？」Dreamy 防呆對話框。

---

## 📁 4. 程式碼模組結構 (Code Structure)

| 檔案路徑 | 類型 | 說明 |
| :--- | :--- | :--- |
| `lib/services/appwrite_config.dart` | 修改 | 新增 `postsCollectionId` 與 `postsBucketId` 及 URL 輔助函式 |
| `lib/models/post_model.dart` | 新增 | 貼文資料結構模型與 `fromDocument` / `toJson` 解析 |
| `lib/services/post_service.dart` | 新增 | 封裝 Appwrite 貼文 CRUD 與 Storage 圖片批量上傳刪除邏輯 |
| `lib/pages/create_post_page.dart` | 新增 | 全螢幕新增貼文頁面 UI 與圖片選擇處理 |
| `lib/pages/public_profile_page.dart` | 新增 | 他人瀏覽專屬個人檔案頁面 |
| `lib/widgets/post_detail_modal.dart` | 新增 | Dreamy Glass 貼文展開詳情彈窗與輪播組件 |
| `lib/pages/settings_page.dart` | 修改 | 整合 2-Column 貼文網格、空狀態與右下角 FAB 浮動按鈕 |

---

## 🛠️ 5. 實作驗證清單 (Verification Checklist)

- [ ] `flutter analyze` 零錯誤與零 Warning。
- [ ] 成功選擇 1~5 張圖片並發表貼文，圖片正常上傳至 Appwrite Storage。
- [ ] 個人頁面正確載入 2-Column 4:5 貼文縮圖。
- [ ] 點擊縮圖開啟 `PostDetailModal`，圖片輪播與時間文字正常顯示。
- [ ] 本人點擊刪除按鈕，彈出防呆對話框，確認刪除後 Storage 檔案與 Database Document 同步清除。
- [ ] 他人瀏覽頁面 (`PublicProfilePage`) 隱藏 FAB 與刪除按鈕。
