# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under
# the terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License along
# with this program. If not, see <http://www.gnu.org/licenses/>.

describe Api::V1::ContextModule do
  let(:dummy_class) do
    Class.new do
      include Api::V1::ContextModule
      include Rails.application.routes.url_helpers

      attr_reader :request

      def initialize(request)
        @request = request
      end

      def default_url_options
        { host: :localhost }
      end

      def value_to_boolean(object)
        !!object
      end

      def course_context_modules_item_redirect_url(opts = {})
        "course_context_modules_item_redirect_url(:course_id => #{opts[:course_id]}, :id => #{opts[:id]}, :host => HostUrl.context_host(Course.find(#{opts[:course_id]}))"
      end
    end
  end

  describe "#module_item_json" do
    subject { dummy_class.new(instance_double(ActionDispatch::Request, params: { frame_external_urls: "http://www.instructure.com" })) }

    before do
      course_with_teacher(account: Account.default)
      course_with_student(course: @course)

      @cm = ContextModule.new(context: @course)
      @cm.prerequisites = { type: "context_module", name: "test", id: 1 }
      @cm.save!

      @tg = @cm.add_item(type: "external_url", title: "Example", url: "https://example.com")
    end

    it "infers an indent value of 0" do
      json = subject.module_item_json(@tg, @user, @session, @cm)
      expect(json[:indent]).to eq 0
    end
  end

  describe "#module_json" do
    subject { dummy_class.new(instance_double(ActionDispatch::Request, params: { frame_external_urls: "http://www.instructure.com" })) }

    before do
      course_with_teacher(account: Account.default)
      course_with_student(course: @course)

      @cm = ContextModule.new(context: @course)
      @cm.save!

      @assignment = @course.assignments.create!(name: "Suzaku Castle", points_possible: 10, due_at: 3.days.from_now)

      @tg = ContentTag.new(context: @course, context_module: @cm, content_type: "Assignment", content: @assignment)
      @tg.save!
    end

    it "returns module with assignment for teacher" do
      json = subject.module_json(@cm, @teacher, @session, nil, ["items"])
      expect(json[:items][0]["title"]).to eq "Suzaku Castle"
    end

    it "returns module with assignment for student" do
      json = subject.module_json(@cm, @student, @session, nil, ["items"])
      expect(json[:items][0]["title"]).to eq "Suzaku Castle"
    end
  end
end
