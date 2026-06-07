module AuditLogsHelper
  # Resolve a version's actor (whodunnit holds the user id as a string).
  # Pass a preloaded {id_string => User} hash on list pages to avoid N+1.
  def audit_actor(version, actors = nil)
    return "System" if version.whodunnit.blank?

    user = actors ? actors[version.whodunnit] : User.find_by(id: version.whodunnit)
    return "User ##{version.whodunnit} (deleted)" if user.nil?

    user.name.presence || user.email_address
  end

  AUDIT_NOISE_FIELDS = %w[updated_at created_at].freeze

  # Returns { field => [old, new] }, minus timestamp noise.
  def audit_changeset(version)
    (version.changeset || {}).except(*AUDIT_NOISE_FIELDS)
  rescue StandardError
    {}
  end

  def audit_event_badge(event)
    case event
    when "create"  then "bg-success"
    when "update"  then "bg-warning text-dark"
    when "destroy" then "bg-danger"
    else "bg-secondary"
    end
  end

  # "Employee #12" style label for the changed record.
  def audit_item_label(version)
    "#{version.item_type} ##{version.item_id}"
  end

  def audit_format_value(value)
    return "—" if value.nil? || (value.respond_to?(:empty?) && value.empty?)
    value.to_s.truncate(80)
  end
end
