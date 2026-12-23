# frozen_string_literal: true

#
# Copyright (C) 2023 - present Instructure, Inc.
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
require_relative "page_objects/new_content_migration_page"
require_relative "page_objects/new_content_migration_progress_item"
require_relative "page_objects/new_select_content_page"
require_relative "page_objects/new_course_copy_page"

describe "content migrations", :non_parallel do
  include_context "in-process server selenium tests"

  def visit_page
    @course.reload
    get "/courses/#{@course.id}/content_migrations"
  end

  def select_migration_type(type = nil)
    type ||= @type
    NewContentMigrationPage.migration_type_dropdown.click
    Selenium::WebDriver::Wait.new(timeout: 5).until do
      NewContentMigrationPage.migration_type_dropdown.attribute("aria-expanded") == "true"
    end
    NewContentMigrationPage.migration_type_option_by_id(type).click
  end

  def select_migration_file(opts = {})
    filename = opts[:filename] || @filename

    new_filename, fullpath, _data = get_file(filename, opts[:data])
    NewContentMigrationPage.migration_file_upload_input.send_keys(fullpath)
    new_filename
  end

  def fill_migration_form(opts = {})
    select_migration_type(opts[:type])
    select_migration_file(opts)
  end

  def submit
    @course.reload
    # depending on the type of migration, we need to wait for it to have one of these states
    scope = { workflow_state: %w[queued exporting exported] }
    count = @course.content_migrations.where(scope).count
    NewContentMigrationPage.add_import_queue_button.click
    keep_trying_until do
      expect(@course.content_migrations.where(scope).count).to eq count + 1
    end
  end

  def run_migration(content_migration = nil)
    content_migration ||= @course.content_migrations.last
    content_migration.reload
    content_migration.skip_job_progress = false
    content_migration.reset_job_progress
    worker_class = Canvas::Migration::Worker.const_get(Canvas::Plugin.find(content_migration.migration_type).settings["worker"])
    worker_class.new(content_migration.id).perform
  end

  def test_search_course_field(course)
    input_canvas_select(NewContentMigrationPage.course_search_input, course.name)
    option_text = instui_select_option(NewContentMigrationPage.course_search_input, course.id, select_by: :id).text
    expect(option_text).to eq "#{course.name}\nTerm: #{course.term_name}"
  end

  def import(content_migration = nil)
    content_migration ||= @course.content_migrations.last
    content_migration.reload
    content_migration.set_default_settings
    content_migration.import_content
  end

  def test_selective_content(source_course = nil)
    visit_page

    # Open selective dialog
    expect(NewContentMigrationPage.progress_status_label).to include_text("Waiting for selection")
    NewContentMigrationPage.select_content_button.click
    wait_for_ajaximations

    NewContentMigrationPage.all_assignments_checkbox.click

    # Submit selection
    NewContentMigrationPage.select_content_submit_button.click
    wait_for_ajaximations

    source_course ? run_migration : import

    visit_page

    expect(NewContentMigrationPage.progress_status_label).to include_text("Completed")
    expect(@course.assignments.count).to eq(source_course ? source_course.assignments.count : 1)
  end

  context "common cartridge importing" do
    before do
      course_with_teacher_logged_in
      @type = "common_cartridge_importer"
      @filename = "cc_full_test.zip"
    end

    it "shows each form" do
      visit_page

      NewContentMigrationPage.migration_type_dropdown.click
      migration_types = NewCourseCopyPage.migration_type_options_values.pluck("value") - ["empty"]
      NewContentMigrationPage.migration_type_dropdown.click
      migration_types.each do |type|
        select_migration_type(type)
        expect(NewContentMigrationPage.add_import_queue_button).to be_displayed
        expect(NewContentMigrationPage.clear_button).to be_displayed
        NewContentMigrationPage.clear_button.click
        expect(element_exists?(NewContentMigrationPage.add_import_queue_button_selector)).to be false
      end

      # Cancel not implemented

      # select_migration_type
      # cancel_btn = CourseCopyPage.cancel_copy_button
      # expect(cancel_btn).to be_displayed
      # cancel_btn.click

      # expect(NewContentMigrationPage.content).not_to contain_css(NewContentMigrationPage.migration_file_upload_input_id)
    end

    it "submit's queue and list migrations" do
      visit_page
      fill_migration_form
      NewContentMigrationPage.all_content_radio.click
      submit

      expect(NewContentMigrationPage.migration_progress_items.count).to eq 1

      fill_migration_form(filename: "cc_ark_test.zip")

      NewContentMigrationPage.all_content_radio.click
      submit

      visit_page
      expect(@course.content_migrations.count).to eq 2

      progress_items = NewContentMigrationPage.migration_progress_items
      expect(progress_items.count).to eq 2

      progress_items.each do |item|
        progress_item = NewContentMigrationProgressItem.new(item)
        expect(progress_item.content_type).to include_text("Common Cartridge")
        expect(progress_item.status).to include_text("Queued")

        download_url = progress_item.source_link.attribute(:href)
        expect(download_url).to include("download")
      end
    end

    it "shifts dates" do
      visit_page
      fill_migration_form
      NewContentMigrationPage.date_adjust_checkbox.click
      NewContentMigrationPage.all_content_radio.click
      replace_and_proceed(NewContentMigrationPage.old_start_date_input, "7/1/2014")
      replace_and_proceed(NewContentMigrationPage.old_end_date_input, "Jul 11, 2014")
      replace_and_proceed(NewContentMigrationPage.new_start_date_input, "8-5-2014")
      replace_and_proceed(NewContentMigrationPage.new_end_date_input, "Aug 15, 2014")
      2.times { NewContentMigrationPage.add_day_substitution_button.click }
      NewContentMigrationPage.select_day_substition_range(1, "Monday", "Tuesday")
      NewContentMigrationPage.select_day_substition_range(2, "Friday", "Thursday")
      submit
      opts = @course.content_migrations.last.migration_settings["date_shift_options"]
      expect(opts["shift_dates"]).to be true
      expect(opts["day_substitutions"]).to eq({ "1" => "2", "5" => "4" })
      expect(Date.parse(opts["old_start_date"])).to eq Date.new(2014, 7, 1)
      expect(Date.parse(opts["old_end_date"])).to eq Date.new(2014, 7, 11)
      expect(Date.parse(opts["new_start_date"])).to eq Date.new(2014, 8, 5)
      expect(Date.parse(opts["new_end_date"])).to eq Date.new(2014, 8, 15)
    end
  end

  context "course copy" do
    before do
      # the "true" param is important, it forces the cache clear
      #  without it this spec group fails if
      #  you run it with the whole suite
      #  because of a cached default account
      #  that no longer exists in the db
      Account.clear_special_account_cache!(force: true)
      @copy_from = course_factory
      @copy_from.update_attribute(:name, "copy from me")
      data = File.read(File.dirname(__FILE__) + "/../../fixtures/migration/cc_full_test_smaller.zip")

      cm = ContentMigration.new(context: @copy_from, migration_type: "common_cartridge_importer")
      cm.migration_settings = { import_immediately: true,
                                migration_ids_to_import: { copy: { everything: true } } }
      cm.skip_job_progress = true
      cm.save!

      att = attachment_model(context: cm,
                             filename: "cc_full_test_smaller.zip",
                             uploaded_data: stub_file_data("cc_full_test_smaller.zip", data, "application/zip"))
      cm.attachment = att
      cm.save!

      worker_class = Canvas::Migration::Worker.const_get(Canvas::Plugin.find(cm.migration_type).settings["worker"])
      worker_class.new(cm.id).perform

      @course = nil
      @type = "course_copy_importer"
    end

    before do
      course_with_teacher_logged_in(active_all: true)
      @copy_from.enroll_teacher(@user).accept
    end

    it "only shows courses the user is authorized to see", priority: "1" do
      new_course = Course.create!(name: "please don't see me")
      visit_page
      select_migration_type
      wait_for_ajaximations

      input_canvas_select(NewContentMigrationPage.course_search_input, @copy_from.name)
      expect(NewContentMigrationPage.course_search_input_has_options?).to be true

      input_canvas_select(NewContentMigrationPage.course_search_input, new_course.name)
      expect(driver.find_elements(css: '[id="empty-option"]').any?).to be true

      user_logged_in(active_all: true)
      @course.enroll_teacher(@user, enrollment_state: "active")
      new_course.enroll_teacher(@user, enrollment_state: "active")

      visit_page
      select_migration_type
      wait_for_ajaximations

      input_canvas_select(NewContentMigrationPage.course_search_input, new_course.name)
      expect(driver.find_elements(css: '[id="empty-option"]').any?).to be true
    end

    it "includes completed courses when checked", priority: "1" do
      new_course = Course.create!(name: "completed course")
      new_course.enroll_teacher(@user).accept
      new_course.complete!

      visit_page

      select_migration_type
      wait_for_ajaximations
      input_canvas_select(NewContentMigrationPage.course_search_input, new_course.name)
      expect(NewContentMigrationPage.course_search_input_has_options?).to be true

      NewContentMigrationPage.include_completed_courses_checkbox.click
      wait_for_ajaximations
      input_canvas_select(NewContentMigrationPage.course_search_input, new_course.name)
      expect(driver.find_elements(css: '[id="empty-option"]').any?).to be true
    end

    it "finds courses in other accounts", priority: "1" do
      new_account1 = account_model
      enrolled_course = Course.create!(name: "faraway course", account: new_account1)
      enrolled_course.enroll_teacher(@user).accept

      new_account2 = account_model
      admin_course = Course.create!(name: "another course", account: new_account2)
      account_admin_user(user: @user, account: new_account2)

      visit_page

      select_migration_type
      wait_for_ajaximations

      test_search_course_field(admin_course)
      test_search_course_field(enrolled_course)
    end

    context "with quizzes in the source course" do
      before do
        data = File.read(File.dirname(__FILE__) + "/../../fixtures/migration/cc_full_test.zip")

        cm = ContentMigration.new(context: @copy_from, migration_type: "common_cartridge_importer")
        cm.migration_settings = { import_immediately: true,
                                  migration_ids_to_import: { copy: { everything: true } } }
        cm.skip_job_progress = true
        cm.save!

        att = attachment_model(context: cm,
                               filename: "cc_full_test.zip",
                               uploaded_data: stub_file_data("cc_full_test.zip", data, "application/zip"))
        cm.attachment = att
        cm.save!

        worker_class = Canvas::Migration::Worker.const_get(Canvas::Plugin.find(cm.migration_type).settings["worker"])
        worker_class.new(cm.id).perform
      end

      it "copies all content from a course", priority: "1" do
        visit_page

        select_migration_type
        wait_for_ajaximations

        search_for_option(NewContentMigrationPage.course_search_input_selector, @copy_from.name, @copy_from.id.to_s, :id)
        submit

        run_migration

        expect(@course.attachments.count).to eq 10
        expect(@course.context_modules.count).to eq 3
        expect(@course.context_external_tools.count).to eq 2
        expect(@course.quizzes.count).to eq 1
        expect(@course.quizzes.first.quiz_questions.count).to eq 11
      end

      it "selectively copies content", priority: "1" do
        visit_page

        select_migration_type
        wait_for_ajaximations

        search_for_option(NewContentMigrationPage.course_search_input_selector, @copy_from.name, @copy_from.id.to_s, :id)
        NewContentMigrationPage.specific_content_radio.click
        submit

        test_selective_content(@copy_from)
      end
    end

    it "sets day substitution and date adjustment settings", priority: "1" do
      new_course = Course.create!(name: "day sub")
      new_course.enroll_teacher(@user).accept

      visit_page
      select_migration_type
      wait_for_ajaximations
      search_for_option(NewContentMigrationPage.course_search_input_selector, new_course.name, new_course.id.to_s, :id)

      NewContentMigrationPage.date_adjust_checkbox.click
      3.times { NewContentMigrationPage.add_day_substitution_button.click }

      expect(NewContentMigrationPage.number_of_day_substitutions).to eq 3
      NewContentMigrationPage.day_substitution_delete_button_by_index(3).click
      expect(NewContentMigrationPage.number_of_day_substitutions).to eq 2

      NewContentMigrationPage.select_day_substition_range(1, "Monday", "Tuesday")
      NewContentMigrationPage.select_day_substition_range(2, "Tuesday", "Wednesday")

      replace_and_proceed(NewContentMigrationPage.old_start_date_input, "7/1/2012")
      replace_and_proceed(NewContentMigrationPage.old_end_date_input, "Jul 11, 2012")
      replace_and_proceed(NewContentMigrationPage.new_start_date_input, "8-5-2012")
      replace_and_proceed(NewContentMigrationPage.new_end_date_input, "Aug 15, 2012")

      NewContentMigrationPage.all_content_radio.click
      submit

      opts = @course.content_migrations.last.migration_settings["date_shift_options"]
      expect(opts["shift_dates"]).to be true
      expect(opts["day_substitutions"]).to eq({ "1" => "2", "2" => "3" })
      expected = {
        "old_start_date" => "Jul 1, 2012",
        "old_end_date" => "Jul 11, 2012",
        "new_start_date" => "Aug 5, 2012",
        "new_end_date" => "Aug 15, 2012"
      }
      expected.each do |k, v|
        expect(Date.parse(opts[k].to_s)).to eq Date.parse(v)
      end
    end

    it "sets pre-populate date adjustment settings" do
      new_course = Course.create!(name: "date adjust", start_at: "Jul 1, 2012", conclude_at: "Jul 11, 2012")
      new_course.enroll_teacher(@user).accept

      @course.start_at = "Aug 5, 2012"
      @course.conclude_at = "Aug 15, 2012"
      @course.save!

      visit_page
      select_migration_type
      wait_for_ajaximations
      search_for_option(NewContentMigrationPage.course_search_input_selector, new_course.name, new_course.id.to_s, :id)

      NewContentMigrationPage.date_adjust_checkbox.click
      NewContentMigrationPage.all_content_radio.click

      submit

      opts = @course.content_migrations.last.migration_settings["date_shift_options"]
      expect(opts["shift_dates"]).to be true
      expect(opts["day_substitutions"]).to eq({})
      expected = {
        "old_start_date" => "Jul 1, 2012",
        "old_end_date" => "Jul 11, 2012",
        "new_start_date" => "Aug 5, 2012",
        "new_end_date" => "Aug 15, 2012"
      }
      expected.each do |k, v|
        expect(Date.parse(opts[k].to_s)).to eq Date.parse(v)
      end
    end

    it "removes dates", priority: "1" do
      new_course = Course.create!(name: "date remove", start_at: "Jul 1, 2014", conclude_at: "Jul 11, 2014")
      new_course.enroll_teacher(@user).accept

      visit_page
      select_migration_type
      wait_for_ajaximations
      search_for_option(NewContentMigrationPage.course_search_input_selector, new_course.name, new_course.id.to_s, :id)

      NewContentMigrationPage.date_adjust_checkbox.click
      NewContentMigrationPage.date_remove_radio.click
      NewContentMigrationPage.all_content_radio.click

      submit

      opts = @course.content_migrations.last.migration_settings["date_shift_options"]
      expect(opts["remove_dates"]).to be true
    end

  end
  it "is able to selectively import common cartridge submodules" do
    course_with_teacher_logged_in
    cm = ContentMigration.new(context: @course, user: @user)
    cm.migration_type = "common_cartridge_importer"
    cm.save!

    package_path = File.join(File.dirname(__FILE__) + "/../../fixtures/migration/cc_full_test.zip")
    attachment = Attachment.new
    attachment.context = cm
    attachment.filename = "file.zip"
    attachment.uploaded_data = File.open(package_path, "rb")
    attachment.save!

    cm.attachment = attachment
    cm.save!

    cm.queue_migration
    run_jobs

    visit_page

    NewContentMigrationPage.select_content_button.click
    wait_for_ajaximations
    NewSelectContentPage.module_parent.click
    wait_for_ajaximations
    NewSelectContentPage.module_option_caret_by_name("Your Mom, Research, & You").click
    wait_for_ajaximations
    NewSelectContentPage.module_option_checkbox_by_name("Study Guide").click
    wait_for_ajaximations
    NewSelectContentPage.import_as_standalone_module_switch_by_name("Study Guide").click
    wait_for_ajaximations
    NewSelectContentPage.submit_button.click
    wait_for_ajaximations

    run_jobs

    expect(@course.context_modules.count).to eq 1
    expect(@course.context_modules.first.name).to eq "Study Guide"
  end
end
