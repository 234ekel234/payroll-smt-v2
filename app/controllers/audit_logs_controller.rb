class AuditLogsController < ApplicationController
  before_action :require_admin

  AUDITED_TYPES = %w[Employee Payroll Deduction DailyTimeRecord].freeze

  def index
    scope = PaperTrail::Version.order(created_at: :desc)
    scope = scope.where(item_type: params[:item_type]) if params[:item_type].present?
    scope = scope.where(event: params[:event]) if params[:event].present?
    scope = scope.where(whodunnit: params[:whodunnit]) if params[:whodunnit].present?
    scope = scope.where("versions.created_at >= ?", parse_date(params[:date_from]).beginning_of_day) if parse_date(params[:date_from])
    scope = scope.where("versions.created_at <= ?", parse_date(params[:date_to]).end_of_day) if parse_date(params[:date_to])

    @pagy, @versions = pagy(scope, limit: 50)
    @actors = preload_actors(@versions)

    # Users who have actually made audited changes — drives the "who" filter.
    actor_ids = PaperTrail::Version.where.not(whodunnit: nil).distinct.pluck(:whodunnit)
    @actor_options = User.where(id: actor_ids).order(:name)
  end

  # Full change history for a single record (e.g. one Employee or Payroll),
  # linked from that record's show page.
  def show
    item_type = params[:item_type]
    redirect_to(audit_log_path, alert: "Unknown record type.") and return unless AUDITED_TYPES.include?(item_type)

    scope = PaperTrail::Version.where(item_type: item_type, item_id: params[:item_id])
                              .order(created_at: :desc)
    @pagy, @versions = pagy(scope, limit: 50)
    @actors = preload_actors(@versions)

    @item_type = item_type
    @item_id   = params[:item_id]
    @record    = item_type.constantize.find_by(id: @item_id) # nil if since destroyed
  end

  private

  # Preload acting users (whodunnit stores the user id as a string) to avoid N+1.
  def preload_actors(versions)
    ids = versions.map(&:whodunnit).compact.uniq
    User.where(id: ids).index_by { |u| u.id.to_s }
  end

  def parse_date(value)
    return nil if value.blank?

    Date.iso8601(value.to_s)
  rescue ArgumentError, Date::Error
    nil
  end
end
