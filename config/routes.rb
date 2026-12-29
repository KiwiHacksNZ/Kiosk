Rails.application.routes.draw do
  root "kiosks#index"

  resources :kiosks do
    member do
      get :live
      get :settings, action: :edit_settings
      patch :settings, action: :update_settings
      patch :mode
      patch :level
      patch :preset, action: :assign_preset
      post :code
      post :command
      delete :enrolment, action: :unenroll
      delete :overrides, action: :reset_overrides
      get "captures/:quality", action: :capture, as: :capture, constraints: { quality: /preview|full/ }
      get :camera
      get :camera_frame
    end
  end
  # Acts on every kiosk the person operates, or on one group of them.
  patch "fleet/mode", to: "fleet#mode", as: :fleet_mode
  post "fleet/command", to: "fleet#command", as: :fleet_command

  resources :groups, only: %i[index show create update destroy] do
    member do
      patch :settings, action: :update_settings
      patch :preset, action: :assign_preset
      delete :overrides, action: :reset_overrides
    end
  end

  resource :defaults, only: %i[show update]
  resources :presets, except: :show
  resources :screens, except: :show
  resources :staff_keys, path: "staff-keys", only: %i[index create destroy] do
    post :export, on: :member
    post :write, on: :collection
  end
  resources :users, only: %i[index update destroy] do
    resources :memberships, only: %i[create destroy]
  end
  get "activity", to: "activity#index", as: :activity
  get "installer", to: "installer#show", as: :installer

  # Sign-in
  get "sign-in", to: "sessions#new", as: :sign_in
  match "auth/kiwihacks/callback", to: "sessions#create", via: %i[get post]
  delete "sign-out", to: "sessions#destroy", as: :sign_out
  post "dev-sign-in", to: "sessions#development", as: :development_sign_in if Rails.env.local?

  # What a machine fetches while it is being set up. Public, and holds no secrets.
  get "install", to: "installer#script", as: :install_script
  get "install/agent.tar.gz", to: "installer#agent", as: :install_agent

  # Kiosks themselves
  namespace :device do
    post "enroll", to: "enrolments#create"
    post "captures/:quality", to: "captures#create", constraints: { quality: /preview|full/ }
    post "camera_frame", to: "captures#camera_frame"
    delete "camera_frame", to: "captures#camera_stopped"
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
