class ProductAdsController < ApplicationController
  def show
    response.headers["Cache-Control"] = "private, no-store"
    context = ProductAds::Context.decode(params[:context].to_s)
    excluded_ids = ProductAds::PageExclusions.ids(params[:exclude_tokens], context: context, request: request)
    result = ProductAds::Delivery.new(context, request, cookies).serve(exclude_ids: excluded_ids)
    return head :no_content unless result
    results = [result]
    if result[:ad].automated?
      (result[:ad].settings.fetch("display_count") - 1).times do
        extra = ProductAds::Delivery.new(context, request, cookies).serve(ad: result[:ad], exclude_ids: excluded_ids + results.map { |r| r[:product].id })
        results << extra if extra
      end
    end
    if results.size > 1
      items = results.map { |item| { html: render_to_string(partial: "shared/product_ad", formats: [:html], locals: item), token: item[:token] } }
      return render json: { items: items }
    end
    html = render_to_string(partial: "shared/product_ad", formats: [:html], locals: result)
    render json: { html: html, token: result[:token] }
  end

  def events
    response.headers["Cache-Control"] = "private, no-store"
    accepted = ProductAds::Events.record(token: params[:token].to_s, kind: params[:kind].to_s, request: request, cookies: cookies)
    payload = { accepted: accepted }
    if accepted
      uid = Rails.application.message_verifier("product-ad-event").verified(params[:token].to_s, purpose: "event")
      exposure = AdExposure.find_by!(uid: uid)
      payload[:dimensions] = exposure.attributes.slice("affiliate_ad_id", "ad_product_id", "page_type", "placement", "device")
    end
    render json: payload
  end
end
