# PR #45 release hardening gate

PR #45 stays **draft / do not merge**. All work is on
`codex/preference-lifecycle-client`. A push to `main` dispatches the external
APK build, so this gate does not push main, merge, dispatch a workflow, change
workflow triggers, build a release APK, or change production flags/data.
Version remains **1.0.0+15**. No P1-B or matching/semantic policy changes.

## Signing contract

`android/app/build.gradle.kts` always binds release to the dedicated release
signing configuration. `android/release-signing.gradle` rejects a missing or
unreadable `key.properties`, missing/blank `storeFile`, `storePassword`,
`keyAlias`, or `keyPassword`, a missing/unreadable keystore file, or inconsistent
Android DSL binding. It never falls back to debug signing. Debug tasks retain
normal debug signing and do not depend on the release guard.

Release tasks depend on validation and validate again before their actions;
excluding the named guard with `-x` is not a bypass. A dry run executes no build
actions and is not signing evidence. Guard diagnostics contain field names,
not credential values or keystore paths. The packaging owner supplies actual
signing configuration; this validation did not read, create, or commit an
actual password/key/keystore, and did not produce an APK.

Run the offline synthetic contract suite with an existing Gradle 8.14:

```sh
python3 scripts/test_release_signing_contract.py --gradle /path/to/gradle-8.14/bin/gradle
```

**25/25 PASS**: debug without release config, missing release/bundle/aggregate/
transitive config, guard exclusion, each missing/blank field, malformed config,
missing/directory storeFile, debug/incomplete DSL binding, complete metadata,
safe properties diagnostics, and Kotlin-to-Groovy binding. Fixtures apply the
actual guard but use a stand-in Android DSL and a non-keystore placeholder.
This proves configuration enforcement, not a real signed Android artifact.

## Appwrite TLS contract

Endpoint stays `https://appwrite.misproject.us.ci/v1`.
`AppwriteConfig.getClient()` uses `allowDevelopmentSelfSigned`; there is no
unconditional self-signed bypass. Missing configuration is strict TLS.

| Compile-time configuration | Self-signed allowed |
| --- | --- |
| Debug, flag absent | No |
| Debug, flag false | No |
| Debug, explicit `APPWRITE_ALLOW_SELF_SIGNED=true` | Yes |
| Debug, invalid flag value | No |
| Release/product, flag absent | No |
| Release/product, flag true | No |
| Profile, flag true | No |

**7/7 PASS** using the pure Dart `test/support/appwrite_tls_probe.dart` with
compile-time `-D` options. No SDK cookie initialization or network is required.
For deliberate local development only, Flutter accepts
`--dart-define=APPWRITE_ALLOW_SELF_SIGNED=true`; never supply it for a production
validation client. Release/profile ignore the opt-in even if supplied.

## Same-host differential

Clean main: `cb362fc89c3d8ad8e5b2d0ef7771975eec5c053d`.
Lifecycle starting head: `ed6168734b09be709ec5a93ee6149e0f6cb5326d`.
The hardening commit containing this report is the tested head.

Both sides use Flutter **3.44.3** (`e1fd963c6f`), Dart **3.12.2**,
Java **17.0.20.1**, the same physical SDK and all **188** resolved dependency
roots. Offline `pub get --enforce-lockfile` refreshed ignored package metadata
only. `pubspec.lock` is unchanged, SHA-256:
`70bf2a20fe21681833a67d351634892d21d03d205b612b0d4f2795c11b4c4e2e`.

The final paired command on each checkout was:

```sh
flutter test --no-pub --concurrency=1 --reporter=json
```

| Full suite | Passed | Failed | Duration |
| --- | ---: | ---: | ---: |
| Clean main | 835 | 3 | 165.996 s |
| PR branch + hardening | 856 | 3 | 167.917 s |

**Differential PASS; branch-only failures = 0.** Both full-suite processes
correctly exit nonzero: this is not a claim that the full suite is all green.
All three JSON error-event names/messages match exactly. They are the
user-accepted, unchanged baseline, not waived production/security failures:

