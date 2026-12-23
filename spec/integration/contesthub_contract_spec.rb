# frozen_string_literal: true

require_relative "../spec_helper"

RSpec.describe "ContestHub installation contract" do
  contract = JSON.parse(Rails.root.join("script/contesthub/contract.json").read)
  let(:routes) { CanvasRails::Application.routes }

  contract.fetch("provisioning").each do |verb, paths|
    paths.each do |path|
      it "retains #{verb} #{path}" do
        endpoint = routes.recognize_path("/api/v1#{path}", method: verb.downcase.to_sym)
        expect(endpoint.fetch(:controller)).not_to match(/errors|not_found/)
        controller = "#{endpoint.fetch(:controller).camelize}Controller".constantize
        expect(controller.action_methods).to include(endpoint.fetch(:action))
      end
    end
  end

  it "enrolls participants together without exposing section management" do
    course_with_teacher(active_all: true)
    participant = @course.enroll_student(User.create!, enrollment_state: "active")
    expect(@course.course_sections.active.sole).to eq(@course.default_section)
    expect(participant.course_section).to eq(@course.default_section)

    actions = routes.routes.filter_map { |route| route.defaults[:action] if route.defaults[:controller] == "sections" }
    expect(actions.uniq).to match_array(%w[index show users user_count])
  end

  contract.fetch("retired").each do |feature, removed|
    it "removes #{feature} from dispatch and storage" do
      paths = routes.routes.map { |route| route.path.spec.to_s }
      removed.fetch("paths", []).each do |path|
        expect(paths.grep(%r{#{Regexp.escape(path)}(?:/|\(|$)})).to be_empty
      end
      expect(ActiveRecord::Base.connection.tables & removed.fetch("tables", [])).to be_empty
      expect(Delayed::Periodic.scheduled.keys & removed.fetch("periodic_jobs", [])).to be_empty
      removed.fetch("columns", {}).each do |table, columns|
        expect(ActiveRecord::Base.connection.columns(table).map(&:name) & columns).to be_empty
      end
      expect(ContentMigration.migration_plugins.map { |plugin| plugin.id.to_s } & removed.fetch("plugins", [])).to be_empty
    end
  end
end
