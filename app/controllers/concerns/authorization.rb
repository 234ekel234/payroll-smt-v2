# Role-based access control (Phase B). Layered on top of Authentication, which
# guarantees Current.user is present. Controllers declare write-action guards:
#
#   before_action :require_staff, only: %i[new create edit update destroy]   # HR or admin
#   before_action :require_admin, only: %i[new create edit update destroy]   # admin only
#
# Read actions (index/show, reports) need no guard — any signed-in user may view.
module Authorization
  extend ActiveSupport::Concern

  included do
    helper_method :current_user, :can_manage_operations?, :can_manage_settings?, :can_manage_users?
  end

  private

  def current_user
    Current.user
  end

  # Operational writes (employees, attendance, payroll, deductions): HR or admin.
  def require_staff
    forbid_access unless current_user&.staff?
  end

  # System config (multipliers, gov brackets, shifts, holidays) and user mgmt: admin.
  def require_admin
    forbid_access unless current_user&.admin?
  end

  # --- View helpers ---
  def can_manage_operations?
    current_user&.staff?
  end

  def can_manage_settings?
    current_user&.can_manage_settings?
  end

  def can_manage_users?
    current_user&.can_manage_users?
  end

  def forbid_access
    respond_to do |format|
      format.html { redirect_back fallback_location: root_path, alert: "You don't have permission to do that." }
      format.any  { head :forbidden }
    end
  end
end
