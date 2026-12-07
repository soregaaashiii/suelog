# EC自動最適化広告：Yahoo!ショッピング拡張

作成：2026-12-07。コード・モック検証を実装。本番への反映、API権限の実確認、配信開始、稼働確認は未実施。設定確認前には有効化しない。

## 使い方

1. 既存の管理画面「広告一覧」→「新規作成」。広告タイプを「Yahoo!ショッピング・自動最適化広告」にする。楽天のキーは不要。
2. キー、掲載場所（記事ショートコード／コンテンツ下部）、対象ページ、端末、優先順位、表示頻度を指定する。
3. 表示商品数（1～3）、更新間隔（1～6時間、既定6）、価格範囲、除外語、除外商品を指定する。「表示する」は実運用確認までオフにする。
4. 「商品検索条件・評価基準・配信割合」のJSONで検索語・カテゴリー・関連ページ語を指定する。上の通常入力欄と重なる設定は通常入力欄が優先される。
5. 保存後の編集画面で「商品取得・評価を実行」。履歴の取得結果・期限・在庫・正規リンクを確認する。API未設定でも確認済み商品の手動登録と成果CSVを利用できる。
6. 配信マスターとスケジューラを設定し、非公開／限定した掲載場所で確認後に有効化する。記事の任意位置は既存の `[ad key=登録キー]` を使う。
7. 個別商品の「採用を固定」は候補枠への採用を維持し、自動停止を避ける。在庫・期限・除外条件は優先する。毎回の表示を保証する設定ではない。「停止」「自動管理」も利用可能。
8. EC横断タイプは利用サイトを選ぶ。片方が未設定・障害でも、もう片方の有効商品を利用する。

検索例（searchesの内容を置換。他の評価設定を残す）：

```json
"searches": [
  {"keyword":"携帯灰皿","category":"携帯灰皿","contexts":["居酒屋","喫煙所"]},
  {"keyword":"コーヒー用品","category":"コーヒー用品","contexts":["カフェ","喫茶店"]},
  {"keyword":"衣類 消臭","category":"消臭用品","contexts":["焼肉","居酒屋"]}
]
```

`yahoo_category_id` は任意の公式カテゴリーID。`category` はサイト内集計・関連性用のラベルであり、公式IDとは別。検索は最大10条件。探索割合は `new_share`、既存の上位／収集中は `winner_share` / `collecting_share`。合計100、新規枠5%以上。初期は既存設定60/20/20を維持。80/0/20にも変更可能。

## 管理者が用意するもの

