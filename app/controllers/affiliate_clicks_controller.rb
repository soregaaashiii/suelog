class AffiliateClicksController < ApplicationController
  def create
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    context = AffiliateClicks::Destination.decode(params[:token].to_s)
    destination = AffiliateClicks::Destination.resolve(context)
    return head :not_found unless destination
    event = AffiliateClicks::Recorder.call(destination: destination, context: context, request: request, cookies: cookies)
    return head :no_content unless event.forwarded?
    if event.exposure_uid && event.classification == "estimated_valid"
      exposure = AdExposure.find_by(uid: event.exposure_uid)
      token = Rails.application.message_verifier("product-ad-event").generate(exposure.uid, expires_in: 5.minutes, purpose: "event")
      ProductAds::Events.record(token: token, kind: "click", request: request, cookies: cookies, trusted_click: true)
    end
    product = AdProduct.find_by(id: event.ad_product_id) if event.ad_product_id
    if request.post?
      render json: { destination: event.destination, eligible: event.classification == "estimated_valid", dimensions: {
        advertiser: event.advertiser, shop_id: event.shop_id, page_path: event.page_path, placement: event.placement,
        affiliate_ad_id: event.affiliate_ad_id, ad_product_id: event.ad_product_id, event_id: event.event_id, ec_site: product&.provider == "yahoo" ? "yahoo" : (product ? "rakuten" : nil), asp: product&.provider == "yahoo" ? "valuecommerce" : (product ? "linkshare" : nil) } }
    else
      redirect_to event.destination, allow_other_host: true
    end
  end
end
