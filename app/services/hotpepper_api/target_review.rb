module HotpepperApi
  class TargetReview
    def self.call(target, action, match: nil, line_number: nil, allow_replace: false)
      batch = HotpepperApiBatch.metadata.find(target.hotpepper_api_batch_id)
      mutex = HotpepperApiWriteLock.registration
      mutex.with_lock do
        HotpepperApiWriteLock.where(id: mutex.id).update_all(name: "registration")
        target.with_lock do
          raise Review::Conflict, "照合完了後に操作してください" unless batch.shop_first? && batch.state == "ready"
          candidate_states = target.matches.pluck(:id, :state).to_h
          raise Review::Conflict, "登録履歴のある店舗は取り消し機能を利用してください" if candidate_states.values.any? { |state| %w[applied rollback_conflict].include?(state) }
          shop = Shop.approved.select(*Snapshot::FIELDS, :updated_at).find_by(id: target.shop_id)
          raise Review::Conflict, "店舗が削除・非公開・保留になっています" unless shop
          before = { target_state: target.state, selected_match_id: target.selected_match_id, match_state: match&.state, candidate_states: candidate_states }
          if %w[exclude restore].include?(action)
            raise Review::Conflict, "登録済みの店舗は除外できません" if HotpepperApiTarget.registered.where(id: target.id).exists?
            if match && (match.hotpepper_api_target_id != target.id || match.shop_id != target.shop_id)
              raise Review::Conflict, "この吸えログ店舗の候補ではありません"
            end
            if action == "exclude"
              target.matches.update_all(state: "excluded", allow_replace: false, updated_at: Time.current)
              target.update!(state: "excluded", selected_match_id: nil, excluded_at: Time.current)
            else
              raise Review::Conflict, "除外済みの店舗ではありません" unless %w[excluded held].include?(target.state)
              target.matches.where(state: %w[excluded held]).update_all(state: "pending", allow_replace: false, updated_at: Time.current)
              target.update!(state: "pending", selected_match_id: nil, excluded_at: nil)
            end
            match&.reload
          elsif action == "add"
            row = batch.rows.find_by(line_number: line_number)
            raise Review::Conflict, "有効なAPI取得データ行番号を指定してください" unless row && row.classification != "invalid" && RestaurantUrlSearch::Provider.new("hotpepper").canonical_url(row.csv_url)
            match = target.matches.create_or_find_by!(hotpepper_api_row_id: row.id, shop_id: target.shop_id) do |m|
              m.classification = "review"
              m.reason = "管理者がAPI取得データ行番号を指定。店名・住所・URLを確認してください。"
              m.shop_snapshot = Snapshot.call(shop)
            end
            target.update!(classification: "review", state: "pending", selected_match_id: nil, reason: "管理者がAPI取得データ候補を追加")
          else
            if action == "hold" && match.nil?
              target.matches.where(state: "confirmed").update_all(state: "pending", allow_replace: false)
              target.update!(state: "held", selected_match_id: nil)
            else
              raise Review::Conflict, "この吸えログ店舗の候補ではありません" unless match && match.hotpepper_api_target_id == target.id && match.shop_id == target.shop_id
              match.lock!
              case action
              when "refresh"
                match.update!(shop_snapshot: Snapshot.call(shop), classification: "review", state: "pending", allow_replace: false, reason: "現在の吸えログ店舗データを再取得。必ず再確認してください。")
                target.update!(shop_snapshot: Snapshot.call(shop), classification: "review", state: "pending", selected_match_id: nil)
              when "confirm"
                raise Review::Conflict, "照合後に店舗データが更新されています。現在データで再確認してください。" unless Snapshot.matches?(shop, match.shop_snapshot)
                url = RestaurantUrlSearch::Provider.new("hotpepper").canonical_url(match.hotpepper_api_row.csv_url)
                raise Review::Conflict, "API取得データ店舗URLが不正です" unless url
                if (shop.hotpepper_url.present? || shop.hotpepper_affiliate_url.present?) && RestaurantUrlSearch::Provider.new("hotpepper").canonical_url(shop.hotpepper_url) != url && !allow_replace
                  raise Review::Conflict, "既存URLの置き換えには競合確認のチェックが必要です"
                end
                if candidate_states.any? { |id, state| id != match.id && state == "confirmed" }
                  target.matches.where(state: "confirmed").where.not(id: match.id).update_all(state: "pending", allow_replace: false)
                end
                match.update!(state: "confirmed", allow_replace: allow_replace)
                target.update!(state: "confirmed", selected_match_id: match.id)
              when "hold"
                match.update!(state: "held", allow_replace: false)
                target.update!(state: "held", selected_match_id: nil)
              else
                raise Review::Conflict, "操作が正しくありません"
              end
            end
          end
          batch.events.create!(hotpepper_api_match_id: match&.id, hotpepper_api_row_id: match&.hotpepper_api_row_id, action: action, payload: { target_id: target.id, shop_id: target.shop_id, before: before, after: { target_state: target.state, selected_match_id: target.selected_match_id, match_state: match&.state, candidate_states: target.matches.pluck(:id, :state).to_h } })
        end
      end
    end
  end
end
