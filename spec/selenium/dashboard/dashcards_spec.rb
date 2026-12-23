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

require_relative "../common"
require_relative "../helpers/files_common"
require_relative "../helpers/color_common"

describe "dashcards" do
  include_context "in-process server selenium tests"
  include Factories
  include ColorCommon
  include FilesCommon

  context "as a student" do
    before do
      @course = course_factory(active_all: true)
      course_with_student_logged_in(active_all: true)
    end

    it "loads prefetched dashcards (instead of redoing the API call)", priority: "1" do
      dashboard_card_requests = 0
      allow_any_instance_of(UsersController).to receive(:dashboard_cards).and_wrap_original do |original, *args|
        dashboard_card_requests += 1
        original.call(*args)
      end

      get "/"
      wait_for_ajaximations

      expect(dashboard_card_requests).to eq(1)
    end

    it "shows the trigger button for dashboard options menu in new UI", priority: "1" do
      get "/"
      # verify features of new UI
      expect(f("#application.ic-app")).to be_present
      expect(f(".ic-app-header__main-navigation")).to be_present
      # verify the trigger button for the menu is present
      expect(f("#DashboardOptionsMenu_Container button")).to be_present
    end

    it "toggles dashboard based on the selected menu view", priority: "1" do
      get "/"
      # verify dashboard card view and trigger button for menu
      expect(f(".ic-DashboardCard__link")).to be_displayed
      expect(f("#DashboardOptionsMenu_Container button")).to be_present
      # open dashboard options menu and select recent activity view
      f("#DashboardOptionsMenu_Container button").click
      fj('span[role="menuitemradio"]:contains("Recent Activity")').click
      # verify recent activity view
      expect(f("#dashboard-activity")).to include_text("Recent Activity")
    end

    it "redirects to assignments index", priority: "1" do
      # Icon will not display unless there is an assignment.
      @course.assignments.create!(title: "assignment 1", name: "assignment 1")
      get "/"

      f("a.assignments").click
      expect(driver.current_url).to include("/courses/#{@course.id}/assignments")
    end

    it "redirects to files index", priority: "1" do
      # Icon will not display unless there is a file.
      add_file(fixture_file_upload("example.pdf", "application/pdf"), @course, "example.pdf")
      get "/"

      f("a.files").click
      expect(driver.current_url).to include("/courses/#{@course.id}/files")
    end

    it "displays color picker", priority: "1" do
      get "/"
      f(".ic-DashboardCard__header-button").click
      expect(f(".ColorPicker__Container")).to be_displayed
    end

    it "displays dashcard icons for course contents", priority: "1" do
      @course.assignments.create!(title: "assignment 1", name: "assignment 1")
      add_file(fixture_file_upload("example.pdf", "application/pdf"), @course, "example.pdf")
      get "/"

      expect(f("a.assignments")).to be_present
      expect(f("a.files")).to be_present
    end

    # These tests are currently marked as 'ignore'
    # it 'should show assignments created notifications in dashcard', priority: "1"
    #
    # it 'should show files created notifications in dashcard', priority: "1"

    context "course name and code display" do
      before do
        @course1 = course_model
        @course1.offer!
        @course1.save!
        enrollment = student_in_course(course: @course1, user: @student)
        enrollment.accept!
      end

      it "displays special characters in a course title", priority: "1" do
        @course1.name = '(/*-+_@&$#%)"Course 1"æøåñó?äçíì[{c}]<strong>stuff</strong> )'
        @course1.save!
        get "/"
        expect(f(".ic-DashboardCard__header-title").text).to eq(@course1.name)
      end

      it "displays special characters in course code", priority: "1" do
        # code is not displayed if the course name is too long
        @course1.name = "test"
        @course1.course_code = '(/*-+_@&$#%)"Course 1"[{c}]<strong>stuff</strong> )'
        @course1.save!
        get "/"
        # as course codes are always displayed in upper case
        expect(f(".ic-DashboardCard__header-subtitle").text).to eq(@course1.course_code)
      end
    end


    context "dashcard color picker" do
      before do
        get "/"
        f(".ic-DashboardCard__header-button").click
        wait_for_ajaximations
      end

      it "customizes dashcard color by selecting from color palette", priority: "1" do
        # Gets the default background color
        old_color = @user.reload.custom_colors.fetch("course_#{@course.id}")

        # Picks a new color
        f(".ColorPicker__Container .ColorPicker__ColorBlock:nth-of-type(7)").click
        wait_for_ajaximations
        new_color = f(".ColorPicker__CustomInputContainer .ColorPicker__ColorPreview").attribute(:title)

        # make sure that we choose a new color for background
        if old_color == new_color
          f(".ColorPicker__Container .ColorPicker__ColorBlock:nth-of-type(8)").click
          wait_for_ajaximations
          new_color = f(".ColorPicker__CustomInputContainer .ColorPicker__ColorPreview").attribute(:title)
        end

        # Apply new color and verify it sticks
        f(".ColorPicker__Container #ColorPicker__Apply").click
        rgb = convert_hex_to_rgb_color(new_color)
        expect(old_color).not_to eq new_color
        expect(f(".ic-DashboardCard__header_hero")).to have_attribute("style", rgb)

        keep_trying_until do
          expect(@user.reload.custom_colors.fetch("course_#{@course.id}")).to eq new_color
        end
      end

      it "customizes dashcard color", priority: "1" do
        hex = random_hex_color
        expect(f(".ColorPicker__Container")).to be_displayed
        replace_content(f("#ColorPickerCustomInput-#{@course.asset_string}"), hex)
        f(".ColorPicker__Container #ColorPicker__Apply").click
        hero = f(".ic-DashboardCard__header_hero")
        if hero.attribute(:style).include?("rgb")
          rgb = convert_hex_to_rgb_color(hex)
          expect(hero).to have_attribute("style", rgb)
        else
          expect(hero).to have_attribute("style", hex)
        end
      end

      it "sets course nickname" do
        replace_content(f("#NicknameInput"), "course nickname!")
        f(".ColorPicker__Container #ColorPicker__Apply").click
        wait_for_ajaximations
        expect(f(".ic-DashboardCard__header-title").text).to include "course nickname!"
        expect(@student.reload.course_nickname(@course)).to eq "course nickname!"
      end

      it "sets course nickname when enter is pressed" do
        replace_content(f("#NicknameInput"), "course nickname too!")
        f("#NicknameInput").send_keys(:enter)
        wait_for_ajaximations
        expect(f(".ic-DashboardCard__header-title").text).to include "course nickname too!"
        expect(@student.reload.course_nickname(@course)).to eq "course nickname too!"
      end

      it "sets dashcard color and course nickname at once" do
        replace_content(f("#NicknameInput"), "course nickname frd!")
        replace_content(f("#ColorPickerCustomInput-#{@course.asset_string}"), "#000000")
        f(".ColorPicker__Container #ColorPicker__Apply").click
        wait_for_ajaximations
        expect(@student.reload.course_nickname(@course)).to eq "course nickname frd!"
        expect(@student.custom_colors[@course.asset_string]).to eq "#000000"
      end
    end
  end
end
