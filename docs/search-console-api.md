# Search Console APIの設定と運用

既存のCSV取り込み・ページ/クエリ指標・SEO管理画面を使用する。新しい有料サービスやAI APIは不要。外部APIは公開画面・管理画面のGETから呼ばない。

## 反映前に必要な承認

初回の `20270101020000_add_resumable_search_console_sync.rb` と `20270101020100_add_reviewed_seo_publication_policy.rb` は、承認を受けて2027-01-01に本番適用済み。今回の追加改修に新しいマイグレーションはない。追加コードの本番デプロイとGSC取得有効化は別途承認が必要で、今回実施していない。

## 管理者が行う設定

以下1〜4はサービスアカウントを利用する場合。既存OAuthを使う場合は末尾の「既存OAuth設定の再利用」を参照し、新しいサービスアカウントを重ねて作成しない。

1. Google Cloudの利用するプロジェクトでSearch Console APIを有効にする。
2. サービスアカウントを作成し、読み取り用のJSON鍵を用意する。鍵をチャットやGitに貼らない。
3. Search Consoleの対象プロパティで、そのサービスアカウントのメールアドレスに検索実績を閲覧できる権限を付与する。APIが使用するOAuth scopeは `webmasters.readonly` のみ。
4. 承認後、Renderの既存suelogサービスのSecret FilesへJSON鍵を登録し、そのファイルパスを環境変数に設定する。
5. 以下を設定し、承認されたデプロイを行う。

| 環境変数 | 値 |
|---|---|
| `SEARCH_CONSOLE_API_ENABLED` | 有効化時のみ `true`。未設定は無効 |
| `SEARCH_CONSOLE_PROPERTY` | GSC上の正確な識別子。`sc-domain:suelog.jp` または `https://suelog.jp/` |
| `SEARCH_CONSOLE_CREDENTIALS_PATH` | Render Secret Fileのパス。値や鍵の内容をログへ記録しない |
| `SEARCH_CONSOLE_SEARCH_TYPE` | 通常は `web`。画像等を別に取得する場合は `image` 等。異なる検索タイプは合算しない |

既存 `GOOGLE_APPLICATION_CREDENTIALS` が指定されていれば鍵パスとして利用可能。Gemは既存の `google-apis-searchconsole_v1` / `googleauth` を利用。

管理画面「SEOページ」の「GSC APIの自動取得・進捗」で設定不足・状態・工程・取得位置・失敗理由を確認できる。JSON鍵を置けても実際の権限が確認済みとは表示しない。

## 処理単位・停止と再開

- 同じ日付・プロパティ・検索タイプのキュー作成は重複しない。
- PT日付の3日前までの確定データを日別に取得。30秒のタイマーで1回1,000行・1リクエスト。ページとページ×クエリは別工程。
- 日別上位50,000行まで。APIには匿名化・内部上限があり、全検索実績を保証しない。返らない行を0件・検索需要なしと扱わない。
- SEOスナップショット生成とGSC集計の定期スレッドは共通の非待機ロックで同時実行しない。閲覧リクエストはそのロックを使わない。
- 外部API中はDBロックを保持しない。DBリースとトークンでローリング中の二重取得・遅い旧処理の上書きを防ぐ。
- バッチ保存と取得位置の更新を同一トランザクションで保存。プロセス停止後は残った位置から進む。上位行の順序によるAPIページ重複は加算せずupsertする。
- 429・一時障害は待機して最大5回。401/403は設定確認待ちとなり、管理者が修正して再開する。エラー本文やトークンは保存しない。
- 失敗時は「続きから再開」。完了後に再取得するときは「再取得（旧結果を保持）」。完了済みの旧取り込みは書き換えず、新しい結果が揃うまで維持する。
- 56日分が揃うと直近28日と前28日を500グループずつ比較集計。順位は表示回数で加重平均。全工程が揃った結果だけ通常の分析一覧に表示する。
- 日別の完了データは進捗欄の「取得済み実績」から個別に見られる。56日が揃わなければ完全な28日比較を捏造しない。
- 初回取得は履歴を順に埋めるため時間を要する。API上限件数、サイトの実データ量、待機状態に依存し、完了時刻を推測しない。

Web側の `SEARCH_CONSOLE_API_ENABLED` は最初は無効のままにし、承認後のRender Shell等で一時的に `SEARCH_CONSOLE_API_ENABLED=true BATCHES=1 bundle exec rails search_console:sync` を実行すれば、そのCLIプロセスだけで最初の1バッチを確認できる。設定・取得権限・保存を確認してから、Web側を有効にして再起動する。ここに書かれた手順は今回実行していない。

手動で小分けに進める場合：`BATCHES=1 bundle exec rails search_console:sync`。最大20バッチまで指定でき、複数指定では各回に待機する。同時に起動しても有効なリースがある処理は開始しない。

## 分析・制御

既存の改善候補、比較、変更履歴を利用する。クエリ分析はDBで集計し上位100クエリ、各6URLまで画面表示。URL総数は別に示す。複数URLが表示されたことだけでカニバリゼーションと断定しない。

APIの変更前後比較は、設定変更の日時もPT日付へ揃える。既存CSVの日付解釈は変更しない。

タイトル・canonical・index状態をAPI実績だけで自動変更しない。CSVは従来どおり利用できる。過去のAPI取り込み・CSVは無断で削除しないため、DB容量と履歴保持期間は運用時に確認が必要。

## 公式仕様

- [Search Analytics query](https://developers.google.com/webmaster-tools/v1/searchanalytics/query)
- [日別取得・ページ送り・欠落と取得上限](https://developers.google.com/webmaster-tools/v1/how-tos/all-your-data)

## 既存OAuth設定の再利用（追加改修・本番未反映）

`script/fetch_gsc_insights.rb` と同じ `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET` / `GOOGLE_REFRESH_TOKEN` が既にある場合、鍵ファイルを指定しなければこの3項目を利用する。新たなサービスアカウントの作成を必須にはしない。使用scopeは引き続き `webmasters.readonly` のみ。

- 既存トークンにGSC読み取りscopeが許可されていること、指定プロパティの閲覧権限があることは別途確認が必要。変数名が存在するだけでは利用可能と断定しない。
- 自動取得は `SEARCH_CONSOLE_API_ENABLED=true` と正確な `SEARCH_CONSOLE_PROPERTY` の設定が必要。今回それらの本番変更・有効化・API呼び出しは実施していない。
- 鍵ファイルを明示した場合はその認証方式を優先し、無効なファイルを別の認証へ黙って切り替えない。
- 管理画面の表示は設定方式と不足項目だけを確認し、トークン取得・Google API呼び出しを行わない。認証エラーは本文や認証値を保存せず、401として設定確認待ちにする。
