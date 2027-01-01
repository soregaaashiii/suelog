# 公開画面のDB往復削減（2026-12-31）

インフラ構成・計測・表示項目・検索条件・順位の優先条件は変更しません。

- `PublicPhotoPreloader` が店舗と承認済みレビューの4種類の写真を同時取得します。添付は1クエリ、必要なblobも1クエリで読み込みます。空のコレクション・同じ店舗の別インスタンスもロードし、後続のカード描画で再検索しません。画像データの保存や削除はせず、リクエストをまたぐキャッシュも追加しません。
- 本番の一覧順位決定では、まず小さい順位用の値だけを読み、順位の境界（同点もすべて保持）を決めてから必要な営業時間を取得します。「営業中のみ」は全候補の現在の営業時間で判定します。候補が多い場合は巨大なID列を避けて元の検索範囲を使います。
- 店舗詳細のindex判定は取得済みの公開・保留状態と既存の禁煙確認メソッドを再利用します。通報対応の過去データは従来どおり最新の解決済み通報で判定します。
- 記事末尾の人気店舗も既存の共通クリック集計を利用し、記事閲覧時の履歴全体集計を避けます。現時点の承認状態と確認日を再確認します。

固定fixtureでGooglebotとして同じ公開画面をリクエストしたSQL採取では、ホームは6→4クエリ、店舗詳細は14→10クエリになりました。これはローカルのSQL件数比較であり、本番の処理時間の削減率を表すものではありません。

検証は写真のID・順序・blob・空状態・重複オーナー・追加直後の反映、全並び順の2ページ目、営業中絞り込み、営業時間の即時変更、公開/保留/禁煙判定、記事の人気順と非公開化を対象とします。本番は少数の通常GETとRenderメトリクス・更新ログで確認し、ASPリンクにはアクセスしません。

## 深いページの順位窓

本番ログで都道府県一覧の122〜475ページ目に約5〜11秒かかる例を確認しました。おすすめ順では、要求ページより前に完全に収まる順位グループの件数だけをオフセットへ反映し、そのグループの営業時間判定と最終並べ替えを省略します。ページ境界にかかるグループは同点を含めてすべて残します。全件同点なら全件を残すため、表示結果のために必要な判定を打ち切りません。他の並び順・営業中絞り込みの判定方法・総件数・URL・ページ数は維持します。

15,001店舗の異なる順位グループで475ページ目を選ぶ単体テストでは、営業時間が必要な候補を14,250件から30件へ減らせます。これは合成データでの処理件数であり、本番の全ページが同じ削減率になることを示しません。1,201店舗の混合したアクセス点・レビュー・確認日・営業状態について、全件ソートと各並び順の複数ページを比較します。

## 集中アクセス時の追加読込削減（2026-12-31）

- 小さな順位候補（表示件数の2倍まで）は、現在の営業時間とカード表示用レコードを一度に取得して同じリクエスト内で再利用します。大きな同点グループでは従来の軽い列だけの取得を維持します。写真・承認・喫煙条件・営業時間をリクエスト間でキャッシュしません。
- 店舗詳細の周辺・同ジャンル・人気リストは、それぞれ従来の条件と順序で順位を決めた後、対象IDをまとめて1回で取得します。リスト別の距離制限・距離・方角・クリック件数の別名は維持します。SQL結果のモデル化は通常のActiveRecord同様、enumとserializeの型を優先します。
- `idx_shops_public_rank_cover` は公開状態・IDに、保留理由・確認日・作成日を含める小さな索引です。改修前の本番EXPLAINでは、広いエリアの順位読込が店舗本体へのIndex Scanでした。必要な列を索引だけで読めるようにし、並行リクエストによるI/O競合を減らします。本番PostgreSQLはCONCURRENTLYで作成し、既存索引と店舗データを維持します。中断した同名の無効索引だけは再作成できるようにします。SQLiteでは同じ列の複合索引を使います。

追加検証：従来の周辺・同ジャンル・人気候補とのID・順位・距離・方角・表示HTML比較を、座標なし・距離境界・候補なしを含む経路に拡張しています。固定fixtureのSQL採取は前回版のホーム4→3クエリ、店舗詳細10→9クエリです。店舗詳細の3リストが非空の場合、詳細取得の3クエリを1クエリへまとめられます。これらはローカルのSQL件数であり、本番応答時間の削減率を意味しません。

