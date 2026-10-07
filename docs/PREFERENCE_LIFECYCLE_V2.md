# DatingApp Preference Lifecycle V2：client 整合現況

## TL;DR

PR #45 已合併至 main：`66ba6e8ecd3f2adbcaf95859073eac906e78dc8c`；接受的 implementation head 為 `02e65e8b06862f1655cd401f5625af625dd105b5`。Backend production authority 為 `709ffc9da2c6649ae55f27a182a9703d92694245`（PR #29）。Client 負責完整偏好管理、owner authentication 與 server receipt/ref；**不生成 canonical key、不猜 migration、不建立 legacy identity**。

目前 enabled internal population 的一次性 administrative migration 已完成；不再等待24位 owner逐人 consent。Confirmation UI/API 保留给未來外部／需本人確認的使用者；這不授權 silent migration。Client merge 不代表 semantic activation 或 APK packaging 完成。

## Relevant Source Files

| 邊界 | Source |
| --- | --- |
| 完整 source、preview/commit、owner-only add/action API | [ayue_v3_api_service.dart](../lib/services/ayue_v3_api_service.dart#L1252-L1523) |
| 唯一主要 preference surface，含 relationship 區塊 | [AyueMemoryPage](../lib/pages/ayue_memory_page.dart) |
| review、consent、stale refetch、add/edit/delete 共用元件 | [PreferenceManagementSection](../lib/widgets/preference_management_section.dart) |
| session-scoped full source cache／singleflight／mutation invalidation | [MemoryCacheRepository](../lib/services/memory_cache_repository.dart) |
| 首次提示與 EMPTY／READY 判斷 | [prompt](../lib/widgets/preference_lifecycle_prompt.dart#L37-L64)、[models](../lib/services/preference_lifecycle_models.dart) |
| validation / error wording | [models](../lib/services/preference_lifecycle_models.dart#L1-L34)、[errors](../lib/services/preference_lifecycle_errors.dart) |
| Voice 明確新增 | [app_voice_action_executor.dart](../lib/services/app_voice/app_voice_action_executor.dart) |

## Architecture diagram

```mermaid
flowchart TD
    U["Owner：new / EMPTY / existing"] -->|"JWT + full source"| C["DatingApp preference management"]
    C -->|"owner API; opaque ref / fresh receipt"| S["Backend lifecycle + Identity V2 authority"]
    S -->|"same owner and polarity"| G["active PREFERS / AVOIDS"]
    G -->|"canonical key; no vector prerequisite"| E["Exact matching"]
    G -->|"PREFERS only"| B["embedding_v2 readiness"]
    E -->|"qualified exact = 0; server gates allow"| F["bounded ANN → validator → final recheck"]
    B -->|"compatible positive evidence only"| F
```

AVOIDS 僅作負向限制，不能作 positive semantic evidence。Embedding pending 不影響 preference save 或 exact；semantic candidate 尚未 ready 就 fail closed。Related-interest 文案只能描述相關，不可宣稱相同／共同偏好。Canonicalization、OpenCC、Concept reuse、embedding source/provenance 都由 backend 負責；圖中的箭頭不是 client migration/activation authority。

## Key Concepts / API mapping

| 操作 | Client → backend contract | Source |
| --- | --- | --- |
| Registration / onboarding | existing account/profile + `/api/chat` 初始化；durable preference由 backend v2 writer 建立 | `lib/pages/register_page.dart`、`lib/pages/profile_setup_page.dart` |
| Full preference display | owner JWT `GET /api/profile/preferences/bootstrap/source`；不以12筆cache當完整集合 | `lib/services/ayue_v3_api_service.dart:L1357-L1370` |
| Add / voice add | `POST /api/profile/memories/add`，保留 PREFERS/AVOIDS direction；不生成身份 | `lib/services/ayue_v3_api_service.dart:L1283-L1316`、`lib/services/app_voice/app_voice_action_executor.dart` |
| Edit / delete | `/api/profile/memories/action`，echo current opaque action reference；delete只 retire owner association | `lib/services/ayue_v3_api_service.dart:L1252-L1281`、`L1318-L1354` |
| Legacy confirmation（仍需要者） | 同一「阿月記住的事」頁：full source → review/edit → preview/source receipt → explicit complete-set consent → commit | `lib/widgets/preference_management_section.dart` |
| Matching | `/api/match/request`；client不能選cohort／繞過qualification或server flags | `lib/services/ayue_v3_api_service.dart` |

## How it works / error boundaries

READY owner 不再出現 `BLOCKED_CONFIRMATION` prompt；EMPTY 沒有migration confirmation，第一次新增就由 backend寫v2。需要confirmation的legacy source必須完整顯示PREFERS與AVOIDS，空AVOIDS也須本人明確review，不能預設勾選或由operator UI代猜。這個future flow不再阻擋已完成migration的internal users。First-use prompt 導向 `AyueMemoryPage` 的同一管理元件，不再另開重複的偏好管理頁。Source依據為 `lib/widgets/preference_lifecycle_prompt.dart`、`lib/widgets/preference_management_section.dart`。

同一文字／polarity restore 也不能讓舊 active action ref復活；current ref成功使用後重新fetch。401要求重新登入；409 `stale_source`／expired receipt重新抓完整source、清除review/consent，不強行submit或retry mutation。Unknown outcome走status/reconciliation；embedding pending不是儲存失敗。Cache 只供立即顯示，fresh authoritative source 返回前不允許 mutation；dialog 開啟期間 reference 改變也不會依文字自動重綁。Source依據為 `lib/services/preference_lifecycle_errors.dart`、`lib/widgets/preference_management_section.dart`。完整 UX 能力對照與測試見 [UI consolidation](PREFERENCE_UI_CONSOLIDATION.md)。

Legacy V1只在必要的唯讀compatibility／historical inspection存在，不能經client add/edit/restore/registration/chat/voice/admin rebuild重建；backend restore會deterministic轉成v2或拒絕，manual rebuild只接受existing authoritative v2。非preference memories／聊天摘要／profile facts不在migration範圍。詳見backend的 `docs/PREFERENCE_SYSTEM_OVERVIEW.md` 及 [已部署 writer hardening](https://github.com/sunnysideup116116-bit/backend/blob/709ffc9da2c6649ae55f27a182a9703d92694245/docs/UNIVERSAL_V2_WRITER_HARDENING.md)。

## Production / validation snapshot（2026-09-28）

| 已接受事實 | 值 | Evidence |
| --- | --- | --- |
| Enabled / eligible | 39 / 39 | canonical backend read-only audit |
| READY / EMPTY / blocked identity | 29 / 10 / 0 | 同次 lifecycle inventory |
| Enabled owners active legacy edges | 0 | owner-scoped active Graph audit |
| Active PREFERS compatible embedding | 64 / 64 | source hash / fingerprint / provenance gate |
| Non-enabled historical legacy edges | 2，explicit out-of-scope、未改動 | 不是全Graph legacy=0 |
| Client differential | base835 PASS/3 FAIL；head855 PASS/相同3 FAIL；branch-only0 | PR #45 final gate |
| Focused lifecycle/voice/TLS | 57/57 PASS | PR #45 final gate |
| Remote CI（pre-merge） | `NOT_RUN_INFRASTRUCTURE`，不是PASS | payments/spending-limit使job未啟動 |

目前snapshot：semantic／related-interest／bootstrap OFF，new embedding_v2 worker ON，historical worker OFF，kill engaged；`enabled_accounts` routing 不等於semantic已開。Production API仍為 `https://service.misproject.us.ci`，Appwrite為 `https://appwrite.misproject.us.ci/v1`；無active localhost/mock override。Android／workflow／version `1.0.0+15`／signing fallback與PR base相同，不重新擴signing scope。Snapshot不是永久固定人口或即時監測。

## Getting started / Cross-references

先由[README](../README.md)進入本頁，再看source/API、page/error handling與`test/preference_lifecycle_test.dart`。Backend repo 的高層演進與matching policy入口為 `docs/PREFERENCE_SYSTEM_OVERVIEW.md`；owner-auth contract對照其 `docs/PREFERENCE_LIFECYCLE_V2.md`。

## Active Development Areas

[NEEDS INVESTIGATION] Merge後既有external build是否產出可發佈APK，需由原打包流程另行驗證；本次未build/sign/package。Semantic activation與未來外部owner rollout也需獨立批准，不由PR merge推論。P1-B未開始。文件採既有source／測試／operator receipts的窄範圍核對，非完整mobile deployment驗證。
