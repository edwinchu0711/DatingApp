# 阿月記住的事：Preference UI consolidation

Client-only UX change; backend Preference V2 / matching / migration / production
flags / signing / version / APK workflow are outside this change.

## Before / after

Before: `AyueMemoryPage` already displayed the authoritative preference source,
but daily add/edit/full review lived behind a second「管理完整偏好」page. That
page displayed the same preferences twice (source lists plus per-item management).

After: `AyueMemoryPage` is the single primary management surface:

```text
阿月記住的事
├─ 你的偏好：喜歡 / 不喜歡 cards + 編輯 / 刪除 + 新增偏好
│  └─ Only when required: full owner review / preview / explicit consent
└─ 你對關係的看法：existing relationship / facet operations
```

The old `PreferenceLifecyclePage` is removed, not retained as a duplicate state
machine. Its mature review/preview/consent/reconciliation behavior is extracted
into `PreferenceManagementSection`. First-use prompt opens the same
`AyueMemoryPage`; settings, private-chat and voice memory navigation keep their
existing entry/constructor contract. Relationship-only routes still show no
preference management and perform no preference fetch.

## Capability audit

| Capability | Previous memory page | Previous lifecycle page | Consolidated surface |
| --- | --- | --- | --- |
| Full authoritative preference source | display projection from source API | full source + receipts | full source in shared session-only repository |
| PREFERS / AVOIDS | icons, raw label | separate lists | explicit label + icon/color; source text preserved |
| Add / explicit polarity | second-page link | supported | direct first-layer add dialog |
| Correct / edit | absent | verified items + opaque ref | direct card menu; current verified reference only |
| Disable / delete | 「不是這樣」without confirmation | owner-only confirmation | direct menu + confirmation; same API |
| Restore | no UI | no UI | no new restore capability or endpoint |
| More than 12 preferences | full source display | full source action keys | complete display/actions, tested beyond 12 |
| 409 stale reference | generic error | source refetch, no replay | refresh preference only; old dialog cannot rebind by text |
| Loading / failure | independent cached sections | standalone fresh load | cached content first, inline progress/error, no whole-page reset |
| Offline / read-only | cached memory display | no cache | cache visible; all preference writes disabled |
| First-use / bootstrap disabled | external page | review / explicit disabled state | same inline section; no automatic migration |
| Source receipt / revision / expiry | not retained in view | verified preview | unchanged source/preview contracts |
| Explicit owner review / edit | external page | full polarity sets, fixed verified items | retained; no inferred empty AVOIDS |
| Consent / commit | external page | five unchecked consents | all retained, cleared on stale/draft changes |
| Unknown commit result | external page | operation ID + status/reconcile | retained; no repeated commit POST |
| Embedding pending | no save UI | saved-not-failed notice | ordinary saved notice, background preparation |
| Relationship / facet edit/delete | supported | absent | unchanged API / expectedVersion / user scope |

User-facing controls do not expose Identity V2, canonical keys, opaque refs,
complete_set or lifecycle terminology. Such terms in this developer document
refer to the retained server contract, not UI labels.

## One state source / one mutation path

- `AyueMemoryPage` owns the overall layout and relationship section.
- `PreferenceManagementSection` owns the single preference state / mutation /
  confirmation path. All daily actions use existing `AyueV3ApiService` methods;
  API endpoint, payload, owner auth and backend interpretation are unchanged.
- `MemoryCacheRepository.loadPreferenceSource` stores the **full** source only
  in memory with the existing 90-second TTL and owner/session/generation scope.
  Concurrent reads coalesce; mutation revisions reject stale in-flight results.
  Old profile cache data is display-only compatibility, not receipt/ref authority.
- A view always performs a background authoritative refresh. Cached data remains
  visible, but mutations wait for a successful fresh response. A failed refresh
  retains display while disabling writes; 401 clears the editable view.
- Successful API mutation events invalidate every old source reference. The
  component serializes its mutations and refetches source once; it does not fetch
  relationship memories. Relationship updates likewise do not refetch preference.
- Dialog results are checked against the currently loaded reference/text/polarity;
  a changed reference is not silently replaced using display text. Backend 409
  triggers a fresh read and owner-visible feedback, never a mutation retry.
- Preview/source receipt, revision, full-set validation, five independent
  consents, pending operation ID and explicit status/reconcile are retained.
  No background confirmation, guessed AVOIDS, key generation or split migration.
- Session change removes old-owner display/receipts; late reads cannot revive
  them. Reconnecting refreshes source before re-enabling writes.

Relationship operations retain their existing backend semantics. The only
additional UI lifetime fix defers relationship text-controller disposal until
the dialog's reverse transition completes, preventing use-after-dispose during
an otherwise normal edit. No relationship endpoint/payload/version rule changes.

## Verification

Exact clean base: `5da04af679f6a816be1eecba334d3b26c42daed7`. Base and head use
the same Flutter 3.44.3 / Dart 3.12.2, offline resolved dependencies and identical
`pubspec.lock`; no production data, APK packaging or external build dispatch.

Focused suites cover first-layer PREFERS/AVOIDS, explicit add polarity, fresh-key
edit/delete, 409 refresh/no replay, same-text dialog reference rotation, full-source
cache/read singleflight and invalidation, offline/401, more-than-12 action access,
first-use navigation, consent/unknown-outcome safety, relationship API/version
isolation, voice preference actions and compact/large-text layout.

### Same-host clean-base differential

Both isolated snapshots run `flutter test --no-pub --concurrency=1 --reporter=json`.
The lockfile SHA-256 is identical:
`70bf2a20fe21681833a67d351634892d21d03d205b612b0d4f2795c11b4c4e2e`.

| Gate | Result |
| --- | --- |
| Clean base full suite | 855 PASS / 3 FAIL |
| Consolidated client full suite | 871 PASS / the same 3 FAIL |
| Branch-only failures | **0**; exact names and messages match after normalizing only snapshot path prefixes |
| Lifecycle / consolidation / cache / API cache hooks / voice / layout focused suites | 57 PASS |
| Static analysis of the nine changed Dart files | No issues |
| Compact large-text and desktop fake-data layout fixtures | PASS; inspected screenshots, not production E2E |
| Android / workflow / version / dependencies | No changes |

Unchanged baseline failures (not repaired by this UX change):

1. `test/app_voice_page_context_test.dart` —
   `actual hub excludes collapsed cards and invalidates old list refs`:
   `Expected: an object with length of <2>`; actual has length `<1>`, containing
   only the draft `match_invitation` surface. Assertion at line 167 is unchanged.
2. `test/ui_consistency_test.dart` —
   `all themes and fixed UI font sizes use three shared levels`:
   `Expected: false`, `Actual: <true>`, `lib/widgets/match_hub_overview.dart`.
3. `test/match_chat_room_assessment_contract_test.dart` —
   `topic room restores and displays its assessment status`:
   `RangeError (end): Invalid value: Not in inclusive range 38563..173843: -1`
   in the unchanged source-contract substring lookup.

GitNexus change analysis is bound to the exact client worktree and reports the
expected management/cache flows (medium aggregate risk). Dart dynamic-call and
global flow-index limits are supplemented by route/import text searches and the
full regression suite; absent graph edges are not treated as unused code.

These are local client widget/API-contract results, not a remote CI PASS,
production mutation/migration test, or APK release claim.
