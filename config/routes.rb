Rails.application.routes.draw do
  # Reveal health status on /up
  get "up" => "rails/health#show", as: :rails_health_check

  # turbo-rails8 pushes marketplace projects and enquiries here. Authenticated
  # by HMAC, not by a broker JWT. The URL is whatever is stored as
  # realtoriq.webhook_url on the turbo side.
  post "turbo/events", to: "turbo/events#create"
  get "turbo/share_links/:token", to: "turbo/share_links#show"

  # Meta calls the webhook and the callback. No broker JWT.
  # /facebook/start is the installed app's handoff. The ticket is the only
  # credential, and the browser still has no RealtorIQ session.
  get "facebook/callback", to: "facebook/callback#show", as: :facebook_callback
  get "facebook/start", to: "facebook/start#show"
  get "facebook/webhook", to: "facebook/webhooks#verify"
  post "facebook/webhook", to: "facebook/webhooks#receive"

  # Active Storage mounts its own direct-upload endpoint. It sits outside our
  # JWT auth and enforces none of the per-purpose size or type rules, so anyone
  # able to fetch a CSRF token could mint upload tickets against our storage.
  # Shadowed here — declared before the engine's routes, so this wins — leaving
  # /api/v1/uploads as the only way to get one.
  #
  # The routes *underneath* it stay: the client still PUTs the file to the disk
  # or S3 service URL, and blobs still serve through the usual paths.
  match "/rails/active_storage/direct_uploads",
    to: ->(_env) {
      [ 404,
        { "content-type" => "application/json" },
        [ { error: { code: "not_found", message: "Not found" } }.to_json ] ]
    },
    via: :all

  namespace :admin do
    root to: "dashboard#show"

    resource :session, only: %i[new create destroy]

    resources :firms, param: :slug do
      member do
        patch :activate
        patch :suspend
        patch :lift
      end

      scope module: :firms do
        resources :facebook_pages, only: [] do
          member { delete :release }
        end

        resources :contact_channels, only: %i[update] do
          member do
            post :send_code
            patch :mark_verified
            patch :reset
          end
        end

        resources :subscriptions, only: %i[create] do
          member do
            patch :renew
            patch :cancel
          end
        end
      end
    end

    resources :reports, only: %i[index show] do
      member do
        patch :mark_in_review
        patch :dismiss
        post :warn
      end
    end

    resources :warnings, only: [] do
      member { patch :withdraw }
    end

    resources :plans, except: %i[show]

    resources :applications, only: %i[index show edit update], param: :reference do
      member do
        post :reject
        get "files/:slot", action: :file, as: :file,
          constraints: { slot: /visiting_card|rera_certificate|acceptance_pdf/ }
      end
    end

    # Skills & Trainings. No show: the edit screen is the detail screen, and
    # what a broker sees comes from the API.
    resources :trainings, except: %i[show] do
      member do
        patch :activate
        patch :archive
      end
    end

    namespace :masters do
      resources :cities, param: :slug, except: %i[show]
      resources :localities, except: %i[show]
      # Builders are addressed by id: firm-owned ones can share a slug with the
      # global list, so a slug no longer identifies a single row.
      resources :builders, except: %i[show]
      resources :typologies, except: %i[show] do
        collection do
          get :review
          post :remap
        end
        member do
          post :merge
        end
      end
      resources :lead_sources, except: %i[show]
      resources :lead_statuses, except: %i[show]
      resources :property_types, except: %i[show]
    end
  end

  # The broker API. Versioned from the first commit so the React app never has
  # to guess which shape it is talking to.
  namespace :api do
    namespace :v1 do
      post   "auth/otp",     to: "auth#request_code"
      post   "auth/verify",  to: "auth#verify"
      post   "auth/refresh", to: "auth#refresh"
      delete "auth/session", to: "auth#sign_out"

      get "me",        to: "me#show"
      get "reference", to: "reference#index"

      # Websites post leads here. The key in Authorization picks the firm.
      # These actions do not use a broker JWT.
      post "inbound/:channel/projects", to: "inbound_leads#create", defaults: { kind: "projects" }
      post "inbound/:channel/properties", to: "inbound_leads#create", defaults: { kind: "properties" }
      get "inbound_credentials", to: "inbound_credentials#show"
      post "inbound_credentials/rotate", to: "inbound_credentials#rotate"

      namespace :facebook do
        get "integration", to: "integration#show"
        post "connect", to: "connect#create"
        get "connect/:attempt_id", to: "connect#show"
        post "connections", to: "connections#create"
        delete "connection", to: "connection#destroy"
        post "connection/health_check", to: "connection#health_check"
        post "pages/:id/subscribe", to: "pages#subscribe"
        delete "pages/:id/subscribe", to: "pages#unsubscribe"
        post "pages/:id/sync_forms", to: "pages#sync_forms"
        post "pages/:id/forms", to: "forms#create"
        get "forms/:id", to: "forms#show"
        patch "forms/:id", to: "forms#update"
        get "imports", to: "imports#index"
        post "imports/retry_failed", to: "imports#retry_failed"
        post "imports/:id/retry", to: "imports#retry"
      end

      resources :notifications, only: %i[index] do
        collection do
          get :unread_count
          post :mark_all_read
          post :test
        end
        member { patch :read }
      end

      get    "push_subscriptions", to: "push_subscriptions#show"
      post   "push_subscriptions", to: "push_subscriptions#create"
      delete "push_subscriptions", to: "push_subscriptions#destroy"
      get    "push_subscriptions/vapid_public_key", to: "push_subscriptions#vapid_public_key"

      resources :users, only: %i[index create show update] do
        resources :managers, only: %i[create destroy], controller: "user_managers",
          param: :manager_id
      end
      # The home screen. One request rather than six, and scoped to the caller:
      # an agent gets no money block at all.
      get "dashboard", to: "dashboard#show"
      # The super admin's curated list. Anyone else gets 404.
      get "match_digest", to: "match_digests#show"

      # Grouped reads over leads and bookings. No tables of their own.
      # Bookings and revenue are manager-only; the lead reports are not.
      get "reports/source_status", to: "reports#source_status"
      get "reports/dead_leads", to: "reports#dead_leads"
      get "reports/bookings", to: "reports#bookings"
      get "reports/revenue", to: "reports#revenue"
      get "reports/assignees", to: "reports#assignees"

      # A calling list, not a lead. Managers can hard-delete rows; see PROJECT_THEORY §13.
      resources :prospects, only: %i[index update destroy] do
        collection do
          get :import_template, to: "prospect_imports#template"
          post :import, to: "prospect_imports#create"
          get :backup
          post :clear
        end
        member do
          get :mobile
          post :move_to_following
        end
        resources :followups, only: %i[create], controller: "prospect_followups"
      end

      # No destroy: the design has no delete. `Dead` is the terminal state, and
      # it carries a reason so the dead-leads report can explain itself.
      resources :leads, only: %i[index create show update] do
        collection do
          get :import_template, to: "lead_imports#template"
          post :import, to: "lead_imports#create"
        end

        member do
          post :status
          post :matches
        end

        # Flat controller names on purpose — an Api::V1::Leads module would
        # shadow the top-level Leads:: service namespace.
        resources :activities, only: %i[index create], controller: "lead_activities"
        resources :followups, only: %i[index create], controller: "lead_followups"
        resources :visits, only: %i[index create update], controller: "lead_visits"
        resources :projects, only: %i[create destroy], controller: "lead_projects"
        resources :properties, only: %i[create destroy], controller: "lead_properties"
        resources :visit_passes, only: %i[create], controller: "lead_visit_passes" do
          member { post :refresh }
        end
      end

      # Skills & Trainings. Read-only for brokers; ops publish from /admin.
      # The note is singular: one per broker per training, saved in place.
      resources :trainings, only: %i[index show] do
        resource :note, only: %i[update], controller: "training_notes"
      end

      resources :uploads, only: %i[create]

      # Inventory. No destroy anywhere: archiving is a status change.
      resources :builders, only: %i[index create]

      resources :projects, only: %i[index create show update] do
        # Typeahead. A collection route, so Rails matches it before :id and
        # "search" is never looked up as a project.
        collection { get :search }

        member do
          get :visitors
          get :marketplace_leads
          get :mapped_customers
          post :share_link
          post "creatives/:creative_id/personalised", action: :personalised_creative
          post "microsite_kit", action: :create_microsite_kit
          get "microsite_kit", action: :show_microsite_kit
          post :lead_matches
          patch :portal_codes
          # Photos live on the detail screen, not the create form.
          post   "photos", to: "projects#add_photos"
          delete "photos/:photo_id", to: "projects#remove_photo", as: :photo
        end
      end

      resources :brokers, only: :show do
        member do
          get :listings
          post :block
          delete :block, action: :unblock
          post :reports
        end
      end

      get "settings/blocked_brokers", to: "broker_settings#blocked"
      get "settings/hidden_listings", to: "broker_settings#hidden"

      resources :properties, only: %i[index create show update] do
        # Directory of other firms' shared listings. A collection route, so
        # "marketplace" is never looked up as a property id.
        collection do
          get :marketplace, action: :marketplace_index, as: :marketplace_index
        end

        member do
          get :visitors
          get :mapped_customers
          get :marketplace
          post :hide
          delete :hide, action: :unhide
          post :lead_matches
          patch :portal_codes
          post   "photos", to: "properties#add_photos"
          delete "photos/:photo_id", to: "properties#remove_photo", as: :photo
        end
      end

      # Bookings and the money against them. Managers and super admins only —
      # these are commission records.
      # MahaRERA Form 6. Same roles. GET settings answers for every firm
      # (`available` says whether the city is in Maharashtra); the other
      # actions are 403 form6_unavailable outside Maharashtra.
      get "form6/settings", to: "form6#show"
      patch "form6/settings", to: "form6#update"
      get "form6/preview", to: "form6#preview"
      get "form6/download", to: "form6#download"

      resources :bookings, only: %i[index create show update] do
        member { post :cancel }

        resources :documents, only: %i[create destroy], controller: "booking_documents"
        resources :invoices, only: %i[index create]
        resources :collections, only: %i[index create]
      end

      scope :firm do
        resource :website, only: %i[show update], controller: "firm_website"
        resources :contact_channels, only: %i[index] do
          member do
            post :request_code
            post :verify
          end
        end
      end
    end
  end

  # Public registration. Outside the firm-host constraint, so a firm site 404s it.
  get "/self-signup", to: "onboarding/applications#show", as: :registration
  post "/self-signup", to: "onboarding/applications#submit"
  get "/self-signup/submitted", to: "onboarding/applications#submitted", as: :registration_submitted
  get "/self-signup/localities", to: "onboarding/applications#localities", as: :registration_localities
  post "/self-signup/verifications/:kind/send", to: "onboarding/verifications#send_code",
    as: :registration_send_code, constraints: { kind: /mobile|whatsapp|email/ }
  post "/self-signup/verifications/:kind/verify", to: "onboarding/verifications#verify_code",
    as: :registration_verify_code, constraints: { kind: /mobile|whatsapp|email/ }
  post "/self-signup/verifications/:kind/change", to: "onboarding/verifications#change",
    as: :registration_change_contact, constraints: { kind: /mobile|whatsapp|email/ }
  get "/register", to: redirect("/self-signup")
  get "/register/submitted", to: redirect("/self-signup/submitted")
  get "/legal/:kind(/:version)", to: "legal#show", as: :legal,
    constraints: { kind: /terms|privacy/, version: /\d+\.\d+/ }

  # A brochure this firm uploaded. Marketplace brochures are served by LaunchIQ.
  get "/realtoriq/brochures/:code", to: "realtoriq/brochures#show",
    as: :realtoriq_brochure,
    constraints: { code: /p-[a-hj-np-z2-9]{6}/i }

  constraints Sites::HostConstraint do
    segment = /[a-z0-9]+(?:-[a-z0-9]+)*/i
    get "/", to: "sites/pages#home"
    get "/projects/:code/:slug", to: "sites/pages#project", constraints: { code: segment, slug: segment }
    get "/projects/:code", to: "sites/pages#project", constraints: { code: segment }
    get "/properties/:code/:slug", to: "sites/pages#property", constraints: { code: segment, slug: segment }
    get "/properties/:code", to: "sites/pages#property", constraints: { code: segment }
    post "/enquiries", to: "sites/enquiries#create"
  end

  root to: redirect("/admin")
end
