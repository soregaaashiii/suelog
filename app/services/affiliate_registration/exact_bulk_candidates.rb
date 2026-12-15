module AffiliateRegistration
  # Previously saved exact matches may still be classified as review after a
  # normalizer fix. Revalidate them without changing their review history.
  class ExactBulkCandidates
    PROVIDERS = { "hotpepper_api" => [HotpepperApiMatch, HotpepperApi::Normalizer, HotpepperApi::Snapshot, "hotpepper"],
      "gurunavi_csv" => [GurunaviCsvMatch, GurunaviCsv::Normalizer, GurunaviCsv::Snapshot, "gurunavi"] }.freeze

    def self.ids(batch, prefix:, match_id: nil, match_ids: nil)
      new(batch, prefix:).ids(match_id:, match_ids:)
    end

    def initialize(batch, prefix:)
      @batch, @prefix = batch, prefix
      @match_class, @normalizer, @snapshot, @provider = PROVIDERS.fetch(prefix)
    end

    def ids(match_id: nil, match_ids: nil)
      return [] unless @batch.shop_first? && @batch.state == "ready"
      targets = @batch.targets.unregistered.where(classification: "review", state: "pending", confidence: 400)
      matches = @match_class.where("#{@prefix}_target_id" => targets.select(:id), classification: "review", state: "pending", confidence: 400)
      matches = matches.where(id: match_id) if match_id
      matches = matches.where(id: match_ids) unless match_ids.nil?
      matches = matches.includes("#{@prefix}_target".to_sym, "#{@prefix}_row".to_sym).to_a
      shops = Shop.approved.where(id: matches.map(&:shop_id)).select(*@snapshot.const_get(:FIELDS)).index_by(&:id)
      return [] if matches.empty?
      # Batch the same uniqueness checks; never relax eligibility or cache it.
      rows = matches.map { |match| match.public_send("#{@prefix}_row") }
      provider = RestaurantUrlSearch::Provider.new(@provider)
      urls = rows.to_h { |row| [row.id, provider.canonical_url(row.csv_url)] }
      target_counts = @match_class.where("#{@prefix}_target_id" => matches.map { |match| match.public_send("#{@prefix}_target_id") })
        .group("#{@prefix}_target_id").count
      url_counts = @batch.rows.where(canonical_url: urls.values.compact.uniq).group(:canonical_url).count
      row_identity_counts = @batch.rows.where(normalized_name: rows.map(&:normalized_name).uniq, normalized_address: rows.map(&:normalized_address).uniq)
        .group(:normalized_name, :normalized_address).count
      identities = shops.transform_values { |shop| @normalizer.identity(shop.name, shop.address) }
      identity_counts = Shop.where("#{@prefix}_identity_key" => identities.values.compact.uniq).group("#{@prefix}_identity_key").count
      url_owners = Shop.where("#{@prefix}_url_key" => urls.values.compact.uniq).pluck("#{@prefix}_url_key", :id).group_by(&:first)
      matches.filter_map do |match|
        shop = shops[match.shop_id]
        target, row = match.public_send("#{@prefix}_target"), match.public_send("#{@prefix}_row")
        next if row.classification == "invalid"
        next unless shop && row.public_send("#{@prefix}_batch_id") == @batch.id && target.shop_id == shop.id
        next unless @snapshot.matches?(shop, match.shop_snapshot)
        next unless @normalizer.name(shop.name) == @normalizer.name(row.csv_name) && @normalizer.address(shop.address) == @normalizer.address(row.csv_address)
        next unless @normalizer.complete?(shop.address) && @normalizer.complete?(row.csv_address)
        next if shop.public_send("#{@provider}_url").present? || shop.public_send("#{@provider}_affiliate_url").present?
        url = urls[row.id]
        next unless url && target_counts[target.id] == 1
        next unless url_counts[url] == 1
        next unless row_identity_counts[[row.normalized_name, row.normalized_address]] == 1
        identity = identities[shop.id]
        next unless identity && identity_counts[identity] == 1
        next if Array(url_owners[url]).any? { |_, owner_id| owner_id != shop.id }
        match.id
      end
    end
  end
end