本番の追加EXPLAINで、公開条件の重複したORが索引利用を妨げる経路も確認しました。既に承認済み店舗だけに限定されている地理条件では同じ公開条件を重ねません。条件未指定のおすすめ順は、互いに重ならない承認済み店舗と禁煙確認済み店舗をUNION ALLで読みます。最新通報による公開判定は既存スコープを再利用し、他の並び順・絞り込みは従来のSQLを維持します。公開状態と最新通報の即時変更、地理条件のSQLを追加検証しています。

## Refresh-time request waits (2026-12-31)

DNS/TCP/TLS measurements were about 0.1 seconds. The earlier 14.67-second response took 1.16 seconds inside Rails; missing connection-phase and proxy-arrival measurements prevent attribution of the remaining time to one component.

`Server-Timing: app;dur=...` measures outer Rack time until response headers, excluding DNS/TLS and streaming delivery. Slow `[RequestWait]` logs record request ID, timing and Puma queue statistics, with optional unverified proxy timestamps. Missing, malformed, future or over-120-second timestamps remain unknown. No user IP, cookie, URL, parameters, DB query, external API or extra diagnostic thread is added.

Snapshot publication formerly cleared memory, leaving the first visitor to decompress, deserialize and freeze the complete snapshot under a shared lock. The refresher now prepares the immutable generation before atomically replacing the file and memory pointer. Readers continue using the previous complete generation during preparation and keep their pinned generation throughout a request. Failed replacement retains prior memory and disk data. Refresh intervals, contents, visibility checks, boot loading and external file-change detection remain unchanged. This reduces request-thread occupation that can contribute to queueing; it does not guarantee elimination of network delays.

Tests cover no decompression on the first read after publication, concurrent readers during blocked preparation, failed rename recovery, existing public/SEO pages and admin diagnostics. 49 tests / 442 assertions passed before deployment.

The new production diagnostics observed simultaneous full Puma thread utilization and a backlog of 2-5 requests; optional proxy timestamps indicated about 1.0-1.24 seconds of admission wait in that window. Concurrent shop/geographic requests spent most controller time waiting on DB work. This corroborates request-capacity contention, without establishing the cause of the historical 14.67-second sample.

Strict listing reads now retrieve the database's original timestamp text, preserving its timezone/format, and memoize the exact legacy numeric suffix only when ranking needs it. Recommended-order boundary selection does not use this suffix, so non-boundary candidates avoid the substring, three replacements and integer cast formerly executed for every candidate in PostgreSQL. Other modes still evaluate every required suffix; their ordering remains unchanged. Date nulls, fractional seconds and date boundaries match the old SQL expression. 58 tests / 731 assertions passed, including all sorts, pages, current hours and visibility.

## Choice endpoint contention (2026-12-31)

Production wait logs identified /area_choices and /genre_choices occupying request slots for 6.3-7.9 seconds, mostly ActiveRecord time. Other responses taking only 30-100 ms waited several seconds behind them. This is a separate hot path from the page ranking queries addressed previously.

ChoiceResponseCache keeps a bounded 8 MiB process-local front cache and 64 fixed lock stripes around identical misses. It retains the existing shared cache entry and its absolute expiry, never extending the response freshness window or browser max-age. Explicit in-process Rails.cache.clear and backend changes invalidate local data; NullStore remains uncached. Expensive failures are not cached. No additional worker, external service or SQL runs on a front-cache hit.

Area and genre counts use a narrow UNION ALL of the two disjoint existing public visibility scopes. The latest resolved report and distinct-shop rules remain unchanged. Area popular/search counts aggregate only area/shop IDs before joining area names and context, retaining exact-match priority, count ordering, canonical nodes and limits. Production EXPLAIN changed from a Bitmap Heap Scan on public shops and 242-byte aggregation rows to Index Only Scan for approved shops and 16-byte aggregation rows. Estimated planner cost for popular areas fell from about 45024 to 9109; these are planner units, not measured milliseconds or a claimed latency reduction.

Validation: 51 relevant tests / 492 assertions passed; an additional deterministic contention assertion passed in the 3-test cache suite (12 assertions). Coverage includes simultaneous misses, no shared-backend access on warm hits, absolute expiry, explicit clear, backend replacement, failures, overlapping memberships, latest report changes, public visibility, searches, breadcrumbs, registration options, existing home and SEO routes.

Two existing tests also failed with original unmodified production files: GenreSearchTest old_query_and_SEO_route (an empty izakaya fixture expecting 200) and SharedGenreOptionsTest all_public_selectors (expects the superseded select markup). Their baseline failures were reproduced separately and are not changed or represented as passing. The relevant suite excludes that old SEO fixture case; selector behavior is covered by the current area/genre integration tests.

