# 商品広告の自動最適化 実装計画

1. 既存 AffiliateAd を拡張：固定広告は既存挙動を維持。楽天市場・自動最適化というタイプを追加し、掲載位置・ページ種別・端末・優先度・頻度・条件・検索設定を共用する。
2. 共通商品DB・広告と商品の紐付け・配信イベント・日次階層実績・公式成果台帳・実行履歴を追加。未知の値はNULL。既存広告を自動配信枠へ勝手に移動しない。
3. 公式APIは定期処理だけで利用。リンクシェアの商品リンクを優先し、楽天の商品情報は正確な楽天商品コードで補完。楽天APIのaffiliateRateをリンクシェア契約報酬率として扱わない。
4. ページ下部の枠を遅延取得し、既存の予約導線・店舗カードを維持。記事の既存 [ad key=...] でも同じ広告タイプを利用。PR表示、表示・50%以上1秒の視認・クリック、GA4イベントを追加。
5. サイト→ページ種別→ジャンル/記事分類→ページの順にベイズ事前分布を引き継ぐ。少数の購入に過剰反応せず、成果件数に応じて収益指標の重みを増やす。初期は最大10商品で均等、探索枠を残し、統計的に劣る商品だけを入れ替える。
6. 既存広告の編集画面に商品候補・手動操作・公式成果CSV取り込み・ランキング・階層/掲載場所/端末/ジャンル実績・収益推移・実行履歴を統合。
7. APIキー未設定でも内部処理・管理画面・手動登録・CSV・テストを完成させる。実アカウントでのAPI権限・契約・成果照合の確認が完了するまで配信を有効化しない。

## 公式仕様で確認した制約（2026-11-29）

- 商品検索：リンクシェア https://developers.linkshare.ne.jp/guides/product_search （XML、100 requests/min、提携広告主MIDで絞る）。楽天 https://webservice.rakuten.co.jp/documentation/ichiba-item-search （20260701、applicationIdとaccessKey）。
- 商品リンクは https://developers.rakutenadvertising.com/guides/deep_link または商品検索が返す正規のリンクを使う。提携とディープリンク対応はアカウントごとに要確認。
- Signature https://pubhelp.rakutenadvertising.com/hc/en-us/articles/4412244196877-Signature-Overview ：許可されたu1は英数字72文字以内。個人情報を入れない。未有効化ではパラメータを追加しない。
- https://pubhelp.rakutenadvertising.com/hc/en-us/articles/360061521052-Run-Reports-Via-API ：管理画面のGet APIが出すURLで取得。実レポートの列・通貨・確定状態を確認してマッピングする。注文報告と確定/支払済みの報告を同一視しない。商品/ページの紐付けがない成果は推測配賦しない。
- https://webservice.faq.rakuten.net/hc/ja/articles/900001974343 ：価格/販売可否24時間、その他情報3か月。更新期限切れは配信しない。画像はダウンロード保存せず公式URLを使う。
- https://www.linkshare.ne.jp/ls/agreement/ と https://www.linkshare.ne.jp/rakuten_program/kiyaku/ ：登録サイト・提携条件・広告表示・誘導表現を確認。https://www.linkshare.ne.jp/manual/about/ に楽天向け商品リンクツールがあるが、一般の商品検索APIで楽天市場の商品が取得できるかは実契約で確認が必要。

現行productionのActiveJobはasync（非永続）で、Solid Queue用設定だけでは定期処理は動かない。既存ジョブの挙動を一括変更せず、外部cronからrakeタスクを実行する運用を用意し、設定手順を必ず報告する。
