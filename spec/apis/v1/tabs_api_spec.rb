# frozen_string_literal: true

#
# Copyright (C) 2012 Instructure, Inc.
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

describe TabsController, type: :request do
  describe "index" do
    it "requires read permissions on the context" do
      course_factory(active_all: true)
      user_factory(active_all: true)
      api_call(:get,
               "/api/v1/courses/#{@course.id}/tabs",
               { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" },
               { include: ["external"] },
               {},
               { expected_status: 404 })
    end

    it "lists navigation tabs for a course" do
      course_with_teacher(active_all: true)
      json = api_call(:get,
                      "/api/v1/courses/#{@course.id}/tabs",
                      { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" },
                      { include: ["external"] })
      expect(json).to eq [
        {
          "id" => "home",
          "html_url" => "/courses/#{@course.id}",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}",
          "position" => 1,
          "visibility" => "public",
          "label" => "Home",
          "type" => "internal"
        },
        {
          "id" => "assignments",
          "html_url" => "/courses/#{@course.id}/assignments",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/assignments",
          "position" => 2,
          "unused" => true,
          "visibility" => "admins",
          "label" => "Assignments",
          "type" => "internal"
        },
        {
          "id" => "grades",
          "html_url" => "/courses/#{@course.id}/grades",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/grades",
          "position" => 3,
          "visibility" => "public",
          "label" => "Grades",
          "type" => "internal"
        },
        {
          "id" => "people",
          "html_url" => "/courses/#{@course.id}/users",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/users",
          "position" => 4,
          "visibility" => "public",
          "label" => "People",
          "type" => "internal"
        },
        {
          "id" => "pages",
          "html_url" => "/courses/#{@course.id}/wiki",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/wiki",
          "position" => 5,
          "unused" => true,
          "visibility" => "admins",
          "label" => "Pages",
          "type" => "internal"
        },
        {
          "id" => "files",
          "html_url" => "/courses/#{@course.id}/files",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/files",
          "position" => 6,
          "unused" => true,
          "visibility" => "admins",
          "label" => "Files",
          "type" => "internal"
        },
        {
          "id" => "syllabus",
          "html_url" => "/courses/#{@course.id}/assignments/syllabus",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/assignments/syllabus",
          "position" => 7,
          "visibility" => "public",
          "label" => "Syllabus",
          "type" => "internal"
        },
        {
          "id" => "rubrics",
          "html_url" => "/courses/#{@course.id}/rubrics",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/rubrics",
          "position" => 8,
          "visibility" => "admins",
          "label" => "Rubrics",
          "type" => "internal"
        },
        {
          "id" => "quizzes",
          "html_url" => "/courses/#{@course.id}/quizzes",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/quizzes",
          "position" => 9,
          "unused" => true,
          "visibility" => "admins",
          "label" => "Quizzes",
          "type" => "internal"
        },
        {
          "id" => "modules",
          "html_url" => "/courses/#{@course.id}/modules",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/modules",
          "position" => 10,
          "unused" => true,
          "visibility" => "admins",
          "label" => "Modules",
          "type" => "internal"
        },
        {
          "id" => "settings",
          "html_url" => "/courses/#{@course.id}/settings",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/settings",
          "position" => 11,
          "visibility" => "admins",
          "label" => "Settings",
          "type" => "internal"
        }
      ]
    end

    it "denies tabs to nonmembers even with a legacy institution visibility setting" do
      course_factory(active_all: true)
      @course.update_attribute(:is_public_to_auth_users, true)
      user_with_pseudonym
      api_call(:get,
               "/api/v1/courses/#{@course.id}/tabs",
               { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" },
               {},
               {},
               { expected_status: 404 })
    end

    it "includes nav menu links" do
      course_with_teacher(active_all: true)

      link = NavMenuLink.create!(context: @course, course_nav: true, label: "Test Link", url: "https://example.com")
      @course.tab_configuration = [{ "id" => "nav_menu_link_#{link.id}" }]
      @course.save!

      json = api_call(:get,
                      "/api/v1/courses/#{@course.id}/tabs",
                      { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" },
                      { include: ["external"] })

      tab = json.find { |t| t["id"] == "nav_menu_link_#{link.id}" }
      expect(tab["type"]).to eq "external"
      expect(tab["html_url"]).to eq "https://example.com"
      expect(tab).not_to have_key("url")
    end
    it "returns an absolute full_url for nav menu links with relative URLs" do
      course_with_teacher(active_all: true)

      link = NavMenuLink.create!(context: @course, course_nav: true, label: "Internal Link", url: "/courses/#{@course.id}/assignments")

      json = api_call(:get,
                      "/api/v1/courses/#{@course.id}/tabs",
                      { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" },
                      { include: ["external"] })

      tab = json.find { |t| t["id"] == "nav_menu_link_#{link.id}" }
      expect(tab["html_url"]).to eql "/courses/#{@course.id}/assignments"
      expect(tab["full_url"]).to eql "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/assignments"
    end

    it "lists navigation tabs for a group" do
      group_with_user(active_all: true)
      json = api_call(:get,
                      "/api/v1/groups/#{@group.id}/tabs",
                      { controller: "tabs", action: "index", group_id: @group.to_param, format: "json" })
      expect(json).to eq [
        {
          "id" => "home",
          "html_url" => "/groups/#{@group.id}",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@group)}/groups/#{@group.id}",
          "type" => "internal",
          "label" => "Home",
          "position" => 1,
          "visibility" => "public"
        },
        {
          "id" => "pages",
          "html_url" => "/groups/#{@group.id}/wiki",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@group)}/groups/#{@group.id}/wiki",
          "label" => "Pages",
          "position" => 2,
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "people",
          "html_url" => "/groups/#{@group.id}/users",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@group)}/groups/#{@group.id}/users",
          "label" => "People",
          "position" => 3,
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "files",
          "html_url" => "/groups/#{@group.id}/files",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@group)}/groups/#{@group.id}/files",
          "label" => "Files",
          "position" => 4,
          "visibility" => "public",
          "type" => "internal"
        }
      ]
    end

    it "lists navigation tabs for an account" do
      account_admin_user(active_all: true)
      @account = @user.account
      json = api_call(:get,
                      "/api/v1/accounts/#{@account.id}/tabs",
                      { controller: "tabs", action: "index", account_id: @account.to_param, format: "json" })
      expected_tabs = [
        {
          "id" => "courses",
          "html_url" => "/accounts/#{@account.id}",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}",
          "type" => "internal",
          "label" => "Courses",
          "visibility" => "public"
        },
        {
          "id" => "users",
          "label" => "People",
          "html_url" => "/accounts/#{@account.id}/users",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/users",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "permissions",
          "html_url" => "/accounts/#{@account.id}/permissions",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/permissions",
          "label" => "Permissions",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "rubrics",
          "html_url" => "/accounts/#{@account.id}/rubrics",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/rubrics",
          "label" => "Rubrics",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "grading_standards",
          "html_url" => "/accounts/#{@account.id}/grading_standards",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/grading_standards",
          "label" => "Grading",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "question_banks",
          "html_url" => "/accounts/#{@account.id}/question_banks",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/question_banks",
          "label" => "Question Banks",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "sub_accounts",
          "html_url" => "/accounts/#{@account.id}/sub_accounts",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/sub_accounts",
          "label" => "Sub-Accounts",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "terms",
          "html_url" => "/accounts/#{@account.id}/terms",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/terms",
          "label" => "Terms",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "authentication",
          "html_url" => "/accounts/#{@account.id}/authentication_providers",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/authentication_providers",
          "label" => "Authentication",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "brand_configs",
          "html_url" => "/accounts/#{@account.id}/brand_configs",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/brand_configs",
          "label" => "Themes",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "admin_tools",
          "html_url" => "/accounts/#{@account.id}/admin_tools",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/admin_tools",
          "label" => "Admin Tools",
          "visibility" => "public",
          "type" => "internal"
        },
        {
          "id" => "settings",
          "html_url" => "/accounts/#{@account.id}/settings",
          "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@account)}/accounts/#{@account.id}/settings",
          "label" => "Settings",
          "visibility" => "admins",
          "type" => "internal"
        }
      ]
      expected_tabs.each_with_index { |tab, index| tab["position"] = index + 1 }
      expect(json).to eq expected_tabs
    end

    it "doesn't include hidden tabs for student" do
      course_with_student(active_all: true)
      tab_ids = [
        Course::TAB_HOME,
        Course::TAB_SYLLABUS,
        Course::TAB_ASSIGNMENTS,
        Course::TAB_GRADES,
        Course::TAB_PEOPLE,
        Course::TAB_PAGES,
        Course::TAB_FILES,
        Course::TAB_QUIZZES,
        Course::TAB_MODULES
      ]
      hidden_tabs = [Course::TAB_ASSIGNMENTS, Course::TAB_GRADES]

      @course.tab_configuration = tab_ids.map do |n|
        hash = { "id" => n }
        hash["hidden"] = true if hidden_tabs.include?(n)
        hash
      end
      @course.save
      json = api_call(:get, "/api/v1/courses/#{@course.id}/tabs", { controller: "tabs",
                                                                    action: "index",
                                                                    course_id: @course.to_param,
                                                                    format: "json" })
      expect(json).to match_array([
                                    a_hash_including({ "id" => "home" }),
                                    a_hash_including({ "id" => "syllabus" }),
                                    a_hash_including({ "id" => "people" }),
                                  ])
    end

    describe "canvas for elementary" do
      before(:once) do
        course_with_teacher(active_all: true)
        @course.account.enable_as_k5_account!
      end

      it "lists a select subset of tabs if it is an elementary course and has the include[]=course_subject_tabs param" do
        json = api_call(:get,
                        "/api/v1/courses/#{@course.id}/tabs",
                        { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" },
                        { include: ["course_subject_tabs"] })
        expect(json).to eq [
          {
            "id" => "home",
            "html_url" => "/courses/#{@course.id}",
            "full_url" => "http://localhost/courses/#{@course.id}",
            "position" => 1,
            "visibility" => "public",
            "label" => "Home",
            "type" => "internal"
          },
          {
            "id" => "schedule",
            "html_url" => "/courses/#{@course.id}",
            "full_url" => "http://localhost/courses/#{@course.id}",
            "position" => 2,
            "visibility" => "public",
            "label" => "Schedule",
            "type" => "internal"
          },
          {
            "id" => "modules",
            "html_url" => "/courses/#{@course.id}/modules",
            "full_url" => "http://localhost/courses/#{@course.id}/modules",
            "position" => 3,
            "visibility" => "public",
            "label" => "Modules",
            "type" => "internal"
          },
          {
            "id" => "grades",
            "html_url" => "/courses/#{@course.id}/grades",
            "full_url" => "http://localhost/courses/#{@course.id}/grades",
            "position" => 4,
            "visibility" => "public",
            "label" => "Grades",
            "type" => "internal"
          },
          {
            "id" => "groups",
            "html_url" => "/courses/#{@course.id}/groups",
            "full_url" => "http://localhost/courses/#{@course.id}/groups",
            "position" => 5,
            "visibility" => "public",
            "label" => "Groups",
            "type" => "internal"
          }
        ]
      end

      it "lists navigation tabs without home for an elementary course" do
        json = api_call(:get,
                        "/api/v1/courses/#{@course.id}/tabs",
                        { controller: "tabs", action: "index", course_id: @course.to_param, format: "json" })
        expect(json).to eq [
          {
            "id" => "assignments",
            "html_url" => "/courses/#{@course.id}/assignments",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/assignments",
            "position" => 1,
            "unused" => true,
            "visibility" => "admins",
            "label" => "Assignments",
            "type" => "internal"
          },
          {
            "id" => "grades",
            "html_url" => "/courses/#{@course.id}/grades",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/grades",
            "position" => 2,
            "visibility" => "public",
            "label" => "Grades",
            "type" => "internal"
          },
          {
            "id" => "people",
            "html_url" => "/courses/#{@course.id}/users",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/users",
            "position" => 3,
            "visibility" => "public",
            "label" => "People",
            "type" => "internal"
          },
          {
            "id" => "pages",
            "html_url" => "/courses/#{@course.id}/wiki",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/wiki",
            "position" => 4,
            "unused" => true,
            "visibility" => "admins",
            "label" => "Pages",
            "type" => "internal"
          },
          {
            "id" => "files",
            "html_url" => "/courses/#{@course.id}/files",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/files",
            "position" => 5,
            "unused" => true,
            "visibility" => "admins",
            "label" => "Files",
            "type" => "internal"
          },
          {
            "id" => "syllabus",
            "html_url" => "/courses/#{@course.id}/assignments/syllabus",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/assignments/syllabus",
            "position" => 6,
            "visibility" => "public",
            "label" => "Important Info",
            "type" => "internal"
          },
          {
            "id" => "rubrics",
            "html_url" => "/courses/#{@course.id}/rubrics",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/rubrics",
            "position" => 7,
            "visibility" => "admins",
            "label" => "Rubrics",
            "type" => "internal"
          },
          {
            "id" => "quizzes",
            "html_url" => "/courses/#{@course.id}/quizzes",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/quizzes",
            "position" => 8,
            "unused" => true,
            "visibility" => "admins",
            "label" => "Quizzes",
            "type" => "internal"
          },
          {
            "id" => "modules",
            "html_url" => "/courses/#{@course.id}/modules",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/modules",
            "position" => 9,
            "unused" => true,
            "visibility" => "admins",
            "label" => "Modules",
            "type" => "internal"
          },
          {
            "id" => "settings",
            "html_url" => "/courses/#{@course.id}/settings",
            "full_url" => "#{HostUrl.protocol}://#{HostUrl.context_host(@course)}/courses/#{@course.id}/settings",
            "position" => 10,
            "visibility" => "admins",
            "label" => "Settings",
            "type" => "internal"
          }
        ]
      end
    end

    describe "teacher in a course" do
      before :once do
        course_with_teacher(active_all: true)
        @tab_ids = [0, 1, 3, 5, 6, 2, 11, 18, 4, 10, 16, 25, 13]
        @tab_lookup = {}.with_indifferent_access
        @course.tabs_available(@teacher, api: true).each do |t|
          t = t.with_indifferent_access
          @tab_lookup[t["css_class"]] = t["id"]
        end
      end

      it "has the correct position" do
        tab_order = [0, 1, 3, 5, 6, 2, 11, 18, 4, 10, 13]
        @course.tab_configuration = tab_order.map { |n| { "id" => n } }
        @course.save
        json = api_call(:get, "/api/v1/courses/#{@course.id}/tabs", { controller: "tabs",
                                                                      action: "index",
                                                                      course_id: @course.to_param,
                                                                      format: "json" })
        json.each do |t|

          expect(t["position"]).to eq tab_order.find_index(@tab_lookup[t["id"]]) + 1
        end
      end

      it "correctly labels navigation items as unused" do
        unused_tabs = %w[assignments pages files quizzes modules]
        json = api_call(:get, "/api/v1/courses/#{@course.id}/tabs", { controller: "tabs",
                                                                      action: "index",
                                                                      course_id: @course.to_param,
                                                                      format: "json" })
        json.each do |t|
          if unused_tabs.include? t["id"]
            expect(t["unused"]).to be_truthy
          else
            expect(t["unused"]).to be_falsey
          end
        end
      end

      it "labels hidden items correctly" do
        hidden_tabs = [3, 5]
        @course.tab_configuration = @tab_ids.map do |n|
          hash = { "id" => n }
          hash["hidden"] = true if hidden_tabs.include?(n)
          hash
        end
        @course.save
        json = api_call(:get, "/api/v1/courses/#{@course.id}/tabs", { controller: "tabs",
                                                                      action: "index",
                                                                      course_id: @course.to_param,
                                                                      format: "json" })
        json.each do |t|
          if hidden_tabs.include? @tab_lookup[t["id"]]
            expect(t["hidden"]).to be_truthy
          else
            expect(t["hidden"]).to be_falsey
          end
        end
      end

      it "correctly sets visibility" do
        hidden_tabs = [3, 5]
        public_visibility = %w[home people syllabus]
        admins_visibility = %w[assignments pages files rubrics quizzes modules settings grades]
        @course.tab_configuration = @tab_ids.map do |n|
          hash = { "id" => n }
          hash["hidden"] = true if hidden_tabs.include?(n)
          hash
        end
        @course.save
        json = api_call(:get, "/api/v1/courses/#{@course.id}/tabs", { controller: "tabs",
                                                                      action: "index",
                                                                      course_id: @course.to_param,
                                                                      format: "json" })
        json.each do |t|
          case t["visibility"]
          when "public"
            expect(public_visibility).to include(t["id"])
          when "admins"
            expect(admins_visibility).to include(t["id"])
          else
            expect(true).to be_falsey
          end
        end
      end

      it "sorts tabs correctly" do
        course_with_teacher(active_all: true)
        tab_order = [0, 1, 3, 5, 6, 2, 11, 4, 10, 13]
        @course.tab_configuration = tab_order.map { |n| { "id" => n } }
        @course.save
        json = api_call(:get, "/api/v1/courses/#{@course.id}/tabs", { controller: "tabs",
                                                                      action: "index",
                                                                      course_id: @course.to_param,
                                                                      format: "json" })
        json.each_with_index { |t, i| expect(t["position"]).to eq i + 1 }
      end
    end

    describe "user profile" do
      before { user_model }

      it "returns 404 if current user is unauthorized" do
        target = user_model
        user_session(user_model)

        api_call(:get,
                 "/api/v1/users/#{target.id}/tabs",
                 { controller: "tabs", action: "index", user_id: target.to_param, format: "json" })

        expect(response).to have_http_status(:not_found)
      end

    end
  end

  describe "update" do
    it "sets the people tab to hidden" do
      tab_id = "people"
      course_with_teacher(active_all: true)
      json = api_call(:put, "/api/v1/courses/#{@course.id}/tabs/#{tab_id}", { controller: "tabs",
                                                                              action: "update",
                                                                              course_id: @course.to_param,
                                                                              tab_id:,
                                                                              format: "json",
                                                                              hidden: true })
      expect(json["hidden"]).to be true
      expect(@course.reload.tab_configuration[json["position"] - 1]["hidden"]).to be true
    end

    it "changes the position of the people tab to 2" do
      tab_id = "people"
      course_with_teacher(active_all: true)
      json = api_call(:put, "/api/v1/courses/#{@course.id}/tabs/#{tab_id}", { controller: "tabs",
                                                                              action: "update",
                                                                              course_id: @course.to_param,
                                                                              tab_id:,
                                                                              format: "json",
                                                                              position: 2 })
      expect(json["position"]).to eq 2
      expect(@course.reload.tab_configuration[1]["id"]).to eq @course.class::TAB_PEOPLE
    end

    it "won't allow you to hide the home tab" do
      tab_id = "home"
      course_with_teacher(active_all: true)
      result = raw_api_call(:put, "/api/v1/courses/#{@course.id}/tabs/#{tab_id}", { controller: "tabs",
                                                                                    action: "update",
                                                                                    course_id: @course.to_param,
                                                                                    tab_id:,
                                                                                    format: "json",
                                                                                    hidden: true })
      expect(result).to eq 400
    end

    it "won't allow you to move a tab to the first position" do
      tab_id = "people"
      course_with_teacher(active_all: true)
      result = raw_api_call(:put, "/api/v1/courses/#{@course.id}/tabs/#{tab_id}", { controller: "tabs",
                                                                                    action: "update",
                                                                                    course_id: @course.to_param,
                                                                                    tab_id:,
                                                                                    format: "json",
                                                                                    position: 1 })
      expect(result).to eq 400
    end

    it "won't allow you to move a tab to an invalid position" do
      tab_id = "people"
      course_with_teacher(active_all: true)
      result = raw_api_call(:put, "/api/v1/courses/#{@course.id}/tabs/#{tab_id}", { controller: "tabs",
                                                                                    action: "update",
                                                                                    course_id: @course.to_param,
                                                                                    tab_id:,
                                                                                    format: "json",
                                                                                    position: 400 })
      expect(result).to eq 400
    end

    it "doesn't allow a student to modify a tab" do
      course_with_student(active_all: true)
      tab_id = "people"
      result = raw_api_call(:put, "/api/v1/courses/#{@course.id}/tabs/#{tab_id}", { controller: "tabs",
                                                                                    action: "update",
                                                                                    course_id: @course.to_param,
                                                                                    tab_id:,
                                                                                    format: "json",
                                                                                    position: 4 })
      expect(result).to eq 403
    end

  end
end
