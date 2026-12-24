# frozen_string_literal: true

#
# Copyright (C) 2011 - present Instructure, Inc.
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

describe "help dialog" do
  include_context "in-process server selenium tests"

  context "no user logged in" do
    it "works with no logged in user" do
      Setting.set("show_feedback_link", "true")
      get("/login")
      f("#footer .help_dialog_trigger").click
      wait_for_ajaximations
      expect(f('[data-testid="login-help-close-button"]')).to be_displayed
    end

    it "no longer shows a browser warning for IE" do
      Setting.set("show_feedback_link", "true")
      get("/login")
      driver.execute_script("window.INST = window.INST || {}")
      driver.execute_script("window.INST.browser = {ie: true, version: 8}")
      f("#footer .help_dialog_trigger").click
      wait_for_ajaximations
      expect_no_flash_message :error
    end
  end

  context "welcome tour" do
    before do
      course_with_student_logged_in(active_all: true)
      Account.default.enable_feature!("product_tours")
    end

    it "opens up the welcome tour on page load" do
      course_with_ta(course: @course)
      get "/"
      clear_local_storage
      wait_for_ajaximations

      get "/courses/#{@course.id}"
      wait_for_ajaximations
      wait_for(method: nil, timeout: 1) { f("#___reactour").displayed? }
      # Welcome tour is already opened
      expect(f("#___reactour")).to include_text(
        "Here's some quick tips to get you started in Canvas!"
      )

      # Close the currently-open tutorial overlay
      close = f("#___reactour .tour-close-button button")
      close.click
      wait_for_ajaximations

      expect(f("#___reactour")).to include_text(
        "You can access the Welcome Tour here any time as well as other new resources."
      )
      close = f("#___reactour .tour-close-button button")
      close.click
    end

    it "shows the welcome tour for Account Admins" do
      Account.default.account_users.create!(user: @user)
      get "/"
      clear_local_storage
      wait_for_ajaximations

      # Reload so the local storage clearing take effect
      get "/"
      wait_for_ajaximations
      wait_for(method: nil, timeout: 1) { f("#___reactour").displayed? }
      # Welcome tour is already opened
      expect(f("#___reactour")).to include_text(
        "We know it's a priority to transition your institution for online learning during this time."
      )

      # Close the currently-open tutorial overlay
      close = f("#___reactour .tour-close-button button")
      close.click
      wait_for_ajaximations

      expect(f("body")).not_to contain_css("#___reactour")
    end
  end
end
