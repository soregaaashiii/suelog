require "test_helper"

class PublicPhotoPreloaderTest < ActiveSupport::TestCase
  NAMES = PublicPhotoPreloader::NAMES
  setup do
    @shop = Shop.first!
    @review = Review.create!(shop: @shop, rating: 4, approved: true, ip_hash: "bulk-photo-review")
    [@shop, @review].each do |owner|
      NAMES.each do |name|
        blobs = 2.times.map { blob }
        blobs.reverse_each { |image| attachment(owner, name, image) }
      end
    end
  end

  test "mixed and duplicate owners keep all photos and order with two queries" do
    owners = [Shop.find(@shop.id), Review.find(@review.id), Shop.find(@shop.id)]
    expected = owners.map do |owner|
      ActiveRecord::Associations::Preloader.new(records: [owner], associations: NAMES.to_h { |name| ["#{name}_attachments".to_sym, :blob] }).call
      photos(owner)
    end
    owners = [Shop.find(@shop.id), Review.find(@review.id), Shop.find(@shop.id)]
    queries = capture { PublicPhotoPreloader.call(owners) }
    assert_equal 1, queries.count { |sql| sql.match?(/FROM "active_storage_attachments"/) }
    assert_equal 1, queries.count { |sql| sql.match?(/FROM "active_storage_blobs"/) }
    assert_empty capture { assert_equal expected, owners.map { |owner| photos(owner) } }
    assert_empty capture { PublicPhotoPreloader.call(owners) }
  end

  test "empty associations are loaded and freshly added photos are visible on next read" do
    ActiveStorage::Attachment.where(record: @shop).delete_all
    owner = Shop.find(@shop.id)
    assert_equal 1, capture { PublicPhotoPreloader.call([owner]) }.size
    assert_empty capture { assert NAMES.all? { |name| owner.public_send(name).empty? } }
    image = blob
    attachment(@shop, "menu_photos", image)
    fresh = Shop.find(@shop.id)
    PublicPhotoPreloader.call([fresh])
    assert_equal [image.id], fresh.menu_photos.map(&:blob_id)
  end

  private

  def photos(owner)
    NAMES.to_h { |name| [name, owner.public_send(name).map { |photo| [photo.id, photo.blob.id, photo.blob.filename.to_s] }] }
  end

  def blob
    ActiveStorage::Blob.create!(key: SecureRandom.hex(20), filename: "photo.png", content_type: "image/png", byte_size: 1, checksum: "x", service_name: ActiveStorage::Blob.service.name)
  end

  def attachment(owner, name, image)
    ActiveStorage::Attachment.insert_all!([{ record_type: owner.class.polymorphic_name, record_id: owner.id, name: name, blob_id: image.id, created_at: Time.current }])
  end

  def capture
    sql = []
    callback = ->(*args) { statement = args.last[:sql]; sql << statement if statement.match?(/SELECT.*FROM "active_storage_/m) && !args.last[:cached] }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    sql
  end
end
