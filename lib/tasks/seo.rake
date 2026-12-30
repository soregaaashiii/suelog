namespace :seo do
  desc "公開SEO集計を共通のソースから作成し、正常な世代をまとめて公開"
  task refresh: :environment do
    raise "SEO snapshot refresh did not run" unless SeoSnapshot.refresh!(required: true)
  end
end
