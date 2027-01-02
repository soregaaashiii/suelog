namespace :social_previews do
  desc "Generate 1–50 reviewed static OGP assets offline (PATHS=/areas/example,/statistics); requires development Chrome"
  task generate: :environment do
    raise "Run locally in development/test, not production" if Rails.env.production?
    paths = ENV.fetch("PATHS").split(",").map(&:strip).reject(&:empty?)
    puts SocialPreview.generate(paths).join("\n")
  end
end