## Bounded snapshot cursor reads (2026-12-31)

The choice fix reduced its hot path to 0 SQL / about 3-4 ms in production and retained byte-equivalent JSON payloads for area/genre roots and children. Cold recomputation was about 2.2-4.0 seconds in the observed window. A further 10.6-second shop response was observed during periodic snapshot generation; it was not omitted from the investigation.

The snapshot source still used the broad public OR predicate to discover each batch's IDs, reading heap rows before fetching the same bounded payload. Its cursor now reads the two existing disjoint public scopes through separately ordered, limited subqueries and merges their global first 500 IDs. Per-branch limits preserve the exact global first 500 because neither branch can contribute more than 500 to that result. Both cursor filtering and ordering apply before branch limits. The payload query remains the original live-visibility filter restricted to those IDs, preserving row contents and visibility rechecks. No snapshot content, batch size, refresh interval, timeout or schema changes.

Production EXPLAIN at cursor 5000 changed from a primary-key Index Scan with public-state filtering (estimated limit cost 1396) to Merge Append over a bounded Index Only Scan using idx_shops_public_rank_cover and the small held set (estimated limit cost 84). An unbounded union was explicitly rejected because it sorted all remaining IDs. Costs are planner units, not latency estimates.

Validation: 55 tests / 550 assertions passed, including 1103 mixed public states, resolved-report changes, duplicate-free cursor boundaries, exact legacy payload/order for 601 records, cache concurrency/expiry/clear, choice semantics, home/geographic pages and snapshot publication. The initial choice deployment encountered an existing click-count statement timeout and retained the old version; one bounded redeploy succeeded without relaxing limits.

## Memory pressure, private connection and detail lookup support (2026-12-31)

Verification observed a PostgreSQL backend killed by signal 9 at 20:13:45 UTC, followed by recovery and transient HTTP 500 responses. DB memory reached approximately 263 MB on Basic-256mb. The killed backend happened to be reading affiliate-ad placement data; that does not establish that the small ad query caused the pressure. The incident is not reported as stable operation. Both the small DB and the unchanged web-service plan are retained.

The official dashboard's internal hostname was verified for the same Oregon database. DATABASE_INTERNAL_HOST overrides only the URL host, preserving database, port, percent-encoded credentials and TLS/query options. Existing DATABASE_URL is never exposed or replaced. The added non-secret host variable is saved through Render without an extra deployment. Production boot logs verify only hostname and non-secret session settings. Unsetting the host override retains the original URL.

All existing production roles retain pool capacities, but use 1 MB work_mem, 4 MB maintenance_work_mem, JIT off and no parallel gather worker. Idle connections expire after 60 seconds and aged connections retire safely when available after 180 seconds, with Rails' existing jitter. Active transactions are not terminated. These settings reduce per-query and retained session memory; large sorts may spill to temporary files and recycled connections may require reconnection, so production latency and errors must be observed rather than assumed improved.

Add concurrent indexes for approved public coordinate bounds and weekday/open/close/shop hour lookups. Coordinate keys contain no unrestricted genre text, so valid long custom genres cannot break index inserts. SQL filters, distance calculations, ordering and hour rules are unchanged. A covering weekday-range lookup avoids repeatedly scanning the full business-hour window table. Index construction uses the bounded maintenance memory settings and preserves existing indexes and data; canceled invalid indexes with these exact new names can be retried.

Validation: 59 tests / 930 assertions passed. Coverage includes exact recommendation IDs, order, distance, bearing, rendered cards, missing coordinates, boundary radii, all home sorting modes, current visibility, snapshot refresh, query index eligibility, credential/TLS preservation and production configuration for all roles. Live verification must include effective settings, actual plans, recovery absence and a full refresh cycle after deployment.

## Bound signal refresh by actual events (2026-12-31)

The memory/private-network build reached the unchanged five-second statement limit in the existing per-public-shop click aggregate. Rather than repeatedly retrying or relaxing the limit, scan actual click-event windows (at most 10000 rows, primary-key ordered) and aggregate each window, accumulating exact shop counts. Capture the maximum ID once so arrivals after that point belong to the next snapshot. Large gaps in event IDs do not create empty range queries. Only current public IDs remain in the returned counts; no synthetic zero entries or scoring weights change.

For the present small event history this replaces about 36 per-shop click queries with a maximum-ID read and one event-window aggregate. When there are no approved reviews, one existence check replaces the repeated empty review aggregates. Nonempty review statistics retain their original SQL and floating-point conversion. All statements remain bounded; the read-only transaction, five-second timeout, refresh interval, scheduler and snapshot format remain unchanged.

