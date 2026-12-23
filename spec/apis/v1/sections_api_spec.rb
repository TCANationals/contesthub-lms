# frozen_string_literal: true

#
# Copyright (C) 2012 - 2014 Instructure, Inc.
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
#

require_relative "../api_spec_helper"

describe SectionsController, type: :request do
  describe "#index" do
    let(:user_api_fields) { %w[id name sortable_name short_name created_at] }

    before :once do
      course_with_teacher(active_all: true, user: user_with_pseudonym(name: "UWP"))
      @me = @user
      @course1 = @course
      course_with_student(user: @user, active_all: true)
      @course2 = @course
      @course2.update_attribute(:sis_source_id, "TEST-SIS-ONE.2011")
      @user.pseudonym.update_attribute(:sis_user_id, "user1")
    end

    it "returns the list of sections for a course" do
      user1 = @user
      user2 = User.create!(name: "Zombo")
      section1 = @course2.default_section
      section2 = @course2.course_sections.create!(name: "Section B")
      section2.update_attribute :sis_source_id, "sis-section"
      @course2.enroll_user(user2, "StudentEnrollment", section: section2).accept!
      RoleOverride.create!(context: Account.default, permission: "read_sis", role: teacher_role, enabled: false)

      @user = @me
      json = api_call(:get,
                      "/api/v1/courses/#{@course2.id}/sections.json",
                      { controller: "sections", action: "index", course_id: @course2.to_param, format: "json" },
                      { include: ["students"] })
      expect(json.size).to eq 2
      expect(json.find { |s| s["name"] == section1.name }["students"]).to eq api_json_response([user1], only: user_api_fields)
      expect(json.find { |s| s["name"] == section2.name }["students"]).to eq api_json_response([user2], only: user_api_fields)
    end

    it "returns the list of enrollments if 'students' and 'enrollments' flags are given" do
      user1 = @user
      user2 = User.create!(name: "Zombo")
      section1 = @course2.default_section
      section2 = @course2.course_sections.create!(name: "Section B")
      @course2.enroll_user(user2, "StudentEnrollment", section: section2).accept!
      @user = @me

      json = api_call(:get,
                      "/api/v1/courses/#{@course2.id}/sections.json",
                      { controller: "sections", action: "index", course_id: @course2.to_param, format: "json" },
                      { include: ["students", "enrollments"] })
      expect(json.size).to eq 2
      expect(json.find { |s| s["name"] == section1.name }["students"][0]["enrollments"][0]["user_id"]).to eq(user1.id)
      expect(json.find { |s| s["name"] == section2.name }["students"][0]["enrollments"][0]["user_id"]).to eq(user2.id)
    end

    it "returns the count of active and invited students if 'total_students' flag is given" do
      user2 = User.create!(name: "Bernard")
      user3 = User.create!(name: "Hoagie")
      user4 = User.create!(name: "Laverne")
      @course2.default_section
      section2 = @course2.course_sections.create!(name: "Section 31")

      @course2.enroll_user(user2, "StudentEnrollment", section: section2).accept!
      @course2.enroll_user(user3, "StudentEnrollment", section: section2).accept!
      @course2.enroll_user(user4, "StudentEnrollment", section: section2)

      @user = @me

      json = api_call(:get,
                      "/api/v1/courses/#{@course2.id}/sections.json",
                      { controller: "sections", action: "index", course_id: @course2.to_param, format: "json" },
                      { include: "total_students" })

      hash = json.detect { |s| s["id"] == section2.id }
      expect(hash).to include("total_students")
      expect(hash["total_students"]).to eq 3
    end

    it "does not return deleted sections" do
      @course2.default_section
      section2 = @course2.course_sections.create!(name: "Section B")
      section2.destroy
      section2.save!
      json = api_call(:get,
                      "/api/v1/courses/#{@course2.id}/sections.json",
                      { controller: "sections", action: "index", course_id: @course2.to_param, format: "json" },
                      { include: ["students"] })
      expect(json.size).to eq 1
    end

    it "respects ?per_page=n" do
      @course2.course_sections.create!(name: "Section B")
      @course2.course_sections.create!(name: "Section C")
      json = api_call(:get,
                      "/api/v1/courses/#{@course2.id}/sections.json",
                      { controller: "sections", action: "index", course_id: @course2.to_param, format: "json" },
                      { per_page: 1 })
      expect(json.size).to eq 1
    end

    it "returns sections but not students if user has :read but not :read_roster, :view_all_grades, or :manage_grades" do
      RoleOverride.create!(context: Account.default, permission: "read_roster", role: ta_role, enabled: false)
      RoleOverride.create!(context: Account.default, permission: "view_all_grades", role: ta_role, enabled: false)
      RoleOverride.create!(context: Account.default, permission: "manage_grades", role: ta_role, enabled: false)
      enrollment = course_with_ta(active_all: true)
      enrollment.update_attribute(:limit_privileges_to_course_section, true)

      expect(@course.grants_right?(@ta, :read)).to be_truthy
      expect(@course.grants_right?(@ta, :read_roster)).to be_falsey
      expect(@course.grants_right?(@ta, :view_all_grades)).to be_falsey
      expect(@course.grants_right?(@ta, :manage_grades)).to be_falsey

      route_params = {
        controller: "sections",
        action: "index",
        course_id: @course.to_param,
        format: "json"
      }
      json = api_call(:get,
                      "/api/v1/courses/#{@course.id}/sections.json",
                      route_params,
                      { include: ["students"] })

      expect(json.first["name"]).to eq @course.default_section.name
      expect(json.first.key?("students")).to be_falsey
    end

    it "returns all sections if :all are specified" do
      12.times { |i| @course2.course_sections.create!(name: "Section #{i}") }

      endpoint = "/api/v1/courses/#{@course2.id}/sections.json"
      params = { controller: "sections", action: "index", course_id: @course2.to_param, format: "json" }

      json = api_call(:get, endpoint, params, {})
      expect(json.size).to eq 10

      params[:all] = true
      json = api_call(:get, endpoint, params, {})
      expect(json.size).to eq @course2.course_sections.count
    end

    it "returns only sections matching the search term if provided" do
      @course1.course_sections.create!(name: "Normal Section 1")
      @course1.course_sections.create!(name: "Normal Section 2")
      @course1.course_sections.create!(name: "Advanced Section 1")
      @course1.course_sections.create!(name: "Advanced Section 2")

      json = api_call(:get,
                      "/api/v1/courses/#{@course1.id}/sections?search_term=normal",
                      { controller: "sections", action: "index", course_id: @course1.id, search_term: "normal", format: "json" })
      expect(json.length).to eq 2
      expect(json.pluck("name")).to match_array(["Normal Section 1", "Normal Section 2"])
    end

  end
  describe "#show" do
    before :once do
      course_with_teacher
      @section = @course.default_section
    end

    context "scoped by course" do
      before do
        @path_prefix = "/api/v1/courses/#{@course.id}/sections"
        @path_params = { controller: "sections", action: "show", course_id: @course.to_param, format: "json" }
      end

      it "is accessible from the course" do
        json = api_call(:get, "#{@path_prefix}/#{@section.id}", @path_params.merge({ id: @section.to_param }))
        expect(json).to eq({
                             "id" => @section.id,
                             "name" => @section.name,
                             "course_id" => @course.id,
                             "nonxlist_course_id" => nil,
                             "start_at" => nil,
                             "end_at" => nil,
                             "restrict_enrollments_to_section_dates" => nil,
                             "integration_id" => nil,
                             "sis_course_id" => nil,
                             "sis_section_id" => nil,
                             "created_at" => @section.created_at.iso8601
                           })
      end

      it "returns the count of active and invited students if 'total_students' flag is given" do
        @course.offer!
        user2 = User.create!(name: "Bernard")
        @course.enroll_user(user2, "StudentEnrollment", section: @section).accept!

        json = api_call(:get, "#{@path_prefix}/#{@section.id}", @path_params.merge({ id: @section.to_param, include: ["total_students"] }))
        expect(json["total_students"]).to eq 1
      end

      it "does not include test students" do
        @course.student_view_student
        expect(@course.default_section.students.count).to eq 1
        expect(@course.default_section.students.not_fake_student.count).to eq 0
        json = api_call(:get,
                        "#{@path_prefix}/#{@course.default_section.id}",
                        @path_params.merge({ id: @course.default_section.to_param, include: ["total_students"] }))
        expect(json["total_students"]).to eq 0
      end

      it "is accessible from the course context via sis id" do
        @section.update_attribute(:sis_source_id, "my_section")
        json = api_call(:get, "#{@path_prefix}/sis_section_id:my_section", @path_params.merge({ id: "sis_section_id:my_section" }))
        expect(json).to eq({
                             "id" => @section.id,
                             "name" => @section.name,
                             "course_id" => @course.id,
                             "nonxlist_course_id" => nil,
                             "start_at" => nil,
                             "end_at" => nil,
                             "restrict_enrollments_to_section_dates" => nil,
                             "integration_id" => nil,
                             "sis_course_id" => nil,
                             "sis_section_id" => "my_section",
                             "created_at" => @section.created_at.iso8601
                           })
      end

      it "scopes course sections to the course" do
        @other_course = course_factory
        @other_section = @other_course.default_section
        site_admin_user
        api_call(:get, "#{@path_prefix}/#{@other_section.id}", @path_params.merge({ id: @other_section.to_param }), {}, {}, expected_status: 404)
      end
    end

    context "unscoped" do
      before do
        @path_prefix = "/api/v1/sections"
        @path_params = { controller: "sections", action: "show", format: "json" }
      end

      it "is accessible without a course context" do
        json = api_call(:get, "#{@path_prefix}/#{@section.id}", @path_params.merge({ id: @section.to_param }))
        expect(json).to eq({
                             "id" => @section.id,
                             "name" => @section.name,
                             "course_id" => @course.id,
                             "nonxlist_course_id" => nil,
                             "start_at" => nil,
                             "end_at" => nil,
                             "restrict_enrollments_to_section_dates" => nil,
                             "integration_id" => nil,
                             "sis_course_id" => nil,
                             "sis_section_id" => nil,
                             "created_at" => @section.created_at.iso8601
                           })
      end

      it "is accessible without a course context via sis id" do
        @section.update_attribute(:sis_source_id, "my_section")
        json = api_call(:get, "#{@path_prefix}/sis_section_id:my_section", @path_params.merge({ id: "sis_section_id:my_section" }))
        expect(json).to eq({
                             "id" => @section.id,
                             "name" => @section.name,
                             "course_id" => @course.id,
                             "nonxlist_course_id" => nil,
                             "start_at" => nil,
                             "end_at" => nil,
                             "restrict_enrollments_to_section_dates" => nil,
                             "integration_id" => nil,
                             "sis_course_id" => nil,
                             "sis_section_id" => "my_section",
                             "created_at" => @section.created_at.iso8601
                           })
      end

      it "is accessible without a course context via integration id" do
        @section.update_attribute(:integration_id, "my_section")
        json = api_call(:get, "#{@path_prefix}/sis_integration_id:my_section", @path_params.merge({ id: "sis_integration_id:my_section" }))
        expect(json).to eq({
                             "id" => @section.id,
                             "name" => @section.name,
                             "course_id" => @course.id,
                             "nonxlist_course_id" => nil,
                             "start_at" => nil,
                             "end_at" => nil,
                             "restrict_enrollments_to_section_dates" => nil,
                             "integration_id" => "my_section",
                             "sis_course_id" => nil,
                             "sis_section_id" => nil,
                             "created_at" => @section.created_at.iso8601
                           })
      end

      it "is not accessible if the associated course is not accessible" do
        @course.destroy
        api_call(:get, "#{@path_prefix}/#{@section.id}", @path_params.merge({ id: @section.to_param }), {}, {}, expected_status: 404)
      end
    end

    context "as an admin" do
      before :once do
        site_admin_user
        @section = @course.default_section
        @path_prefix = "/api/v1/courses/#{@course.id}/sections"
        @path_params = { controller: "sections", action: "show", course_id: @course.to_param, format: "json" }
      end

      it "shows sis information" do
        json = api_call(:get, "#{@path_prefix}/#{@section.id}", @path_params.merge({ id: @section.to_param }))
        expect(json).to eq({
                             "id" => @section.id,
                             "name" => @section.name,
                             "course_id" => @course.id,
                             "sis_course_id" => @course.sis_source_id,
                             "sis_section_id" => @section.sis_source_id,
                             "integration_id" => nil,
                             "nonxlist_course_id" => nil,
                             "start_at" => nil,
                             "end_at" => nil,
                             "restrict_enrollments_to_section_dates" => nil,
                             "created_at" => @section.created_at.iso8601
                           })
      end
    end
  end
end
