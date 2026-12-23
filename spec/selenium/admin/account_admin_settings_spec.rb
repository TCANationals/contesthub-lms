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
require_relative "../helpers/basic/settings_specs"
require_relative "pages/admin_account_page"

describe "root account basic settings" do
  it_behaves_like "settings basic tests" do
    include AdminSettingsPage

    let(:account) { Account.default }
    let(:account_settings_url) { "/accounts/#{account.id}/settings" }
    let(:admin_tab_url) { "/accounts/#{account.id}/settings#tab-users" }

    it "is able to disable enable_gravatar" do
      account_admin_user(active_all: true)
      user_session(@admin)
      get account_settings_url

      avatars = f("#account_services_avatars")
      avatars.location_once_scrolled_into_view
      avatars.click
      f("#account_settings_enable_gravatar").click

      submit_form("#account_settings")
      wait_for_ajaximations
      expect(Account.default.reload.settings[:enable_gravatar]).to be false
    end

    it "lets admins enable kill_joy on root account settings", :ignore_js_errors do
      account.settings[:kill_joy] = false
      account.save!

      user_session(@admin)
      get account_settings_url
      el = f("#account_settings_kill_joy")
      el.location_once_scrolled_into_view
      el.click
      submit_form("#account_settings")
      wait_for_ajaximations
      expect(Account.default.reload.settings[:kill_joy]).to be true
    end

    context "with restrict_quantitative_data" do
      before :once do
        account.enable_feature!(:restrict_quantitative_data)
      end

      it "lets admins enable restrict_quantitative_data on root account settings", :ignore_js_errors do
        account.settings[:restrict_quantitative_data] = { value: false, locked: false }
        account.save!

        user_session(@admin)
        get account_settings_url

        # click then close restrict quantitative data helper dialog
        button = fj("button:contains('About restrict quantitative data')")
        button.location_once_scrolled_into_view
        button.click
        expect("[data-testid='rqd-modal-test']").to be_present
        f("[data-testid='close-button']").click

        f("#account_settings_restrict_quantitative_data_value").click
        submit_form("#account_settings")
        wait_for_ajaximations
        expect(Account.default.reload.settings[:restrict_quantitative_data][:value]).to be true
      end

      context "restrict_quantitative_data enabled" do
        it "lets admins enable restrict_quantitative_data_lock on root account settings", :ignore_js_errors do
          account.settings[:restrict_quantitative_data] = { value: false, locked: false }
          account.save!

          user_session(@admin)
          get account_settings_url

          # restrict_quantitative_data is initially false, then locked is disabled & unchecked
          expect(is_checked("#account_settings_restrict_quantitative_data_value")).to be_falsey
          expect(f("#account_settings_restrict_quantitative_data_locked")).to be_disabled
          expect(is_checked("#account_settings_restrict_quantitative_data_locked")).to be_falsey

          # restrict_quantitative_data true, then locked is enabled
          el = f("#account_settings_restrict_quantitative_data_value")
          el.location_once_scrolled_into_view
          el.click
          expect(f("#account_settings_restrict_quantitative_data_locked")).to be_enabled
          f("#account_settings_restrict_quantitative_data_locked").click
          expect(is_checked("#account_settings_restrict_quantitative_data_locked")).to be_truthy

          # restrict_quantitative_data clicked false, then locked is disabled & unchecked
          f("#account_settings_restrict_quantitative_data_value").click
          expect(f("#account_settings_restrict_quantitative_data_locked")).to be_disabled
          expect(is_checked("#account_settings_restrict_quantitative_data_locked")).to be_falsey

          f("#account_settings_restrict_quantitative_data_value").click
          f("#account_settings_restrict_quantitative_data_locked").click
          submit_form("#account_settings")
          wait_for_ajaximations
          expect(Account.default.reload.settings[:restrict_quantitative_data][:locked]).to be true
        end
      end
    end


    context "editing slack API key" do
      before :once do
        account_admin_user(account: Account.site_admin)
        @account = Account.default
      end

      before do
        user_session(@admin)
        @admin.account.enable_feature!(:slack_notifications)
      end

      it "is able to update slack key" do
        get "/accounts/#{@account.id}/settings"

        slack_api_input = f('*[placeholder="New Slack Api Key"]')
        set_value(slack_api_input, "WHATEVER PEOPLE")
        submit_form("#account_settings")
        expect(f("#current_slack_api_key").text).to eq("WHAT***********")
      end
    end

    it "changes the default user quota", priority: "1" do
      course_with_admin_logged_in
      group_model(context: @course)
      get account_settings_url

      f("#tab-quotas").click

      # update the quotas
      user_quota = account.default_user_storage_quota_mb
      user_quota_input = f('[name="default_user_storage_quota_mb"]')
      expect(user_quota_input).to have_value(user_quota.to_s)

      user_quota += 15
      replace_content(user_quota_input, user_quota.to_s)

      submit_form("[aria-label='Default Account Quotas form']")
      wait_for_ajax_requests

      # ensure the account was updated properly
      account.reload
      expect(account.default_user_storage_quota).to eq user_quota * 1_000_000

      # ensure the new value is reflected after a refresh
      get account_settings_url
      expect(fj('[name="default_user_storage_quota_mb"]')).to have_value(user_quota.to_s) # fj to avoid selenium caching
    end

    it "is able to remove account quiz ip filters" do
      account.ip_filters = { "name" => "192.168.217.1/24" }
      account.save!

      course_with_admin_logged_in
      get account_settings_url

      expect_new_page_load { submit_form("#account_settings") }

      account.reload
      expect(account.settings[:ip_filters]).to be_present # should not have cleared them if we didn't do anything

      filter = ff(%(span[data-testid="ip-filter"])).detect(&:displayed?)
      el = filter.find_element(:css, %([data-testid="delete-ip-filter"]))
      el.location_once_scrolled_into_view
      el.click

      expect_new_page_load { submit_form("#account_settings") }

      account.reload
      expect(account.settings[:ip_filters]).to be_blank
    end

    context "course creation settings" do
      before :once do
        account_admin_user(active_all: true)
      end

      before do
        user_session(@admin)
      end

      it "renders classic settings when :create_course_subaccount_picker is off" do
        get account_settings_url
        expect(f("#account_settings_teachers_can_create_courses")).to be_present
        expect(f("#account_settings_students_can_create_courses")).to be_present
        expect(f("#account_settings_no_enrollments_can_create_courses")).to be_present
      end

      context "with :create_course_subaccount_picker on" do
        before :once do
          account.enable_feature!(:create_course_subaccount_picker)
        end

        it "renders CourseCreationSettings component with correct default values" do
          account.settings[:teachers_can_create_courses] = true
          account.settings[:students_can_create_courses] = true
          account.settings[:teachers_can_create_courses_anywhere] = false
          account.save!

          get account_settings_url
          expect(f("[data-testid='course-creation-settings']")).to be_present
          expect(f("input[type='checkbox'][name='account[settings][teachers_can_create_courses]']")).to be_selected
          expect(f("input[type='checkbox'][name='account[settings][students_can_create_courses]']")).to be_selected
          expect(f("input[type='checkbox'][name='account[settings][no_enrollments_can_create_courses]']")).not_to be_selected
          expect(f("input[type='radio'][name='account[settings][teachers_can_create_courses_anywhere]'][value='0']")).to be_selected
        end

        it "allows settings to be updated" do
          account.settings[:teachers_can_create_courses] = true
          account.settings[:no_enrollments_can_create_courses] = true
          account.settings[:teachers_can_create_courses_anywhere] = false
          account.save!

          get account_settings_url
          teacher = f("input[type='radio'][name='account[settings][teachers_can_create_courses_anywhere]'][value='1'] + label")
          scroll_into_view(teacher)
          teacher.click

          student = f("input[type='checkbox'][name='account[settings][students_can_create_courses]'] + label")
          scroll_into_view(student)
          student.click

          radio = f("input[type='radio'][name='account[settings][students_can_create_courses_anywhere]'][value='0'] + label")
          scroll_into_view(radio)
          radio.click
          check = f("input[type='checkbox'][name='account[settings][no_enrollments_can_create_courses]'] + label")
          scroll_into_view(check)
          check.click
          expect_new_page_load { submit_form("#account_settings") }

          account.reload
          expect(account.teachers_can_create_courses?).to be_truthy
          expect(account.students_can_create_courses?).to be_truthy
          expect(account.no_enrollments_can_create_courses?).to be_falsey
          expect(account.teachers_can_create_courses_anywhere?).to be_truthy
          expect(account.students_can_create_courses_anywhere?).to be_falsey
        end
      end
    end

    context "Differentiation Tags" do
      before :once do
        account_admin_user(active_all: true)
      end

      before do
        user_session(@admin)
      end

      describe "allow_assign_to_differentiation_tags originally enabled" do
        before do
          account.settings[:allow_assign_to_differentiation_tags] = true
          account.save!
          get account_settings_url
        end

        it "shows warning message when differentiation tags settings is unchecked" do
          differentiation_checkbox = f("#account_settings_allow_assign_to_differentiation_tags_value")
          expect(differentiation_checkbox.selected?).to be true
          scroll_into_view(differentiation_checkbox)
          differentiation_checkbox.click

          warning_message = f("#differentiation_tags_account_settings_warning_message")
          description = f("#differentiation_tags_account_settings_description_message")
          expect(warning_message).to be_displayed
          expect(description).not_to be_displayed
        end

        it "shows description message when differentiation tags settings is checked" do
          differentiation_checkbox = f("#account_settings_allow_assign_to_differentiation_tags_value")
          expect(differentiation_checkbox.selected?).to be true
          expect(f("#differentiation_tags_account_settings_warning_message")).not_to be_displayed
          expect(f("#differentiation_tags_account_settings_description_message")).to be_displayed
        end
      end
    end
  end
end