1. `actual hub excludes collapsed cards and invalidates old list refs`
   (`test/app_voice_page_context_test.dart`): tap at `Offset(385.8, 647.0)` is
   outside the `800 x 600` viewport; the collapsed section stays closed.
   Assertion: `Expected: an object with length of <2>`; actual length `<1>`.
   Error event: `Test failed. See exception logs above.` followed by this exact
   test description.
2. `all themes and fixed UI font sizes use three shared levels`:
   `Expected: false` / `Actual: <true>` / `lib/widgets/match_hub_overview.dart`.
   Existing literal font-size source check, unrelated to lifecycle/signing/TLS.
3. `topic room restores and displays its assessment status`:
   `RangeError (end): Invalid value: Not in inclusive range 38563..173843: -1`.
   Existing source-shape check cannot find its old method delimiter.

Initial exploratory runs are not used for this gate: ignored head package
metadata still pointed at a second Flutter checkout. One such run also
reported a late SDK `path_provider` MissingPluginException in
`preference removal requires confirmation and unique current owner memory`.
After resolving every dependency to the identical SDK/cache, that test passes
in isolation on both sides and no extra error occurs in either final full run.
This is not counted as a proved baseline failure or silently suppressed by a
product change. No scheduling, SDK initialization, or baseline test was patched.

Focused regression (same SDK, `--no-pub --concurrency=1`): clean-main common
voice tests **38/38 PASS**; head common voice + lifecycle + release-security
tests **59/59 PASS**. Files: `app_voice_action_executor_test.dart`,
`voice_preference_action_test.dart`, plus head-only `preference_lifecycle_test.dart`
and `release_security_contract_test.dart`. Changed Dart files/probe static
analysis: **No issues found**.

Remote CI: **NOT_RUN_INFRASTRUCTURE**, not PASS. GitHub's account/spending-limit
block prevented runner steps from executing. Local evidence does not turn an
unexecuted remote check green. No billing setting or workflow was changed.

## Prepared A–F production E2E (not executed)

Use a local test client from this PR branch, strict TLS defaults, and the
unchanged production API configuration. Do not build a formal release APK.
Opening the controlled window and changing production flags are outside this
hardening turn and require the next authorization.

Before a future window, verify the running backend commit, four health checks,
Graph/Mongo integrity, duplicate profiles, index/fingerprints and current
vector baseline. Identify disposable owners and an explicitly authorized
legacy owner; record exact artifact ownership before any write. An operator
must not infer the owner's complete set, empty AVOIDS, or consent.

| Case | Client action and required evidence |
| --- | --- |
| A | Disposable registration/profile/Graph identity → first preference → v2 only, no new legacy identity → queue → compatible embedding_v2 → candidate-ready |
| B | Authorized legacy owner logs in → complete PREFERS/AVOIDS preview → explicit UI confirmation → complete-set bootstrap → legacy association retirement → v2/embedding readiness |
| C | EMPTY owner skips migration UI → first normal v2 preference → embedding readiness |
| D | Edit echoes the opaque current action reference → old owner association retired → correct new identity/readiness; stale ref gives conflict and refetch, never blind retry |
| E | Delete retires only that owner's association; another owner's shared Concept/evidence remains intact |
| F | Exact bypass; related truthful evidence; unrelated normal no-match; partial validator ERROR excluded from evidence; zero false-shared-preference/account leakage |

Only the new embedding worker may be enabled in that future approved window;
historical/legacy workers stay OFF. Any E2E safety failure requires semantic
OFF, worker OFF, bootstrap OFF where needed, kill engaged, and STOP without
mutation retries or automatic production repair. Cleanup must target only
exact disposable artifacts, preserving real messages/read state/threads.

After A–F, recheck integrity, duplicate profiles, queue, embedding validity,
fingerprints and new legacy writes. Install/upgrade/session/signing regression
and the final version decision remain separate release gates. This report is
**not `APK_READY = YES`** and authorizes no signed APK publication.
