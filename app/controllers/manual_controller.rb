class ManualController < ApplicationController
  MANUAL_PATH = Rails.root.join("USER_MANUAL.md").freeze

  def show
    source = File.exist?(MANUAL_PATH) ? File.read(MANUAL_PATH) : "# User Manual\n\nNot available."
    @manual_html = render_markdown(source)
  end

  private

  def render_markdown(text)
    renderer = Redcarpet::Render::HTML.new(
      with_toc_data: true, # anchor ids on headings so the ToC links work
      hard_wrap: false,
      safe_links_only: true
    )
    markdown = Redcarpet::Markdown.new(
      renderer,
      fenced_code_blocks: true,
      tables: true,
      autolink: true,
      strikethrough: true,
      no_intra_emphasis: true
    )
    markdown.render(text).html_safe
  end
end