|環境変数|用途・取得元|必須範囲|
|---|---|---|
|YAHOO_SHOPPING_APP_ID|[Yahoo!アプリケーション管理](https://e.developer.yahoo.co.jp/dashboard/)で発行するClient ID|Yahoo商品取得|
|VALUECOMMERCE_SID|Yahoo!ショッピングと提携したサイトの自由テキスト広告タグのsid|Yahoo正規リンク|
|VALUECOMMERCE_PID|同じ広告タグのpid（広告スペースID）|Yahoo正規リンク|
|VALUECOMMERCE_REPORT_CLIENT_KEY|ASP管理画面「設定→レポートAPI認証キーの取得」（資料によってはツール→レポートAPI）|成果APIを使う場合|
|VALUECOMMERCE_REPORT_CLIENT_SECRET|同上。キーと秘密値は必ず同じサイトのもの|成果APIを使う場合|
|VALUECOMMERCE_REPORT_MERCHANT_ID|承認済みYahoo!ショッピングの広告主OID。pidとは別|成果APIを使う場合|
|PRODUCT_ADS_ENABLED|trueで商品広告の配信マスターを有効化|配信・定期更新|
|PRODUCT_ADS_SCHEDULER_ENABLED|trueで既存Puma内の定期処理を有効化|既存サーバーで自動更新する場合|

キーをチャット、Git、JSON設定、ログへ貼らない。RenderのEnvironmentへ設定する。

YahooのClient IDを発行し商品検索APIの利用権限を確認する。出店者用の注文管理APIは今回不要。バリューコマース（公式資料の現名称NAINS AFFILIATE）にサイト登録・審査を行い、Yahoo!ショッピングと提携し、自由テキスト広告を作成する。そのタグからsid/pidを取得する。成果APIは認証キーの発行と対象サイト／広告主OIDの確認が別途必要。

既存楽天の変数は維持：LINKSHARE_API_TOKEN、LINKSHARE_MERCHANT_ID。任意の在庫補完はRAKUTEN_APPLICATION_ID、RAKUTEN_ACCESS_KEY、RAKUTEN_API_ORIGIN。SignatureはLINKSHARE_SIGNATURE_ENABLED、レポートはLINKSHARE_REPORT_URLとLINKSHARE_REPORT_COLUMN_MAP。Yahoo単独ではいずれも不要。

有料サービス・LLM・生成AI・追加サーバーは導入しない。既存サーバーとDBを使うため既存のホスティング料金は継続する。APIの利用枠・商用許諾・個別契約条件は各アカウントで確認する。追加課金契約は実行していない。

## 公式仕様の確認結果と制約

- [商品検索v3](https://developer.yahoo.co.jp/webapi/shopping/v3/itemsearch.html)：商品名・説明・画像・価格・在庫・レビュー・affiliateRate等を取得。affiliate_type=vcと公式手順のaffiliate_idを指定。API返却の正規URLを保存し、独自の追跡パラメータは追加しない。
- [アフィリエイト利用手順](https://developer.yahoo.co.jp/webapi/shopping/affiliate.html)：承認済み自由テキスト広告のsid/pidとvc_urlを使用する。API応答のホスト・パス・sid/pid・遷移先を検証。ASPリンクにアクセスして有効性確認する処理はない。
- [商品コード検索](https://developer.yahoo.co.jp/webapi/shopping/shopping/v1/itemlookup.html)：既存商品を正確なコードで更新。Availabilityの文書化されたinstock/outofstockのみ採用。検索に出ないことだけで販売終了と断定せず、有効期限で停止する。
- [カテゴリランキングAPI](https://developer.yahoo.co.jp/webapi/shopping/shopping/v1/categoryranking.html)は提供終了。人気順位はnullのまま。おすすめ順・レビュー件数順の商品検索を候補発見に使い、公式人気順位とは呼ばない。
- [成果レポートv3](https://pub-docs.valuecommerce.ne.jp/docs/as-78-order-report-api/)は注文単位の報酬・状態を取得可能。[認証API](https://pub-docs.valuecommerce.ne.jp/docs/as-77-token-api/)のトークンを使用。注文日・承認処理日を重複取得し、同じ注文IDを更新する。古いupdDateで状態を巻き戻さない。P=保留、A/I=確定、C=否認。CSVではcancelledも区別する。APIに独立したキャンセル状態はないため勝手に推定しない。
- Yahooのvcptnはポイント用パラメータであり、一般の掲載サイトが自由にクリックIDを付けてよいと確認できていない。付与しない。注文詳細の商品IDが当サイトのコードと同じ体系か、対象契約で公開されるかも未実確認。自動成果取得は実測のECサイト単位・未紐付けとして保存し、商品やページへ推測配分しない。公式レポートと照合済みの商品コードがある場合は共通CSVからproduct_onlyの成果として取り込める。ページへの推測配分は行わない。
- 商品別収益の観測精度が異なるEC同士は、十分な共通の成果証拠がそろうまではCTRで比較する。未取得の売上を0円の実績として比較しない。CSV等で商品別の実測が得られれば共通評価が利用する。商品／ページに帰属できない報酬は管理画面の未紐付け欄へ分離する。
- 報酬率はAPI掲載値で、契約による調整を含む実際の支払を保証しない。報酬見込みを確定報酬として記録しない。
- [クレジット表示](https://developer.yahoo.co.jp/attribution/)とPR表記を掲載。クレジットは広告クリック計測の対象にしない。利用ガイドライン・ショッピングAPI約款・ASP個別契約の確認が本番開始条件。

## 共通化・評価・計測

既存のAffiliateAd / AdProduct / AdCandidate / AdExposure / AdDailyMetric / AdConversion / AdOptimizationRunを再利用。Providers境界の外側で配信・評価・クリック除外を共通化。楽天カタログは既存Catalog、YahooはYahooCatalog、成果はValueCommerceReportへ分離する。

サイト全体→ページ種別→カテゴリー→個別ページの平滑化を維持し、サイト全体の同一商品の実績を広告をまたいで参照する。記事にカテゴリー項目が存在しない現状では未分類を使い、本文・タイトルで関連性を判断する。検索語にcontextsを設定すれば関連ページ語を変更できる。

初期CTR80/CVR10/RPM10。最低表示・視認数、ベイズ平滑化、信頼区間を使用。成果数の信頼が増えるほど収益比率を連続的に増やす。新商品枠、未学習のECの探索枠、手動採用を保持。欠損成果だけを理由に即停止しない。在庫不明・期限切れ・除外商品は配信しない。

既存のaffiliate_click、BOT／管理者／重複／先読み判定を引き継ぐ。GA4には商品ID・広告ID・ページ・位置に加えec_siteとaspを送る。商品リンクの公開hrefは共通の内部クリック入口に統一し、単なるHTML取得や広告画像表示でASPを呼ばない。複数商品の表示／視認はそれぞれ別の署名トークンで記録する。

管理画面は期間7/30/90日・評価／更新／名前順、商品・ECサイト・ページ階層・端末・位置別指標、EPC/RPM、除外クリック、実行履歴、商品採用理由と基準配信割合の履歴を表示。割合はページの文脈で変動するため基準値と明示する。

## 定期処理と本番導入

既存環境はActiveJob async・Puma単一プロセス。常駐Solid Queueがないため、Pumaのafter_bootedで起動する専用タイマーを用意。毎分期限を点検し、各広告の設定間隔（既定6時間）に達した広告だけを実行する。起動条件はPRODUCT_ADS_SCHEDULER_ENABLED=true。DBリースで複数プロセス・rakeとの重複を防ぎ、途中停止時は期限後に回復する。Puma停止・スリープ中には実行できず、再起動後に追いつく。

Solid Queueを将来使う場合はconfig/recurring.ymlのScheduledProductAdMaintenanceJobでも同じ処理を呼べる。通常は片方だけを有効にする。手動の一括更新は `bundle exec rake product_ads:maintain`。商品表示中のHTTPリクエストから外部APIを呼ばない。公式APIのみ固定ホストのHTTPSで取得し、30分キャッシュ・呼出し間隔・制限時の指数バックオフを継承する。API失敗時も商品や履歴を消去しない。

1. テストを確認し、変更をレビューする。
2. 配信マスター／スケジューラは無効のままデプロイし、`rails db:migrate`で追加スキーマを反映する。
3. API・ASPの提携／権限と環境変数を確認する。秘密値はRenderへ設定する。
4. 非表示のYahoo広告を作り、手動の商品取得でAPI接続・正規URL・在庫・画像を確認する。リンク先への検証クリックは不要。
5. 確認済み商品の限定配信で表示・視認を確認する。実際のASPへの不要なクリックは発生させない。
6. 両フラグと必要な広告を有効化。最初の定期実行後、履歴のfinished_at・reports・provider別結果・weightsを確認する。これが確認できるまでは「本番自動運転済み」と扱わない。

DB変更は追加のみ：ad_products.description / popularity_rank、ad_conversions.source_updated_at、スケジューラ用ad_maintenance_leases（キーの一意インデックス）。商品IDと成果IDの既存の複合一意インデックスは維持。既存データを書き換える移行はない。

## 検証・未確認

モックでYahoo単独取得、公式URL拒否条件、既存商品の正確な在庫更新、API障害時の保持、EC片側障害、除外条件、成果の冪等性・状態巻き戻し防止、他広告主の除外、共通計測、複数商品の個別トークン、探索／固定／共有学習を検証する。Chromeで楽天の従来表示・計測とYahoo複数表示を検証し、実ASPへは遷移しない。

実アカウントのAPI接続、sid/pidの契約上の承認、レポート利用権限、商品ID体系、本番スケジューラの稼働、最終的な成果報酬の発生は未確認。これらはモックテストの成功で代替しない。

## 自動テスト結果

2026-12-07：サービス・統合40件340アサーション、ブラウザ3件28アサーションが成功。合計43件368アサーション、失敗・エラーなし。assets:precompile、zeitwerk:check、git diff --checkも成功。APIはモック、ASPへの実遷移なし。本番のAPI疎通・定期稼働は別途確認が必要。

検証コマンド：

```sh
AICOO_ACTIVITY_LOGGING_ENABLED=false PARALLEL_WORKERS=1 bundle exec rails test test/services/product_ads test/integration/product_ads_test.rb test/integration/ec_product_ads_test.rb test/integration/affiliate_clicks_test.rb
bundle exec rails test test/system/product_ads_test.rb test/system/affiliate_clicks_test.rb
RAILS_ENV=test bundle exec rails assets:precompile
RAILS_ENV=test bundle exec rails zeitwerk:check
```

ローカルChrome158のテスト時のみ、既存テスト基盤のreset互換ラッパーを使用。アプリの本番コードへは追加しない。

## 変更ファイル

- `app/controllers/admin/affiliate_ads_controller.rb`
- `app/controllers/affiliate_clicks_controller.rb`
- `app/controllers/product_ads_controller.rb`
- `app/javascript/controllers/product_ad_controller.js`
- `app/jobs/product_ad_maintenance_job.rb`
- `app/jobs/scheduled_product_ad_maintenance_job.rb`
- `app/models/ad_conversion.rb`
- `app/models/ad_maintenance_lease.rb`
- `app/models/ad_product.rb`
- `app/models/affiliate_ad.rb`
- `app/services/affiliate_clicks/destination.rb`
- `app/services/product_ads/catalog.rb`
- `app/services/product_ads/context.rb`
- `app/services/product_ads/conversion_import.rb`
- `app/services/product_ads/delivery.rb`
- `app/services/product_ads/http.rb`
- `app/services/product_ads/maintenance.rb`
- `app/services/product_ads/optimizer.rb`
- `app/services/product_ads/performance.rb`
- `app/services/product_ads/providers.rb`
- `app/services/product_ads/scheduled_maintenance.rb`
- `app/services/product_ads/scheduler.rb`
- `app/services/product_ads/settings.rb`
- `app/services/product_ads/value_commerce_report.rb`
- `app/services/product_ads/yahoo_catalog.rb`
- `app/views/admin/affiliate_ads/_form.html.erb`
- `app/views/admin/affiliate_ads/_optimization.html.erb`
- `app/views/admin/affiliate_ads/index.html.erb`
- `app/views/shared/_product_ad.html.erb`
- `app/views/stations/show.html.erb`
- `config/puma.rb`
- `config/recurring.yml`
- `db/migrate/20261207020000_extend_ec_product_ads.rb`
- `db/migrate/20261207021000_create_ad_maintenance_leases.rb`
- `db/schema.rb`
- `docs/ec-product-ads.md`
- `lib/tasks/product_ads.rake`
- `test/integration/ec_product_ads_test.rb`
- `test/services/product_ads/value_commerce_report_test.rb`
- `test/services/product_ads/yahoo_test.rb`
- `test/system/product_ads_test.rb`

## GitHub CIの既存環境問題

PR #285のGitHub Actionsは、既存の `.ruby-version`（3.2.2）を `ubuntu-latest`（現在26.04）でセットアップする段階で停止。`Unavailable version 3.2.2 for ruby on ubuntu-26.04` が原因で、アプリのテストには到達していない。ローカルの成功と区別する。今回の拡張で本番Rubyや全体のCI設定は変更していない。


## 記事の標準広告

広告ショートコードまたは`[sidebar_ad]`を指定していない記事は、記事末尾に既存広告管理の`article_default_ec`（EC横断・自動最適化広告）を自動表示します。指定済み記事には標準枠を追加しません。この広告を無効にすると標準枠も非表示になり、別広告への意図しない切り替えは行いません。

デプロイ時のマイグレーションで初回のみ登録し、既存広告の有効・在庫確認済み候補を共有します。停止商品はコピーせず、管理者による変更を再デプロイで上書きしません。商品取得・入れ替えは既存の6時間タイマーとAPI連携を使います。表示時の外部API呼び出しはありません。

`revenue_first: true`により、両ECの紐付け可能な購入がそれぞれ`revenue_conversions`（初期30件）以上になると、階層別に平滑化したRPM（発生報酬/表示数）で上位商品を優先します。同評価ではYahooを優先します。収益性評価へ移行後は低CTRだけを理由に停止しません。比較できない間はCTRを使い、未取得成果を0円と推定しません。API未設定・在庫未確認のECは配信対象外です。

ランダムな配信と既存の表示・視認・クリック・成果の計測で比較を続けます。初期配分は上位60%、継続評価20%、新商品20%。新商品と新たなECの探索枠を維持します。これは収益の保証ではなく、利用可能な実績に基づく配信最適化です。成果レポートのAPI/CSVが未設定なら実収益に基づく比較は開始できません。既存のAPIキー・PR表記・BOT除外・内部クリック導線を再利用します。
