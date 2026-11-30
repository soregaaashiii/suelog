module Areas
  # Only accept a station field, a labelled field, or the final distance statement.
  # Travel directions are not a source of new station names.
  class StationName
    def self.ending(raw)
      raw.to_s.unicode_normalize(:nfkc).lines.map(&:strip).reject(&:empty?).last.to_s
        .sub(/から\s*[\d,.]+\s*(?:m|メートル)\s*\z/i, "").strip
    end

    def self.extract(raw)
      value = ending(raw).sub(/\A交通手段\s*[:：]?\s*/, "")
      return if value.blank? || value.length > 45
      core = value.sub(/\s*\([^()]*\)\z/, "")
      return if core.include?("線") || core.match?(/(.{2,})\1駅\z/)
      return if value.match?(/から|まで|ください|下さい|お尋ね|お問い合わせ|すぐ|沿い|出て|徒歩|出口|より|約|方面|交差点|アクセス|地下鉄|電車|直結|閉店|バス停|シャトル|自動車|車で|車が|便利|パチンコ|隣|向かい|店舗|駐車場|\Aバス|\A車(?=JR)|不明|最寄り|\d+分/)
      return unless value.match?(/\A[\p{L}\p{M}\p{N}ー‐ヶケ・-]+駅(?:\s*[（(][\p{L}\p{M}\p{N}ー・\s]+[）)])?\z/)
      value.gsub(/\s+/, "")
    end

    # Resolve directions only against existing station identities. Do not strip
    # ordinary prefixes such as 新 in 新大阪 just because 大阪駅 also exists.
    def self.resolve(raw, known:)
      parsed = extract(raw)
      text = ending(raw)
      candidates = known.uniq.select do |name|
        next false unless extract(name) == name && text.end_with?(name)
        prefix = text.delete_suffix(name)
        base = name.sub(/駅(?:\([^()]*\))?\z/, "")
        !parsed || (prefix.present? && (prefix.match?(/車|バス|交通手段/) || (base.present? && prefix.end_with?(base))))
      end
      longest = candidates.map(&:length).max
      finalists = candidates.select { |name| name.length == longest }
      finalists.one? ? finalists.first : parsed
    end

    # A neighbouring ward does not make a station a different station. Separate
    # cities/prefectures remain separate; operator qualifiers remain significant.
    def self.locality(municipality)
      municipality.to_s.sub(/\A(.+市).+区\z/, '\\1')
    end
  end
end
