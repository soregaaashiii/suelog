module ProductAdHttpStub
  def with_product_http(response)
    original = ProductAds::Http.method(:request)
    replacement = response.respond_to?(:call) ? response : ->(*) { response }
    ProductAds::Http.define_singleton_method(:request) { |*args, **kwargs| replacement.call(*args, **kwargs) }
    yield
  ensure
    ProductAds::Http.define_singleton_method(:request, original)
  end
end
