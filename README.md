# Dating App — AI 驅動的深夜配對交友應用

> 一款以 **AI 紅娘「阿月」** 為核心的 Flutter 交友 App，透過 Big Five 性格分析、自然對話與主動關心，為使用者在校準配對、破冰聊天與關係經營上提供全程陪伴。

---

## 目錄

- [專案簡介](#專案簡介)
- [核心功能](#核心功能)
  - [1. 使用者認證系統](#1-使用者認證系統)
  - [2. 個人資料管理](#2-個人資料管理)
  - [3. AI 性格對話（Big Five 測評）](#3-ai-性格對話big-five-測評)
  - [4. AI 紅娘配對對話](#4-ai-紅娘配對對話)
  - [5. 配對推薦與邀請](#5-配對推薦與邀請)
  - [6. 一對一私密聊天](#6-一對一私密聊天)
  - [7. AI 回覆建議（Guidance）](#7-ai-回覆建議guidance)
  - [8. 阿月悄悄話（Mediator 私聊）](#8-阿月悄悄話mediator-私聊)
  - [9. 關係趣味測驗](#9-關係趣味測驗)
  - [10. 主動關心機制](#10-主動關心機制)
  - [11. 個人設定頁](#11-個人設定頁)
  - [12. 多主題系統](#12-多主題系統)
- [技術架構](#技術架構)
- [安裝與執行](#安裝與執行)
- [專案結構](#專案結構)
- [API 端點一覽](#api-端點一覽)
- [開發日誌](#開發日誌)
- [致謝](#致謝)

---

## 專案簡介

本專案是一個基於 **Flutter** 前端 + **Appwrite** 後端服務 + **Match Maker（Python FastAPI）** AI 後端的交友應用程式。有別於一般「滑卡片」式交友 App，本應用以 **AI 紅娘「阿月」** 為核心仲介角色，透過自然對話逐步理解使用者的性格與此刻感受，再以此為基礎進行配對推薦、破冰協助與關係經營引導。

### 設計理念

| 階段 | 阿月做的事 |
|------|-----------|
| 認識你 | 透過 Big Five 對話測評建立性格模型 |
| 幫你配 | 綜合性格分析主動推薦合適對象 |
| 幫你聊 | 在聊天室提供回覆建議，降低破冰壓力 |
| 幫你經營 | 私下幫你探口風、協調約會、觀察關係 |

---

## 核心功能

Preference Lifecycle v2 已由 PR #45 合併至 main；完整管理 UI、V2 API、stale action refs 與目前 backend readiness 見 [Preference Lifecycle V2 client 整合](docs/PREFERENCE_LIFECYCLE_V2.md)。現有 enabled internal population 已完成 migration，不再以逐人 confirmation 作 rollout blocker；此合併不代表 semantic activation／APK packaging 已完成。

### 1. 使用者認證系統

> 檔案：`lib/services/auth_service.dart`、`lib/pages/login_page.dart`、`lib/pages/register_page.dart`

- **Email / 密碼註冊與登入**：透過 Appwrite Account 建立 Email Session。
- **Google OAuth 登入**：整合 Appwrite OAuth2 Session 與 `google_sign_in`。
- **自動登入狀態管理**：App 啟動時由 `AuthCheck`（`main.dart`）依序檢查 — 登入狀態 → 個人資料完整性 → 決定進入登入頁 / 資料補充頁 / 主頁面。
- **Mock 測試模式**：`AuthService.useMock` 可切換至 `MockAuthService`，免後端即可進行 UI 開發與測試。

### 2. 個人資料管理

> 檔案：`lib/pages/profile_setup_page.dart`、`lib/pages/settings_page.dart`（含 `ProfileEditPage`）

- **強制資料補充**：首次登入若無個人資料，自動進入 `ProfileSetupPage`，必須完成後才能進入主應用。
- **欄位**：姓名、性別、電話、年齡、地區（台灣 22 縣市下拉）、興趣、自介（userinfo，500 字上限）。
- **大頭貼上傳**：使用 `image_picker` 選圖，上傳至 Appwrite Storage，並以原生位元組（Bytes）即時渲染，解決 Ngrok 環境下圖片無法顯示的問題。
- **資料編輯**：設定頁內建 `ProfileEditPage`，支援即時編輯與儲存。

### 3. AI 性格對話（Big Five 測評）

> 檔案：`lib/pages/personality_chat_page.dart`、`MatchmakingApiService.sendPersonalityMessage`

- 以自然對話方式進行 **Big Five 性格測評**，AI 會引導使用者聊天並逐步建立性格模型。
- 測評完成（`is_big_five_complete`）後自動切換至 **深度性格探索（deep_profile）** 狀態，持續深化理解。
- 註冊流程詢問的是使用者平常活動／興趣，保存為 Mongo profile 的 `initial_interest`；不是把一次性的「最近想做什麼」當成長期興趣。
- 支援 **初始興趣 seeding**：首次進入只向後端取得一個具體、依興趣客製化的問題；等待時顯示 loading，不先插入第二個罐頭問句。沒有興趣資料時才問一個「平常都在做什麼」的問題。
- 已保存的 opening／回答會在重新進入時恢復；相容歷史端點暫時為空也不重送 opening request，失敗時提供明確重試。
- 對話紀錄持久化於後端，重新進入頁面會載入歷史訊息。

### 4. AI 紅娘配對對話

> 檔案：`lib/pages/match_chat_page.dart`、`MatchmakingApiService.sendAssistantMessage`

- **與阿月聊聊此刻感受**：使用者可隨意談論最近的心情、偏好，阿月會軟化 AI 語氣（`_softenAiCopy`）後回覆。
- **可持久化配對進度**：開始搜尋後輪詢 canonical `/api/match/status`，同頁更新 queued/running step；不必離開頁面再進來才看到進度。
- **阿月牽線收件匣（MatchHubPage）**：一般 `relationship_match` 與活動 `event_invitation` 名額政策分開，可同時呈現多張人物／主題／活動邀請。一般聊天顯示搜尋進度與進入 Hub 的入口，不以聊天文字代替卡片決策。
- 卡片由 `/api/match/state` hydration；新卡與歷史卡都可顯示 viewer-bound 對方暱稱與配對理由。Event 卡另保留公開活動、場地、台灣時間、來源及 `chat_reused`。
- 決策成功後立即套用 canonical 狀態：第一方接受顯示等待對方／取消邀請，不需切頁；只有雙方接受且後端回傳授權對象才開啟聊天室。
- 婉拒可選「只婉拒，不記錄」或勾選 server 提供的原因後「記錄原因並婉拒」；只有後者會送 `explicit_reasons`，交由後端寫成 owner 的 `AVOIDS -> Concept`。
- 歷史／持久快取會過濾舊版缺少 namespace、沒有理由的 `incoming_match_intro` 重複卡，不影響正常文字與正式可操作提案。
- **搜尋先確認**：一般認識與找活動伴都預設先看人選／推薦說明，再決定邀請；只有明確要求找到就代送，確認按鈕才是「開始找並送出邀請」。不因聊天滿三句就自動搜尋或導航。
- **拒絕原因**：Hub 的「先不用」先開既有理由視窗；「先不拒絕」不送請求，opt-out 不寫偏好，opt-in 只傳勾選項目，保留 status/revision CAS。
- **記憶頁**：以 stance 顯示 prefer／avoid，不顯示 Concept.kind 作為方向；interest／activity／partner_trait 仍是後端分類。
- **更新方式**：Flutter 開發版需 hot restart（終端大寫 R）；舊 APK 需重新建置安裝，Server 重啟不會更新手機程式。API 固定使用 https://service.misproject.us.ci/。
- **訊息類型區分**：支援一般文字訊息與 `mediator_card` 類型卡片訊息。

### 5. 配對推薦與邀請

> 檔案：`lib/pages/matching_page.dart`、`lib/pages/match_results_page.dart`

**配對首頁（MatchingPage）包含：**
- **性格摘要卡**：顯示目前 Big Five 性格摘要與深度性格摘要。
- **優化建議（Optimization Items）**：AI 列出可改善的特質與原因，幫助使用者提升配對品質。
- **AI 記憶（Profile Memories）**：阿月記住的使用者標籤與立場。
- **收到的配對邀請**：列出其他人主動發起的配對邀請，附推薦理由、性格摘要與特色標籤（VibeTag）。

**配對結果頁（MatchResultsPage）：**
- 向後端請求配對（`/api/match`），回傳 `MatchCandidate` 列表。
- 每位候選人附帶：顯示名稱、對比標籤（contrast_label）、推薦理由、特色標籤。
- 舊式結果頁仍保留 `/api/match/accept`、`/api/match/decline` 相容流程；現行 Hub 新提案統一使用帶 namespace 與 expected status/revision 的 `/api/match/decision`。
- 支援接受、婉拒與等待中的取消邀請；409 只刷新 canonical state，不自動重送原決策。
- Event invitation 雙方接受後沿用或建立 canonical pair room，並以 match-scoped key 顯示一次 `event_invitation_accepted` 活動介紹卡；既有配對也會看到本次活動開場，不建立第二段關係。

### 6. 一對一私密聊天

> 檔案：`lib/pages/chat_room_page.dart`、`lib/services/chat_service.dart`、`lib/pages/chat_list_page.dart`

- **聊天對象列表（ChatListPage）**：僅顯示已接受配對（`role == 'user'`）的聯絡人，附大頭貼與未讀紅點。
- **獨立房間設計**：以 `roomId = hash(sorted(userIdA, userIdB))` 生成，確保 A↔B 的對話其他使用者無法讀取。
- **輪詢同步（Polling）**：每 3 秒輪詢新訊息，取代不穩定的 WebSocket 連線，穩定且省資源。
- **AnimatedList 飛入動畫**：新訊息以由下而上的滑動 + 淡入動畫呈現。
- ** pending / failed 狀態**：訊息先以本地 pending 狀態顯示，伺服器確認後轉為正式；傳送失敗則標記為 failed 並提示「訊息因安全考量未送出」。
- **對方大頭貼**：以 Appwrite `getFileView` 取得原生圖檔 Bytes 渲染。

### 7. AI 回覆建議（Guidance）

> 檔案：`lib/pages/chat_room_page.dart`、`MatchmakingApiService.getGuidanceSuggestion`

- 在一對一聊天室中，使用者可點擊 **「回覆建議」** 按鈕。
- AI 會根據目前對話上下文（或輸入框草稿）生成 **自然、不尷尬的回覆方向**。
- 一鍵套用建議至輸入框，使用者可再編輯後送出。
- 每次送出訊息會自動回報 guidance activity，供 AI 校準後續建議品質。
- 回應包含 `health_score`（關係健康分）與 `audit_trail`（決策稽核軌跡）。

### 8. 阿月悄悄話（Mediator 私聊）

> 檔案：`lib/pages/mediator_private_chat_page.dart`、`MatchmakingApiService.sendMediatorPrivateMessage`

- **從一對一聊天室進入**：點擊頂列月亮圖示即可進入與阿月的 **獨立私聊空間**，討論特定配對對象。
- **快速行動按鈕**：
  - 「幫我探探他的口風」
  - 「幫我問一件他的有趣小事」
  - 「幫我們協調約會」
  - 「你看完我們最近聊天，有什麼觀察？」
- **私聊與雙人聊天室隔離**：阿月的回覆只有使用者本人可見，對方看不到。
- **未讀紅點**：聊天室頂列月亮圖示會顯示阿月私聊的未讀數紅點（每 5 秒輪詢更新）。

### 9. 關係趣味測驗

> 檔案：`lib/pages/mediator_private_chat_page.dart`、`MatchmakingApiService.startRelationshipQuiz`

- 在阿月悄悄話頁面中，使用者可發起 **雙人關係趣味測驗**。
- 流程：`start` → 回答多選題 → `answer` → 等待對方作答 → 產出 `RelationshipQuizResult`（配對答數、總題數、一致答案列表）。
- 支援 **抽話題（draw topic）**：由 AI 提供測驗主題。
- 狀態機：`idle` → `active` → `completed` / `expired`，頁面依狀態顯示不同 UI。

### 10. 主動關心機制

> 檔案：`lib/pages/match_chat_page.dart`（`_checkProactiveMessage`）、`MatchmakingApiService.proactiveCheck`

- 阿月會 **主動** 發送訊息或配對卡片，不需要使用者先開口。
- 透過 `/api/proactive_check`（每 5 秒輪詢）偵測新事件：
  - `match_proposal` / `incoming_match_interest`：一般或 Event 新提案 → 依 namespace 顯示／更新對應 Mediator Card。
  - `match_connected`：配對被接受 → 自動開啟與對方的聊天室。
  - 一般關心訊息：以打字動畫飛入。
- Proactive event 與頁面初始化都會再讀 canonical match state；較舊的輪詢／快取結果不能復活已接受、婉拒或過期卡片。
- **頻率可調**：使用者在設定頁可選擇主動關心頻率 — 關閉 / 每分鐘 / 每 10 分鐘 / 每天。

### 11. 個人設定頁

> 檔案：`lib/pages/settings_page.dart`

- **個人資料卡**：大頭貼、姓名、地區標籤、主動關心頻率標籤。
- **編輯個人資料**：進入 `ProfileEditPage` 修改欄位。
- **AI 關心頻率設定**：`none` / `60s` / `600s` / `86400s`，即時同步至後端。
- **主題切換**。
- **登出**：清除 Appwrite Session 並返回登入頁。

### 12. 多主題系統

> 檔案：`lib/theme/app_theme.dart`、`lib/widgets/custom_widgets.dart`

- 內建 **4 種主題**：
  | 主題 | 風格 |
  |------|------|
  | `dark`（黑色主題） | 深色基底 + 暖黃品牌色 |
  | `light`（白色主題） | 純白基底 + 柔黃品牌色 |
  | `nightBlue`（夜藍主題） | GitHub 風格深藍 + 科技藍 |
  | `retroAyue`（阿月像素主題） | 暖米色基底 + 桃橘 + 薄荷綠 |
- 透過 `ThemeProvider`（Provider）管理，以 `shared_preferences` 持久化。
- 每套主題皆定義完整的色彩 token（background / surface / brand / bubble 等），聊天氣泡、卡片、導航列皆自動適配。

---

## 技術架構

### 前端

| 項目 | 說明 |
|------|------|
| 框架 | Flutter 3.x（Dart SDK ^3.11.3） |
| UI 設計 | Material Design 3 + 自訂 GlassCard / GlowAvatar / DreamyBackground |
| 狀態管理 | Provider（主題）+ StatefulWidget（頁面級） |
| 路由 | Navigator + MaterialPageRoute + 自訂 PageRouteBuilder（漸層滑入轉場） |

### 後端服務

| 服務 | 用途 |
|------|------|
| **Appwrite** | 使用者認證（Account）、資料庫（dating_db）、檔案儲存（Storage） |
| **Firebase** | `firebase_core` + `google_sign_in`（Google OAuth 輔助） |
| **Match Maker（Python FastAPI）** | AI 配對引擎、性格分析、紅娘對話、回覆建議、關係測驗 |

### 關鍵依賴

```
appwrite: ^13.0.0          # Appwrite SDK
firebase_core: ^3.1.1      # Firebase 核心
firebase_auth: ^5.1.1      # Firebase Auth
google_sign_in: ^6.2.1     # Google 登入
image_picker: ^1.1.2       # 大頭貼選圖
shared_preferences: ^2.3.2 # 主題持久化
provider: ^6.1.1           # 狀態管理
http: ^1.6.0               # Match Maker API 通訊
```

---

## 安裝與執行

### 環境需求

- Flutter SDK（>= 3.11.3）
- Android SDK / iOS Xcode / Web / Desktop（依目標平台）
- Appwrite 伺服器（本地端或雲端）
- Match Maker 後端伺服器（預設 `https://service.misproject.us.ci`）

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
   - 編輯 `lib/services/appwrite_config.dart`，設定 `endpoint` 與 `projectId`。
   - 確認 Appwrite 已建立 `dating_db` 資料庫與對應集合（users / chat_messages）。

4. **配置 Match Maker 後端**
   - 預設連線位址為 `https://service.misproject.us.ci`。
   - 可透過 Dart define 覆寫：`flutter run --dart-define=MATCHMAKER_API_URL=https://your-server.com`。

5. **執行應用**
   ```bash
   flutter run
   ```

---

## 專案結構

```
lib/
├── main.dart                          # 進入點；AuthCheck 自動分流（登入/資料補充/主頁）
├── firebase_options.dart              # Firebase 平台配置
├── pages/                             # 頁面層
│   ├── login_page.dart                # 登入頁（Email + Google OAuth）
│   ├── register_page.dart             # 註冊頁
│   ├── profile_setup_page.dart        # 首次資料補充（強制完成）
│   ├── main_page.dart                 # 主頁（底部導航：聊天/配對/我的）
│   ├── chat_list_page.dart            # 聊天對象列表
│   ├── chat_room_page.dart            # 一對一聊天室 + AI 回覆建議
│   ├── matching_page.dart             # 配對首頁（性格摘要/優化/邀請）
│   ├── match_results_page.dart        # 配對結果（接受/拒絕候選人）
│   ├── match_chat_page.dart           # 阿月配對對話 + 主動關心輪詢
│   ├── personality_chat_page.dart     # Big Five 性格對話
│   ├── mediator_private_chat_page.dart# 阿月悄悄話 + 關係測驗
│   └── settings_page.dart             # 設定頁（含 ProfileEditPage）
├── services/                          # 服務層
│   ├── appwrite_config.dart           # Appwrite Client 配置
│   ├── auth_service.dart              # 認證 + 資料庫 + Storage 操作
│   ├── mock_auth_service.dart         # Mock 模式（免後端測試）
│   ├── chat_service.dart              # Appwrite 一對一聊天訊息 CRUD
│   └── matchmaking_api_service.dart   # Match Maker API 封裝（16+ 端點）
├── theme/
│   └── app_theme.dart                 # 4 套主題定義 + ThemeProvider
└── widgets/
    └── custom_widgets.dart            # DreamyBackground / GlassCard / GlowAvatar / FloatingNavBar ...
```

---

## API 端點一覽

`MatchmakingApiService` 封裝了與 Match Maker 後端的所有通訊：

| 端點 | 方法 | 功能 |
|------|------|------|
| `/api/init` | GET | 取得配對分析（性格摘要、優化建議、記憶） |
| `/api/chat` | POST | 性格對話（big_five / deep_profile） |
| `/api/chat/messages/{state}` | GET | 取得性格對話歷史 |
| `/api/direct_chat` | POST | 阿月配對對話 |
| `/api/messages/ai_assistant` | GET | 取得阿月對話歷史 |
| `/api/proactive_check` | GET | 主動關心輪詢 |
| `/api/match` | POST | 請求配對推薦 |
| `/api/match/request` | POST | 在阿月聊天室建立持久化配對搜尋 job |
| `/api/match/status` | GET | 取得搜尋進度與一般／Event 獨立 live slot |
| `/api/match/state` | GET | 依 match ID hydrate canonical 卡片、暱稱、公開 Event 與拒絕選項 |
| `/api/match/decision` | POST | 以 namespace + expected status/revision 接受、婉拒或取消 |
| `/api/match/cancel` | POST | 取消 queued/running 配對搜尋 |
| `/api/match/accept` | POST | 舊式配對結果頁接受相容入口 |
| `/api/match/decline` | POST | 舊式配對結果頁婉拒相容入口 |
| `/api/match/events/discover/status` | GET | 讀取 Event discovery singleton job 公開進度 |
| `/api/notifications` | GET | 取得配對邀請通知 |
| `/api/contacts` | GET | 取得聯絡人清單 |
| `/api/mediator/private` | POST | 發送阿月私聊訊息 |
| `/api/mediator/private/{otherId}` | GET | 取得阿月私聊歷史 |
| `/api/relationship/fun/{otherId}` | GET | 取得關係測驗狀態 |
| `/api/relationship/quiz/start` | POST | 啟動關係測驗 |
| `/api/relationship/quiz/answer` | POST | 回答測驗 |
| `/api/relationship/topic` | POST | 抽測驗話題 |
| `/api/guidance/suggestion` | POST | 取得 AI 回覆建議 |
| `/api/guidance/activity` | POST | 回報 guidance 活動 |
| `/api/guidance/status` | GET | 取得 guidance 狀態 |
| `/api/settings` | POST | 更新主動關心頻率 |


---

**開發者**：BoB
**版本**：2.0.0
**最後更新**：2026-07-12
