# 聊天、圖片快取與離線閱讀

## 行為

- 雙人聊天、固定／多房阿月聊天、悄悄話、性格探索各保留最近 50 則。
- 先呈現快取，再同步最新資料；較舊紀錄仍沿用各聊天室的歷史載入。
- Android／iOS 使用應用程式私有檔案，Web 使用 IndexedDB。圖片共用 200 MiB 上限、32 MiB 位元組記憶體上限、3 天背景更新週期與 LRU 淘汰。圖片尺寸與下載時間一併保存。
- 已成功登入且未登出的帳號，可在離線重開後閱讀本機資料；恢復連線後重新驗證。唯讀期间不傳訊息、上傳、改行程或自動發起對話。
- 登出撤銷快取世代，清除帳號資料；晚到回應不能重新寫入。Web 分頁同步登出。
- Enter 換行；Ctrl／⌘＋Enter 或按鈕送出。輸入框由 1 行增高至 5 行，再於框內捲動。中文組字與空白內容不觸發快捷送出。
- 阿月行事曆位於三點選單，範圍維持昨天至未來 90 天。標題最多縮小 15%，再以省略號截斷。
- 手機使用共用相簿網格，發文最多 5 張。頭像可選擇正方形裁切、拖曳與縮放；儲存個人資料／註冊前不會上傳。
- 他人個人頁只保留左上浮動返回箭頭，不顯示頂部 AppBar／姓名區域；照片延伸至頁面頂端，捲動仍受內容上下邊界限制。

## 主要介面

`AppCache` 提供帳號分區、快照與序列化寫入；`MessageCache` 限制最新 50 則；`RoomCacheMixin` 負責無副作用的還原、同步後的操作啟用與離開時儲存。

`AppSession` 區分驗證中、線上、離線、已登出；`SessionBoundary` 在路由上層處理恢復連線及跨分頁登出。

`ImageCacheRepository` 以帳號、bucket／URL、圖片識別建立快取，`AppImageProvider` 使用穩定解碼快取識別。Appwrite 圖片仍透過原 SDK 授權下載。

Server API、網址與 ports 均維持原契約。

## 建置與驗證

Web 必須包含離線資源產生步驟：

```sh
bash scripts/build_web.sh
# GitHub Pages 子路徑：
bash scripts/build_web.sh --base-href=/dating-app-pages/
```

此腳本執行 Flutter release build，再產生版本化的 `app-shell-sw.js`。部署工作流程已使用這支腳本。不要只複製未經此步驟的 Web 產物。

```sh
flutter test --no-pub
node scripts/test_offline_shell.cjs
flutter build apk --debug --no-pub
```

離線 worker 僅保存建置時的公開資源清單，排除 API、帳號內容及未知 URL；推播 worker 的 scope 和快取獨立。新版本準備完整後，於舊頁面釋放時接替，不強制重新整理使用中的草稿。

## 已知驗證限制

- 此 Linux 工作環境可建置 Web 與 Android APK；沒有連接 Android 實機，不能執行 iOS 建置／實機測試。
- Flutter SDK 的 `flutter analyze` 在中文路徑有 LSP Content-Length 錯誤；本次以 SDK 的 `dart analyze --format machine lib` 驗證，未修改 SDK。
- 瀏覽器可能拒絕或回收持久儲存；程式降級為可用的記憶體快取。首次開啟、已清除網站資料或未完成靜態資源下載時仍需要網路。
