module AffiliateRegistration
  # Previously saved exact matches may still be classified as review after a
  # normalizer fix. Revalidate them without changing their review history.
  class ExactBulkCandidates
    PROVIDERS = { "hotpepper_api" => [HotpepperApiMatch, HotpepperApi::Normalizer, HotpepperApi::Snapshot, "hotpepper"],
      "gurunavi_csv" => [GurunaviCsvMatch, GurunaviCsv::Normalizer, GurunaviCsv::Snapshot, "gurunavi"] }.freeze

    def self.ids(batch, prefix:, match_id: nil)
      new(batch, prefix:).ids(match_id:)
    end

    def initialize(batch, prefix:)
      @batch, @prefix = batch, prefix
      @match_class, @normalizer, @snapshot, @provider = PROVIDERS.fetch(prefix)
    end

    def ids(match_id: nil)
      return [] unless @batch.shop_first? && @batch.state == "ready"
      targets = @batch.targets.unregistered.where(classification: "review", state: "pending", confidence: 400)
      matches = @match_class.where("#{@prefix}_target_id" => targets.select(:id), classification: "review", state: "pending", confidence: 400)
      matches = matches.where(id: match_id) if match_id
      matches = matches.includes("#{@prefix}_target".to_sym, "#{@prefix}_row".to_sym).to_a
      shops = Shop.approved.where(id: matches.map(&:shop_id)).select(*@snapshot.const_get(:FIELDS)).index_by(&:id)
      matches.filter_map do |match|
        shop = shops[match.shop_id]
        target, row = match.public_send("#{@prefix}_target"), match.public_send("#{@prefix}_row")
        next if row.classification == "invalid"
        next unless shop && row.public_send("#{@prefix}_batch_id") == @batch.id && target.shop_id == shop.id
        next unless @snapshot.matches?(shop, match.shop_snapshot)
        next unless @normalizer.name(shop.name) == @normalizer.name(row.csv_name) && @normalizer.address(shop.address) == @normalizer.address(row.csv_address)
        next unless @normalizer.complete?(shop.address) && @normalizer.complete?(row.csv_address)
        next if shop.public_send("#{@provider}_url").present? || shop.public_send("#{@provider}_affiliate_url").present?
        url = RestaurantUrlSearch::Provider.new(@provider).canonical_url(row.csv_url)
        next unless url && target.matches.count == 1
        next unless @batch.rows.where(canonical_url: url).count == 1
        next unless @batch.rows.where(normalized_name: row.normalized_name, normalized_address: row.normalized_address).count == 1
        identity = @normalizer.identity(shop.name, shop.address)
        next unless identity && Shop.where("#{@prefix}_identity_key" => identity).count == 1
        next if Shop.where("#{@prefix}_url_key" => url).where.not(id: shop.id).exists?
        match.id
      end
    end
  end
end
