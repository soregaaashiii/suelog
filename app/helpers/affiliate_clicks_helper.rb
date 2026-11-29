module AffiliateClicksHelper
  def affiliate_click_url_for(source:, id:, provider: nil, digest: nil, placement: "advertisement", page: request.path)
    data = { source: source, id: id, provider: provider, digest: digest, placement: placement, page: page }
    affiliate_click_path(token: AffiliateClicks::Destination.token(data))
  end

  def affiliate_ad_click_url(url, ad: nil, exposure: nil, placement: "article_ad")
    return affiliate_click_url_for(source: "exposure", id: exposure.uid, placement: exposure.placement, page: exposure.page_key) if exposure
    url = CGI.unescapeHTML(url.to_s)
    ad ||= AffiliateAd.active.find_by(url: url)
    return affiliate_click_url_for(source: "ad", id: ad.id, placement: placement) if ad
    if @article&.persisted?
      return affiliate_click_url_for(source: "article", id: @article.id, digest: Digest::SHA256.hexdigest(url.to_s), placement: placement)
    end
    nil
  end
end
