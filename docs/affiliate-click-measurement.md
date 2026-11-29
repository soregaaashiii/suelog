# 共通アフィリエイトクリック計測

## 対象と経路

店舗詳細（上部・予約欄・固定ボタン）、マップ、広告管理の固定広告、記事の広告ショートコード・sponsoredリンク・主要ASPリンク、楽天自動広告を共通化。

表示・ホバー時にはクリック取得APIへアクセスしない。Turbo無効・prefetch無効属性とイベントガードを併用。ユーザー操作時にCSRF付きPOST `/affiliate_clicks` → 署名済みの参照から登録済みURLを再取得 → 記録・判定 → ブラウザーが遷移する。店舗予約のJavaScript無効・コンテキストメニューの別タブなどは同じURLのGETで記録して302する。この場合はGA4イベントを送れない。

配布広告コードの改変制限を考慮し、固定広告・記事の直接広告・楽天商品広告のhrefは公式トラッキングURLを維持し、親要素に署名済みの計測参照を付ける。委譲イベントハンドラーがユーザーの実クリック時に共通POSTを実行し、サーバーで決めた同じ公式URLへ移動する。JavaScript無効・右クリックから新規タブ・URLのコピーでは公式URLへ直接移動するため共通計測できない。直接ASPへアクセスする外部クローラーの遮断はサイト側では不可能。サイト内計測エンドポイントに到達したHEAD・先読み・明確なBOTはASPへ転送しない。配布コードのhrefやパラメータを内部URLへ置換しない。

署名は任意の転送URLを含まず、店舗IDとサービス名／広告ID／商品配信UID／公開記事IDと保存済みリンクのダイジェストを含む。リンク作成後のURL変更・広告停止・店舗非公開を転送時に再確認する。旧 `/shops/:id/track_click?kind=affiliate_click` は登録済みURLとの一致が必要で、現在の予約URLを共通判定で選び直す。登録されていないURLは転送しない。

ASP URLは登録済み文字列のまま使用する。既存の楽天Signature有効設定時に限り、既存実装と同じ配信UIDをu1に付与する。新しいASPパラメータや独自のクエリーは追加しない。画像・インプレッション計測とクリックは別物であり、本システムはASPへのHTTP要求をサーバー側から実行しない。

## 判定

- `blocked`: HEAD、Purpose/Sec-Purpose/X-Purpose/X-Sec-Purposeのprefetch/prerender/preview、明確なBOT UA、GETのSec-Fetch-Destがdocument以外。204、ASP転送なし。
- `administrator`: 既存の署名付き計測除外Cookie。遷移可、評価除外。
- `duplicate`: 同一日替わり識別子・同じ転送先への1分以内の再クリック。遷移可、評価除外。
- `bot_suspected`: Headless、自動化ツールUA、1分20要求以上など。遷移可、評価除外。
- `unknown`: UAなしなど。遷移可、評価除外。
- `estimated_valid`: 上記に当たらない。人間の保証ではない。

理由は複数保持する。IP・UA自体は新テーブルへ保存せず、日付・IP・UAをsecret_key_baseでHMACした識別子を保存する。管理者Cookieがない他端末を管理者と推測しない。IP偽装・人間と同じUA・高度なBOTは完全判定できない。

同一店舗／広告の記録は行ロック内で重複判定。記事内直接広告は記事行をロック。短時間重複や疑いはASPの独自集計と一致しない場合がある。`forwarded`は転送許可の意味で、広告主ページの到達・予約成立の確認ではない。

楽天は共通Traffic判定を配信・表示／閲覧にも使用。クリック評価は共通エンドポイント経由かつ推定有効の場合だけ更新。旧product_ads/eventsへのclick投稿は拒否し、トークンの本人性・商品単位の既存重複抑止も維持する。

## GA4

`affiliate_click`にadvertiser、shop_id、page_path、placement、affiliate_ad_id、ad_product_id、event_idを送る。推定有効だけ送信し、400msの上限待ちで遷移。GA未ロードや広告ブロック時も予約の遷移を止めない。

GA4管理者はイベントスコープのカスタムディメンションとして **advertiser・shop_id・page_path・placement・affiliate_ad_id・ad_product_id** を必要に応じて登録する。event_idと匿名識別子をカスタムディメンションに登録しない（高カーディナリティを回避）。匿名識別子・ASP URLはGA4へ送らない。拡張計測のclickイベントとは別。

## 管理・過去データ

広告の編集画面の「集計用の広告主名」で同じ広告主の広告をまとめられる。空欄は広告キーと登録先の識別情報を使い、実際の広告主名を推測しない。

既存「広告管理」上部に直近30日の広告主別総要求・推定有効・疑い・遮断・管理者・重複・不明と理由集計、直近50件の日時・店舗・ページ・位置・URL・匿名識別子・商品配信UIDを表示する。URLはテキスト表示し管理画面の閲覧ではASPを呼ばない。

既存ShopClickには広告主・BOT証拠がない。過去分は「旧計測の判定不能」として別表示し、推測で広告主や有効／無効を補完しない。ASP成果と照合できる粒度は各ASPのレポート権限次第で、クリックだけでは予約未成立の原因は断定できない。自動楽天の配信UIDは既存Signature成果連携を維持する。

追加の環境変数・外部APIキーは不要。既存GA4設定を使用。DBマイグレーションは通常のRender buildで実行する。

## 公式仕様を確認した箇所

- https://turbo.hotwired.dev/handbook/drive （Turbo無効・先読み抑止）
- https://developers.google.com/analytics/devguides/collection/ga4/events （カスタムイベント）
- https://pubhelp.rakutenadvertising.com/hc/en-us/articles/360061492851-Use-Link-Code （指定トラッキングリンクの維持）
- https://pubhelp.rakutenadvertising.com/hc/en-us/articles/9536059012621-Links-Overview （Signature u1の権限）
- https://help.valuecommerce.ne.jp/aff/ad/adlink/09/ （リンクコード改変制限）
- https://www.afi-b.com/beginner/archives/tsushin/6203/ （リンクコードと例外）

ASP固有の契約・オファー条件は管理者アカウント内での確認が必要。既存の提携リンクや成果条件を変更する実装は含まない。
