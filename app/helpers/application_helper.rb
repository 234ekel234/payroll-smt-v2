module ApplicationHelper
  include Pagy::Frontend

  # Consistent page header. Pass a block for action buttons (right-aligned).
  #   <%= page_header "Employees", subtitle: "...", icon: "people" do %>
  #     <%= link_to "New", ..., class: "btn btn-primary" %>
  #   <% end %>
  def page_header(title, subtitle: nil, icon: nil, &block)
    actions = capture(&block) if block_given?
    content_tag(:div, class: "page-header") do
      left = content_tag(:div) do
        h = content_tag(:h1, class: "page-header__title") do
          concat(content_tag(:i, "", class: "bi bi-#{icon}")) if icon
          concat(title)
        end
        h += content_tag(:p, subtitle, class: "page-header__subtitle") if subtitle.present?
        h
      end
      right = actions.present? ? content_tag(:div, actions, class: "page-header__actions") : "".html_safe
      left + right
    end
  end

  # Compact KPI tile for dashboards / index summaries.
  #   <%= stat_tile "Employees", 124, icon: "people" %>
  def stat_tile(label, value, icon: "bar-chart", accent: nil)
    style = accent ? "background:#{accent}1a;color:#{accent};" : nil
    content_tag(:div, class: "stat-tile") do
      icon_el = content_tag(:span, content_tag(:i, "", class: "bi bi-#{icon}"),
                            class: "stat-tile__icon", style: style)
      body = content_tag(:div) do
        content_tag(:div, label, class: "stat-tile__label") +
          content_tag(:div, value, class: "stat-tile__value")
      end
      icon_el + body
    end
  end

  # Friendly empty state for tables/lists.
  def empty_state(message, icon: "inbox")
    content_tag(:div, class: "empty-state") do
      content_tag(:i, "", class: "bi bi-#{icon}") + content_tag(:div, message)
    end
  end

  # Pill badge with a semantic color name (success/warning/danger/info/secondary/primary).
  def pill(text, color = "secondary")
    content_tag(:span, text, class: "badge rounded-pill bg-#{color}")
  end
end
