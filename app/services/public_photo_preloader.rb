# frozen_string_literal: true

# Request-local eager loading: the four photo collections share one attachment
# query and one blob query, including mixed Shop/Review records and duplicates.
# No image data, attachment persistence, or cross-request cache is changed.
class PublicPhotoPreloader
  NAMES = %w[food_photos interior_photos exterior_photos menu_photos].freeze

  def self.call(records)
    records = Array(records).compact.select(&:persisted?).uniq(&:object_id)
    pending = records.flat_map do |record|
      NAMES.filter_map do |name|
        association = record.association("#{name}_attachments".to_sym)
        [record, name, association] unless association.loaded?
      end
    end
    unless pending.empty?
      scopes = pending.group_by { |record, _name, _association| record.class.polymorphic_name }.map do |type, entries|
        ActiveStorage::Attachment.where(record_type: type, record_id: entries.map { |record, *_| record.id }.uniq, name: entries.map { |_, name, _| name }.uniq)
      end
      attachments = scopes.reduce { |scope, other| scope.or(other) }.to_a
      grouped = attachments.group_by { |attachment| [attachment.record_type, attachment.record_id, attachment.name] }
      pending.each do |record, name, association|
        target = grouped.fetch([record.class.polymorphic_name, record.id, name], [])
        target.each { |attachment| attachment.association(:record).target = record }
        association.target = target
        association.loaded!
      end
    end
    attachments = records.flat_map { |record| NAMES.flat_map { |name| record.association("#{name}_attachments".to_sym).target } }.uniq(&:object_id)
    ActiveRecord::Associations::Preloader.new(records: attachments, associations: :blob).call if attachments.any?
    records
  end
end
