class InstallDefaultArticleEcAd < ActiveRecord::Migration[7.1]
  def up
    ProductAds::ArticleDefault.install!
  end

  def down
    # Keep accumulated clicks, outcomes and administrator settings on rollback.
  end
end
