require "application_system_test_case"

class PublicToolsTest < ApplicationSystemTestCase
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    @shop = Shop.create!(name: "保存して確認する店舗", genre: "カフェ", address: "大阪府吹田市", last_confirmed_on: Date.current,
      approved: true, smoking_area: :all_smoking, smoking_type: :both_ok)
  end

  test "saved shops and history use browser identifiers and recheck publication on every open" do
    visit shop_path(@shop)
    click_button "店舗を保存"
    assert_button "保存済み（解除）"
    visit saved_shops_path
    assert_link @shop.name
    click_button "最近見た店舗"
    assert_link @shop.name
    stored = page.evaluate_script('JSON.parse(localStorage.getItem("suelog.visit-memory.v1"))')
    assert_equal ["at", "id"], stored.fetch("favorites").first.keys.sort
    @shop.update_columns(on_hold: true)
    visit saved_shops_path
    assert_text "表示できる店舗はありません。"
    assert_no_link @shop.name
    click_button "このブラウザの保存情報を削除"
    assert_text "このブラウザの保存情報を削除しました。"
  end

  test "search conditions are saved without account or extra search steps" do
    visit "/?q=保存して確認する店舗"
    click_button "検索条件を保存"
    assert_text "検索条件をこのブラウザに保存しました。"
    visit saved_shops_path
    click_button "保存した検索条件"
    assert_selector 'a[href*="q="]', text: /検索条件を開く/
  end

  test "the installed worker stores only a generic notice without shop information" do
    visit shop_path(@shop)
    ready = page.evaluate_async_script(<<~JS)
      const done = arguments[0];
      navigator.serviceWorker.ready.then(() => {
        if (navigator.serviceWorker.controller) done(true);
        else navigator.serviceWorker.addEventListener("controllerchange", () => done(true), { once: true });
      }).catch(() => done(false));
    JS
    assert ready
    cached = page.evaluate_async_script(<<~JS)
      const done = arguments[0];
      caches.open("suelog-offline-v1").then(async cache => {
        const keys = await cache.keys(); const response = await cache.match("/offline.html");
        done({ paths: keys.map(key => new URL(key.url).pathname), text: await response.text() });
      });
    JS
    assert_equal ["/offline.html"], cached.fetch("paths")
    assert_includes cached.fetch("text"), "通信できません"
    assert_not_includes cached.fetch("text"), @shop.name
  end
end
