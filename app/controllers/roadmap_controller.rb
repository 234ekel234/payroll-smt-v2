class RoadmapController < ApplicationController
  # Display metadata for each status, keyed by the value in config/roadmap.yml.
  STATUS_META = {
    "done"        => { label: "Done",        icon: "✅", badge: "bg-success" },
    "in_progress" => { label: "In progress", icon: "🚧", badge: "bg-warning text-dark" },
    "planned"     => { label: "Planned",     icon: "📋", badge: "bg-info text-dark" },
    "idea"        => { label: "Idea",        icon: "💡", badge: "bg-secondary" }
  }.freeze

  def show
    data = YAML.safe_load_file(Rails.root.join("config", "roadmap.yml"))
    @features = Array(data["features"])

    total = @features.size
    done = @features.count { |f| f["status"] == "done" }
    @overall_percent = total.zero? ? 0 : ((done.to_f / total) * 100).round

    @counts = @features.group_by { |f| f["status"] }.transform_values(&:size)
    @status_meta = STATUS_META
  end
end
