# config/routes.rb
Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token
  resources :users
  resources :companies
  resources :pending_deductions, only: %i[create destroy] do
    member { patch :cancel }
  end
  resources :employee_deductions, only: %i[create update destroy]
  resources :cash_advances, only: %i[create edit update destroy] do
    member { patch :cancel; patch :pause; patch :resume; patch :skip }
  end
  resources :shifts
  resources :leave_types
  resources :payment_methods
  resources :pay_multipliers
  resources :holidays
  root "dashboard#index"
  resources :gov_deduction_brackets
  resources :employees do
    collection do
      patch :bulk_update
    end
    member do
      patch :update_statutory
      patch :restore
    end
  end
  get    "deductions_worksheet",       to: "deduction_worksheets#show"
  delete "deductions_worksheet/reset", to: "deduction_worksheets#reset", as: :reset_deductions_worksheet
  get "attendance_report", to: "reports#attendance"
  get "thirteenth_month_report", to: "reports#thirteenth_month"
  get "remittance_report", to: "reports#remittance"
  get "roadmap", to: "roadmap#show"
  get "manual", to: "manual#show"
  get "audit_log", to: "audit_logs#index"
  get "audit_log/:item_type/:item_id", to: "audit_logs#show", as: :record_audit_log
  resources :daily_time_records do
    collection do
      post :import_file   # /daily_time_records/import_file
      post :import_google # /daily_time_records/import_google
    end
    member do
      # Manual per-day pay override, set and removed from the payslip breakdown.
      # Separate from #update so the override can never be set as a side effect of
      # an ordinary attendance edit.
      patch  :override
      delete :override, action: :remove_override
    end
  end

  resources :holidays
  resources :payrolls do
    member do
      # Re-run generation for just this payroll's employee and period, rather than
      # the whole company batch. The record is replaced, so this redirects to the
      # new one.
      post :regenerate
    end
    collection do
      post :generate
      get :bulk_print
      get :download_summary
    end
  end
  resources :deductions do
    member do
      patch :toggle_status
    end
  end


  # Example of other resources if needed
  # resources :payrolls
  # resources :deductions
end
