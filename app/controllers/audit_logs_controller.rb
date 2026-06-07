class AuditLogsController < ApplicationController
  before_action :require_admin

  AUDITED_TYPES = %w[Employee Payroll Deduction DailyTimeRecord].freeze

  def index
    scope = PaperTrail::Version.order(created_at: :desc)
    scope = scope.where(item_type: params[:item_type]) if params[:item_type].present?
    scope = scope.where(event: params[:event]) if params[:event].present?

    @pagy, @versions = pagy(scope, items: 50)

    # Preload acting users (whodunnit stores the user id as a string) to avoid N+1.
    ids = @versions.map(&:whodunnit).compact.uniq
    @actors = User.where(id: ids).index_by { |u| u.id.to_s }
  end
end