Validation: 57 tests / 879 assertions passed, including sparse event IDs, repeated shops across window boundaries, exclusion of nonpublic shops, captured-ceiling behavior, empty history, existing review scores, snapshot generation, recommendations, current home conditions, cache behavior and database configuration.

## Keep SEO worklist SQL independent of generated page count

Production validation found `SeoPageTask Pluck` taking 13.43 seconds with an empty task table: the full generated URL inventory was expanded into a SQL IN list before pagination. During the same busy window, public requests queued for 16–20 seconds. The administrative query contributes avoidable planning/allocation work even when no task exists; it is not proof of the sole cause of all queuing or database restarts.

`SeoPageWorklist` now reads actual stored tasks and revisions by primary-key cursor, at most 500 records per SQL query. A finite ID ceiling bounds concurrent inserts; desired paths are matched locally with a Set. There is no new cache: status, comparison eligibility, latest revision by ID, date-range counts and pending defaults remain unchanged. This avoids SQL size scaling with the generated page inventory; it can scan more stored tasks than a highly selective small inventory, but batches remain bounded. The regression test uses 20,000 candidate paths and 1,003 stored tasks, verifies unchanged order/status and immediate edits, and rejects oversized SQL.

Validation: worklist and SEO management controller suites: 15 tests, 174 assertions, no failures/errors. Earlier production changes: choice front cache/catalog queries, bounded snapshot cursors/event aggregation, private DB hostname, memory/session recycling, and concurrent geographic/hour indexes. Database restarts occurred during investigation (20:13:45 and 20:40:10 UTC); do not describe the whole session as error-free. Verification must separately report the final post-deploy window and any remaining long queue waits.

## Foreground-aware periodic SQL scheduling (2026-12-31)

The preceding production verification still recorded a 20.74-second public request during a 77.27-second periodic refresh. Refresh serialization alone prevents duplicate jobs, but it does not yield DB capacity between the job's SQL statements.

`SeoRefreshBudget` scopes a SQL notification subscriber to the periodic refresh thread only. Cached/schema/transaction/error notifications are excluded. When foreground Puma threads are active it pauses after each statement for at most the smaller of that statement's elapsed time and 0.5 seconds. If all foreground slots are busy or requests are queued, it polls for available capacity, with at most two seconds total waiting per statement. Continuous traffic cannot prevent the next batch forever. Idle servers add no pauses, and requests do not acquire a budget lock or sleep. The subscriber and thread state are removed on failure.

The 5-minute due rule, SQL, read-only transaction, statement timeout, singleton locks, data, refresh retry behavior and atomic publication remain unchanged. The tradeoff is a possibly later refresh completion during sustained traffic; readers retain the preceding complete generation while the same work completes. There is no skipped data or canceled refresh. Deployment builds remain unpaced because they do not have foreground Puma state; this change targets the periodic runtime refresh. No extra service, resource tier, DB query or schema change is introduced.

One summary log per attempted refresh records SQL count/time, longest SQL, deliberate pause time and observed peak backlog, without SQL text, user identifiers or parameters. Validation: 52 tests / 378 assertions passed, including comparison of all 15 generated sections under a simulated continuous queue, request-thread isolation, bounded waits, recovery when capacity returns, idle behavior, failure cleanup, publication, existing home/detail responses and bounded event counts. Production verification must cover a completed periodic cycle, not just post-deploy warm requests.

## Reduce foreground smoking-facet work while retaining live checks

A broad paper-smoking page still took 7.59 seconds outside refresh. `GeographicFacets#scope` previously transferred every candidate's smoking columns/JSON, classified all shops in Ruby and inserted all matching IDs into later SQL. This repeated work and the large SQL input competed with periodic aggregation.

For SQL NULL, JSON null and empty-object schedules, the classifier depends solely on the primary enum fields and verification flag. These exact four predicates now remain in SQL. Nonempty/legacy/advanced schedules continue through the original `smoking_keys` classifier; only their matching IDs are added. Secondary legacy fields remain ignored when schedules are empty. Current approval, area, genre, verification and smoking changes—including updates without timestamp changes—are rechecked rather than inferred from the snapshot.

There is no new cache, SQL JSON interpretation of advanced rules, schema change or geographic data modification. In the worst case of all nonempty schedules the existing full classifier is still required. Validation: 42 tests / 351 assertions pass, including a 144-combination enum/verification/schedule matrix against the original classifier for all four facets and compound genre facets, immediate changes after statistics caching, advanced secondary restrictions, existing page metadata and listing/detail behavior.

