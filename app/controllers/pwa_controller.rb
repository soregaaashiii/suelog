class PwaController < ApplicationController
  # The worker is a public static script, not a credential-bearing JS response.
  skip_after_action :verify_same_origin_request, only: :service_worker
  before_action do
    response.headers["X-Robots-Tag"] = "noindex"
    response.headers["Cache-Control"] = "no-cache"
  end

  def manifest
    render "pwa/manifest", formats: [ :json ], layout: false
  end

  def service_worker
    response.headers["Service-Worker-Allowed"] = "/"
    response.headers["Cross-Origin-Resource-Policy"] = "same-origin"
    render plain: Rails.root.join("app/views/pwa/service-worker.js").read, content_type: "text/javascript"
  end
end
