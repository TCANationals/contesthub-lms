# frozen_string_literal: true

require_relative "../views_helper"

describe "wiki_pages/show" do
  it "renders a participant's published instructions with module navigation" do
    course_with_student(active_all: true)
    view_context(@course, @student)
    assign(:page, @course.wiki_pages.create!(title: "Contest instructions", body: "Submit a solution."))

    render template: "wiki_pages/show"

    expect(rendered).to include('id="wiki_page_show"', 'id="module_navigation_target"')
  end
end
