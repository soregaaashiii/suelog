# /Users/kawamuratakuya/dev/suelog/config/routes.rb
Rails.application.routes.draw do
  get "genre_choices", to: "genre_choices#index"
  get "area_choices", to: "area_choices#index"
  match "affiliate_clicks", to: "affiliate_clicks#create", via: [:get, :post], as: :affiliate_click
  post "product_ads/serve", to: "product_ads#show"
  post "product_ads/events", to: "product_ads#events"
  constraints(host: /(?:.+\.)?onrender\.com\z/) do
    get "/", to: redirect("https://suelog.jp", status: 301)

    match "*path",
          to: redirect(status: 301) { |params, _req| "https://suelog.jp/#{params[:path]}" },
          via: :all
  end

  get "guide/smoking", to: "visitor_guides#show", defaults: { language: "ja" }, as: :smoking_guide
  get "en/guide/smoking", to: "visitor_guides#show", defaults: { language: "en" }, as: :english_smoking_guide
  root "home#index"
  get "statistics", to: "statistics#index", as: :statistics
  get "saved", to: "saved_shops#index", as: :saved_shops
  post "saved/shops", to: "saved_shops#shops", as: :saved_shop_records
  get "manifest.json", to: "pwa#manifest", defaults: { format: :json }
  get "service-worker.js", to: "pwa#service_worker", defaults: { format: :js }
  get "widgets", to: "widgets#index", as: :widgets
  get "embed/shops/:id", to: "embeds#shop", as: :embed_shop, constraints: { id: /[1-9][0-9]{0,17}/ }
  get "embed/areas/:slug", to: "embeds#area", as: :embed_area
  get "embed/search", to: "embeds#search", as: :embed_search
  get ":market/smoking/paper", to: "shop_discovery#show", constraints: { market: /umeda|namba/ }
  get "areas/osaka/smoking/paper", to: "shop_discovery#show"
  get "chains/:chain", to: "shop_discovery#show"
  get "stations/:slug/:discovery_kind/:filter", to: "shop_discovery#show", constraints: { discovery_kind: /equipment|hours|budget|chain/ }
  get "areas/:slug/genre/:genre_facet/:discovery_kind/:filter", to: "shop_discovery#show", constraints: { discovery_kind: /equipment|hours|budget/ }
  get "stations/:slug/genre/:genre_facet/:discovery_kind/:filter", to: "shop_discovery#show", constraints: { discovery_kind: /equipment|hours|budget/ }
  get "areas/:slug/:discovery_kind/:filter", to: "shop_discovery#show", constraints: { discovery_kind: /equipment|hours|budget|chain/ }
  get ":market/:discovery_kind/:filter", to: "shop_discovery#show", constraints: { market: /umeda|namba/, discovery_kind: /equipment|hours|budget|chain/ }
  get "areas", to: "geographies#index", as: :geographic_directory
  get "areas/:slug/genre/:genre_facet/smoking/:smoking_facet", to: "geographies#show", defaults: { geographic_kind: "region" }
  get "stations/:slug/genre/:genre_facet/smoking/:smoking_facet", to: "geographies#show", defaults: { geographic_kind: "station" }
  get "areas/:slug/:facet_kind/:facet", to: "geographies#show", constraints: { facet_kind: /genre|smoking/ }, defaults: { geographic_kind: "region" }
  get "stations/:slug/:facet_kind/:facet", to: "geographies#show", constraints: { facet_kind: /genre|smoking/ }, defaults: { geographic_kind: "station" }
  get "areas/:slug", to: "geographies#show", as: :geographic_region, defaults: { geographic_kind: "region" }
  get "stations/:slug", to: "geographies#show", as: :geographic_station, defaults: { geographic_kind: "station" }
  get "sitemap.xml", to: "sitemaps#index", as: :sitemap, format: false
  get "sitemaps/pages/:bucket.xml", to: "sitemaps#pages", constraints: { bucket: /[1-9][0-9]*/ }, format: false
  get "sitemaps/geographic-facets/:bucket.xml", to: "sitemaps#facets", constraints: { bucket: /[1-9][0-9]*/ }, format: false
  get "sitemaps/geographic-facets.xml", to: "sitemaps#facets", format: false
  get "sitemaps/pages.xml", to: "sitemaps#pages", format: false
  get "sitemaps/:kind/:bucket.xml", to: "sitemaps#records", format: false,
      constraints: { kind: /shops|articles/, bucket: /[0-9]{1,8}/ }
  get "shops/:id/photos", to: "shops#refine_section", defaults: { section: "photos" }
  get "shops/:id/reviews", to: "shops#refine_section", defaults: { section: "reviews" }
  get "shops/:id/access", to: "shops#refine_section", defaults: { section: "access" }
  get "shops/:id/booking", to: "shops#refine_section", defaults: { section: "booking" }
  get "shops/:id/reviews/new", to: "shops#refine_section", defaults: { section: "review-form" }


  get "map", to: "maps#index"
  get "map/affiliate_clicks", to: "maps#index", as: :map_affiliate_clicks

  # 固定ページ
  get "terms", to: "static_pages#terms", as: :terms
  get "privacy", to: "static_pages#privacy", as: :privacy

  # お問い合わせ
  get "contact", to: "contact_messages#new", as: :new_contact_message
  post "contact", to: "contact_messages#create", as: :contact_messages
  get "contact/done", to: "contact_messages#done", as: :done_contact_messages

  # 記事
  resources :articles, only: [ :index, :show ] do
    member do
      get :track_shop_click
    end
  end

  # Area landing / filtered pages
  get "umeda",
      to: "home#index",
      as: :umeda,
      defaults: { area: "umeda" }

  get "umeda/smoking(/:smoking_area)",
      to: "home#index",
      as: :umeda_smoking,
      defaults: { area: "umeda" }

  get "umeda/genre(/:genre)",
      to: "home#index",
      as: :umeda_genre,
      defaults: { area: "umeda" }

  # 駅ページSEO用（梅田）
  get "umeda/station/:station",
      to: "home#index",
      as: :umeda_station,
      defaults: { area: "umeda" }

  get "namba",
      to: "home#index",
      as: :namba,
      defaults: { area: "namba" }

  get "namba/smoking(/:smoking_area)",
      to: "home#index",
      as: :namba_smoking,
      defaults: { area: "namba" }

  get "namba/genre(/:genre)",
      to: "home#index",
      as: :namba_genre,
      defaults: { area: "namba" }

  # 駅ページSEO用（難波）
  get "namba/station/:station",
      to: "home#index",
      as: :namba_station,
      defaults: { area: "namba" }

  resources :shops do
    collection { get :possible_duplicates }
    member do
      get :track_click
      post :track_click
    end

    resources :reviews, only: [ :create ]

    resources :shop_edit_requests, only: [ :new, :create ] do
      collection do
        get :done
      end
    end

    resources :shop_reports, only: [ :new, :create ] do
      collection do
        get :done
      end
    end
  end

  # 口コミ本人編集用
  resources :reviews, only: [ :edit, :update ]

  # 口コミ通報用
  resources :reviews, only: [] do
    resources :review_reports, only: [ :new, :create ] do
      collection do
        get :done
      end
    end
  end

  namespace :admin, path: "panel_8m4k" do
    resources :genre_nodes, except: [:show, :destroy] do
      collection { get :audit }
    end
    resources :area_nodes, except: [:show, :destroy]
    post "seo_pages/import", to: "seo_pages#import_csv", as: :import_seo_pages
    post "seo_pages/api", to: "seo_pages#enqueue_api", as: :enqueue_seo_api
    post "seo_pages/api/:id/resume", to: "seo_pages#resume_api", as: :resume_seo_api
    get "seo_pages/edit", to: "seo_pages#edit", as: :edit_seo_page
    patch "seo_pages/task", to: "seo_pages#update_task", as: :update_seo_page_task
    patch "seo_pages/metadata", to: "seo_pages#update_metadata", as: :update_seo_page_metadata
    get "seo_pages", to: "seo_pages#index", as: :seo_pages
    get "analytics", to: "analytics#index", as: :analytics

    # 送客一覧
    # 旧URL: /panel_8m4k/shop_clicks
    # 新URL: /panel_8m4k/shops/clicks
    # どちらも同じ shops#clicks に通す
    get "shop_clicks", to: "shops#clicks", as: :shop_clicks
    get "shops/clicks", to: "shops#clicks", as: :shops_clicks

    # この端末のPV集計除外 ON / OFF
    post "page_view_tracking/exclude", to: "page_view_settings#exclude", as: :exclude_page_view_tracking
    delete "page_view_tracking/include", to: "page_view_settings#include", as: :include_page_view_tracking

    resources :gurunavi_csv_batches, only: [:index, :new, :create, :show] do
      member do
        post :apply
        post :rollback
        post :resume
        post "rows/:row_id/review", action: :review, as: :review_row
        post "targets/:target_id/review", action: :review_target, as: :review_target
        post :rematch
        post :refresh_candidates
      end
    end

    resources :hotpepper_api_batches, only: [:index, :new, :create, :show] do
      member do
        post :apply
        post :rollback
        post :resume
        post "targets/:target_id/review", action: :review_target, as: :review_target
        post :refresh_candidates
      end
    end

    resources :shops, only: [ :index, :show, :new, :create, :edit, :update ] do
      member do
        patch :approve
        patch :reject
        patch :hold
        patch :approve_tabelog_candidate
        patch :booking_visibility
        post :search_provider_url
        patch :restore_affiliate_not_found
        patch :mark_gurunavi_not_found
        patch :mark_hotpepper_not_found
        patch :mark_tabelog_not_found
        patch :confirm_smoking_info
        patch :update_smoking_info
        patch :move_to_hold_from_smoking_check
        patch :hold_phone_check
        patch :resume_phone_check
      end

      collection do
        get :freshness
        patch :global_booking_visibility
        get :refresh_form_token
        get :holds
        get :smoking_unverified
        get :phone_check_holds
        patch :bulk_update
        post :import
      end
    end

    resource :shop_import, only: [ :new, :create ] do
      post :preview
      get "preview", to: redirect("/panel_8m4k/shop_import/new")
    end

    resources :reviews, only: [ :index, :destroy ] do
      member do
        patch :approve
        patch :reject
      end
    end

    resources :shop_edit_requests, only: [ :index, :show ] do
      member do
        patch :approve
        patch :reject
      end
    end

    resources :shop_reports, only: [ :index, :show ] do
      member do
        patch :approve
        patch :reject
        patch :resolve
      end
    end

    resources :contact_messages, only: [ :index, :show, :destroy ] do
      collection { patch :bulk_resolve }
      member do
        patch :resolve
        patch :reopen
      end
    end

    # 広告管理 ← 追加
    resources :affiliate_ads do
      member do
        post :maintain
        post :product
        patch :candidate
        post :import_conversions
      end
    end

    # 記事管理
    resources :articles do
      member do
        get :preview
        get :information_review
      end
    end

    resources :sub_admin_users
    resources :shop_verification_submissions, only: [ :index ] do
      collection do
        patch :bulk_approve
        patch :bulk_reject
      end

      member do
        patch :approve
        patch :reject
        patch :request_changes
      end
    end
  end

  namespace :sub_admin do
    root "smoking_checks#index"

    get "login", to: "sessions#new", as: :login
    post "login", to: "sessions#create"
    delete "logout", to: "sessions#destroy", as: :logout

    get "smoking_checks/submissions",
        to: "smoking_checks#submissions",
        as: :smoking_check_submissions

    resources :smoking_checks, only: [ :index, :create, :edit, :update ]
  end
end