## Reuse verified unchanged derived output and stream publication (2027-01-01)

Public SQL category diagnostics confirmed that multi-second requests overlap both scalar reads and GC pressure during periodic work. The runtime was reconstructing the complete catalog and sitemap strings each cycle even when all structural source data stayed unchanged.

Every refresh still reads current source rows, memberships, area/genre definitions, geographic decisions, article references and listing signals. A bounded per-row JSON/SHA-256 fingerprint covers the full shared public-row projection without building another whole-source string. After freshly validating the source fingerprint and both current masters, unchanged geography statistics can be reused. Only when the fingerprint and all ten verified structural dependencies match the preceding generation does the same-process refresh also reuse `catalog_rows`, `sitemap_index`, `sitemap_pages` and `sitemap_facets`. Access/review/click signals always refresh. Missing metadata, a changed input or an incomplete dependency set rebuilds. Required deployment builds never reuse prior output. The five-minute check, dirty markers, SQL timeout, locking, current visibility checks and snapshot version/read format remain unchanged.

Publication sends Marshal data directly to the gzip writer. It retains the same bytes and atomic replacement, but removes the full-size temporary serialized string. Deep freeze skips only the preceding generation's already deep-frozen section roots; a merely frozen new container is still traversed to freeze its mutable children. A new generation still gets new verification/publication timestamps.

Validation: 74 tests / 1,045 assertions pass, including dependency-by-dependency invalidation, edits without updated_at changes, fresh access scores, equality of all 15 sections to a full rebuild, byte-identical streamed serialization, immutable/atomic publication, unchanged listing/recommendation IDs/order/cards and safe diagnostic isolation. A synthetic 200,000-row serialization benchmark measured peak RSS 193,150,976 bytes with the former string copy and 155,762,688 bytes streaming, with identical 1,369,693-byte compressed output. Encoding took 0.174 vs 0.196 seconds locally; this is not a production memory or latency guarantee.

Production verification must confirm actual reuse in the completed periodic log and monitor the full cycle, including errors and remaining outliers. Structural source SQL remains necessary; this change targets redundant Ruby allocation, traversal and serialization work rather than skipping freshness checks.


## Shared picker components and single-pass browse counts (2027-01-01, local)

Follow-up on remaining genre/area loading: the full-response cache already coalesces identical URLs, but different breadcrumb trails, aliases, registration/search requests and recent selections can still repeat the same membership aggregation. Parent browsing also counted the current node and children in separate SQL queries.

Area and genre browsing now obtain the current node and all immediate child counts in one grouped query (2 aggregations -> 1 for a cold non-root browse). Identical count sets and area popular results are shared across response keys using the existing bounded 8 MiB process cache. Separate fixed lock stripes coalesce component misses without recursively taking response locks. No nationwide catalog is loaded. Distinct shops, public visibility, canonical areas, exact search ranking, registration's empty options and alternate breadcrumb routes retain their meaning.

A response inherits the earliest expiry of every reused component, including shared-backend and browser expiry. A component made at t=0 and reused by a new response at t=20 is expired at t=30, not t=50. Cache backend replacement, clear, errors and NullStore behavior are covered. The 30-second refresh window is preserved; no additional cache DB calls on a component hit, no cache capacity increase or migration.

Client-side selected-name restoration and recent choices use the existing bounded request cache and shared in-flight promises, matching browsing/search instead of sending independent duplicate fetches. No selection/submission/navigation behavior changes.

Validation: 67 service/integration tests, 529 assertions, plus 15 headless Chrome tests, 185 assertions (82 / 714 total), all passing without skips. Includes one grouped browse query, no repeated aggregation for alternate trails/searches, expiry inheritance, public/registration root sharing, root/search/recent choices, visibility updates, registration, map search controls, desktop, 390px mobile and back/navigation. JS module syntax and Ruby 3.4.11 syntax checks pass; git diff --check passes. The pre-existing empty izakaya fixture and superseded select-markup test documented above were corrected to include an actual matching shop and validate the existing picker fields. They no longer prevent the relevant whole-file suites from running.

Evidence: `outputs/search-picker-performance-2027-01-01/`. Local query reductions are not production response-time measurements. No production deployment, DB migration, service upgrade or external API traffic performed. The implementation branch was based on the pending SEO follow-up. The release branch cherry-picks only this picker change onto the live aaa971d0 commit; the separate unreleased SEO follow-up is excluded. The user has authorized this selective picker deployment.
