defmodule LivestokOsWeb.Router do
  use LivestokOsWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
    plug LivestokOsWeb.Plugs.ClientApp
  end

  pipeline :authenticated do
    plug LivestokOsWeb.Plugs.AuthPipeline
  end

  pipeline :farm_scoped do
    plug LivestokOsWeb.Plugs.FarmScope
  end

  pipeline :platform_admin do
    plug LivestokOsWeb.Plugs.PlatformAdmin
  end

  pipeline :rate_limit_auth do
    plug LivestokOsWeb.Plugs.RateLimiter,
      limit: 10,
      window_seconds: 60,
      key: :ip
  end

  pipeline :rate_limit_ingest do
    plug LivestokOsWeb.Plugs.RateLimiter,
      limit: 300,
      window_seconds: 60,
      key: :ip
  end

  # Public health check — no auth required.
  scope "/api", LivestokOsWeb do
    pipe_through :api

    get "/health", HealthController, :show
  end

  # Public endpoints — no JWT required (auth/register, LoRaWAN gateway ingest).
  # Rate limited to prevent brute-force and ingestion abuse.
  scope "/api", LivestokOsWeb do
    pipe_through [:api, :rate_limit_auth]

    post "/register", AuthController, :register
    post "/login", AuthController, :login
  end

  scope "/api", LivestokOsWeb do
    pipe_through [:api, :rate_limit_ingest]

    # LoRaWAN gateway ingest (authenticated via gateway_eui, not JWT)
    post "/lorawan/ingest", LorawanController, :ingest
  end

  # Protected + Farm-scoped endpoints
  scope "/api", LivestokOsWeb do
    pipe_through [:api, :authenticated, :farm_scoped]

    # Animals / Cows
    get "/animals", CowController, :index
    post "/animals", CowController, :create
    get "/animals/:id", CowController, :show
    put "/animals/:id", CowController, :update
    delete "/animals/:id", CowController, :delete

    # Inventory
    resources "/farms", FarmController, except: [:new, :edit]
    get "/cows/locations", DigitalTwinController, :locations
    resources "/cows", CowController, except: [:new, :edit]
    post "/cows/:id/analyze", CowController, :analyze
    resources "/devices", DeviceController, except: [:new, :edit]

    # Device lifecycle (chip integration): bind/unbind to animals,
    # retire (soft-delete), audit history
    post "/devices/:id/bind", DeviceController, :bind
    post "/devices/:id/unbind", DeviceController, :unbind
    post "/devices/:id/retire", DeviceController, :retire
    post "/devices/:id/reactivate", DeviceController, :reactivate
    get "/devices/:id/events", DeviceController, :events

    # Chip scans (RFID/NFC/QR readers — parlor race, gates, PWA tap)
    post "/scans", ScanController, :create
    get "/scans", ScanController, :index

    # Field diary (farmer observations — sync from PWA outbox)
    get "/diary_entries", DiaryEntryController, :index
    post "/diary_entries", DiaryEntryController, :create
    post "/diary_entries/sync", DiaryEntryController, :sync

    # Telemetry
    resources "/sensor_readings", SensorReadingController, except: [:new, :edit]
    post "/telemetry/ingest", TelemetryController, :ingest
    post "/telemetry/ingest/batch", TelemetryController, :ingest_batch
    get "/telemetry/summary", TelemetryController, :summary

    # Operations
    resources "/grazing_events", GrazingEventController, except: [:new, :edit]
    resources "/alerts", AlertController, only: [:index, :update]

    # Stage 5: Reproduction / dairy (all grazing modes — not feature-gated)
    get "/breeding_records", ReproductionController, :index_breeding
    post "/breeding_records", ReproductionController, :create_breeding
    put "/breeding_records/:id", ReproductionController, :update_breeding
    post "/breeding_records/:id/confirm", ReproductionController, :confirm_breeding
    get "/gestations", ReproductionController, :index_gestations
    get "/lactation_records", ReproductionController, :index_lactation
    post "/lactation_records", ReproductionController, :create_lactation
    get "/lactation_records/summary", ReproductionController, :lactation_summary
    get "/dry_off_schedules", ReproductionController, :index_dry_off
    post "/dry_off_schedules", ReproductionController, :create_dry_off
    get "/calving_events", ReproductionController, :index_calving
    post "/calving_events", ReproductionController, :create_calving

    # Livestock AI worker (agentic — reads AND acts through audited tools)
    post "/agent/messages", AgentController, :send_message
    get "/agent/actions", AgentController, :actions
    get "/agent/facts", AgentController, :list_facts
    post "/agent/facts", AgentController, :create_fact
    delete "/agent/facts/:id", AgentController, :delete_fact
    get "/agent/tools", AgentController, :tools

    # Stage 6: AI vet consult (multi-turn, non-streaming JSON)
    post "/consult/sessions", ConsultController, :create_session
    post "/consult/sessions/:session_id/messages", ConsultController, :send_message
    get "/consult/sessions/:session_id/history", ConsultController, :history

    # Digital Twin (per-cow)
    get "/cows/:cow_id/twin", DigitalTwinController, :show
    get "/cows/:cow_id/behavior", DigitalTwinController, :behavior_history
    get "/cows/:cow_id/state_logs", DigitalTwinController, :state_logs
    get "/digital_twins/active", DigitalTwinController, :active

    # Satellite History
    get "/satellite/probe", SatelliteController, :probe
    get "/satellite/records", SatelliteController, :index
    get "/satellite/ndvi", SatelliteController, :ndvi_series
    get "/satellite/gallery", SatelliteController, :gallery
    post "/satellite/capture", SatelliteController, :capture

    # Zero Grazing / Indoor module
    resources "/feed_events", FeedEventController, except: [:new, :edit]
    resources "/biogas_records", BiogasRecordController, except: [:new, :edit]
    resources "/inhibitor_doses", InhibitorDoseController, except: [:new, :edit]

    # Infrastructure (geofences / virtual fences)
    resources "/geofences", GeofenceController, except: [:new, :edit]
    get "/geofence_events", GeofenceEventController, :index

    # Paddock dashboard (NDVI health, rotation, live map)
    get "/paddocks/overview", PaddockController, :overview
    post "/paddocks/refresh_ndvi", PaddockController, :refresh_ndvi
    post "/paddocks/:id/rotate", PaddockController, :rotate
    post "/paddocks/:id/assign", PaddockController, :assign

    # Virtual-fence deterrent commands (collar firmware polling — LoRaWAN uplink-only)
    get "/farms/:farm_id/cows/:cow_id/pending_deterrent_commands",
        DeterrentCommandController,
        :pending

    post "/farms/:farm_id/cows/:cow_id/deterrent_commands/:id/acknowledge",
         DeterrentCommandController,
         :acknowledge

    # Stage 4C: Digital Passport per animal (generated on request)
    get "/farms/:farm_id/cows/:cow_id/digital_passport",
        DigitalPassportController,
        :show
  end

  # Platform admin — livestock administration frontend (`:5174` / admin domain).
  # Requires `super_admin`; not farm-scoped (optional `?farm_id=` for per-farm ops).
  scope "/api/admin", LivestokOsWeb do
    pipe_through [:api, :authenticated, :platform_admin]

    get "/farms", AdminController, :list_farms
    get "/farms/:farm_id", AdminController, :show_farm
    get "/devices", AdminController, :list_devices
    get "/users", AdminController, :list_users
    get "/users/summary", AdminController, :users_summary
    get "/agent_actions", AdminController, :list_agent_actions

    get "/gateways", AdminController, :list_gateways
    post "/gateways", AdminController, :provision_gateway
    post "/gateways/:id/rotate_token", AdminController, :rotate_gateway_token
    get "/farms/:farm_id/ledger", AdminController, :ledger
    delete "/cows/:cow_id/history", AdminController, :reset_cow_history
    delete "/farms/:farm_id/telemetry", AdminController, :reset_farm_telemetry

    get "/ai/confirmed_cases", AdminAiController, :list_confirmed_cases
    post "/ai/confirmed_cases/:id/revoke", AdminAiController, :revoke_confirmed_case
    get "/ai/research_articles", AdminAiController, :list_research_articles
    get "/ai/research/ingestion_status", AdminAiController, :ingestion_status
    post "/ai/research/trigger_ingestion", AdminAiController, :trigger_ingestion

    get "/research/articles", AdminResearchController, :list_articles
    get "/research/articles/:id", AdminResearchController, :show_article
    get "/research/status", AdminResearchController, :status
    post "/research/run_automatic", AdminResearchController, :run_automatic
    post "/research/run_gap_scan", AdminResearchController, :run_gap_scan
    post "/research/run_manual", AdminResearchController, :run_manual
    get "/ai/usage_summary", AdminAiController, :usage_summary
    get "/ai/llm_status", AdminAiController, :llm_status

    get "/devices/summary", AdminController, :devices_summary
    get "/ndvi/summary", AdminController, :ndvi_summary
    post "/analyst/analyze", AdminAiController, :analyze

    get "/billing/summary", AdminBillingController, :summary
    get "/billing/accounts", AdminBillingController, :list_accounts
    get "/billing/accounts/:farm_id", AdminBillingController, :show_account
    get "/billing/accounts/:farm_id/invoices", AdminBillingController, :list_invoices

    get "/support/summary", AdminSupportController, :summary
    get "/support/tickets", AdminSupportController, :list_tickets
    get "/support/tickets/:id", AdminSupportController, :show_ticket
    post "/support/tickets/:id/messages", AdminSupportController, :add_message
    patch "/support/tickets/:id", AdminSupportController, :update_ticket
  end
end
