# frozen_string_literal: true

#
# Copyright (C) 2012 - present Instructure, Inc.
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

require_relative "content_migration/course_copy_helper"
require "webmock/rspec"

describe ContentMigration do
  before :once do
    course_with_teacher
    @cm = ContentMigration.create!(context: @course, user: @teacher)
  end


  describe "#prepare_data" do
    it "rejects standalone outcomes before applying any contest content" do
      expect do
        @cm.prepare_data(learning_outcomes: [{ title: "Competency" }], assignments: [{ title: "Task" }])
      end.to raise_error(Canvas::Migration::Error, /Standalone learning outcomes/)
    end

    it "strips invalid utf8" do
      data = {
        "assessment_questions" => [{
          "question_name" => +"hai\xfbabcd"
        }]
      }
      expect(ContentMigration.new.prepare_data(data)[:assessment_questions][0][:question_name]).to eq "haiabcd"
    end
  end

  context "import_object?" do
    it "returns true for everything if there are no copy options" do
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be true
    end

    it "returns true for everything if 'everything' is selected" do
      @cm.migration_ids_to_import = { copy: { everything: "1" } }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be true
    end

    it "returns true if there are no copy options" do
      @cm.migration_ids_to_import = { copy: {} }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be true
    end

    it "returns false for nil objects" do
      expect(@cm.import_object?("content_migrations", nil)).to be false
    end

    it "returns true for all object types if the all_ option is true" do
      @cm.migration_ids_to_import = { copy: { all_content_migrations: "1" } }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be true
    end

    it "returns true for empty string if the all_ option is true" do
      @cm.migration_ids_to_import = { copy: { all_course_settings: "1" } }
      expect(@cm.import_object?("course_settings", "")).to be true
    end

    it "returns false for objects not selected" do
      @cm.save!
      @cm.migration_ids_to_import = { copy: { all_content_migrations: "0" } }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be false
      @cm.migration_ids_to_import = { copy: { content_migrations: {} } }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be false
      @cm.migration_ids_to_import = { copy: { content_migrations: { CC::CCHelper.create_key(@cm) => "0" } } }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be false
    end

    it "returns true for selected objects" do
      @cm.save!
      @cm.migration_ids_to_import = { copy: { content_migrations: { CC::CCHelper.create_key(@cm) => "1" } } }
      expect(@cm.import_object?("content_migrations", CC::CCHelper.create_key(@cm))).to be true
    end
  end

  context "send_item_notifications" do
    it "interprets the migration setting" do
      expect(@cm.send_item_notifications?).to be false

      @cm.migration_settings[:send_item_notifications] = true
      expect(@cm).to be_valid
      expect(@cm.send_item_notifications?).to be true
    end

    it "disallows combining send_item_notifications with shift_dates" do
      @cm.migration_settings[:date_shift_options] = {
        shift_dates: true,
        old_start_date: 1.year.ago,
        new_start_date: Time.now.utc
      }
      expect(@cm).to be_valid

      @cm.migration_settings[:send_item_notifications] = true
      expect(@cm).not_to be_valid
    end

    it "disallows combining send_item_notifications with remove_dates" do
      @cm.migration_settings[:date_shift_options] = {
        remove_dates: true,
      }
      expect(@cm).to be_valid

      @cm.migration_settings[:send_item_notifications] = true
      expect(@cm).not_to be_valid
    end
  end

  it "offers cartridge and course copy migrations without the external standards importer" do
    plugins = ContentMigration.migration_plugins.map { |plugin| plugin.id.to_s }
    expect(plugins).to include("canvas_cartridge_importer", "course_copy_importer")
    expect(plugins).not_to include("academic_benchmark_importer")
  end

  context "zip file import" do
    def setup_zip_import(context, filename = "file.zip", import_immediately: false)
      zip_path = File.join(File.dirname(__FILE__) + "/../fixtures/migration/#{filename}")
      cm = ContentMigration.new(context:, user: @user)
      cm.migration_type = "zip_file_importer"
      cm.migration_settings[:folder_id] = Folder.root_folders(context).first.id
      cm.migration_settings["import_immediately"] = import_immediately
      cm.save!

      attachment = Attachment.new
      attachment.context = cm
      attachment.uploaded_data = File.open(zip_path, "rb")
      attachment.filename = filename
      attachment.save!

      cm.attachment = attachment
      cm.save!

      cm.queue_migration
      cm
    end

    def test_zip_import(context, content_migration, filecount = 1)
      run_jobs
      expect(content_migration.reload).to be_imported
      expect(context.reload.attachments.count).to eq filecount
    end

    it "imports into a course" do
      cm = setup_zip_import(@course)
      expect(cm.root_account).to eq @course.root_account
      test_zip_import(@course, cm)
    end

    it "records the job id" do
      allow(Delayed::Worker).to receive(:current_job).and_return(instance_double(Delayed::Job, id: 123))
      cm = setup_zip_import(@course)
      test_zip_import(@course, cm)
      expect(cm.reload.migration_settings[:job_ids]).to eq([123])
    end

    it "goes through instfs if enabled" do
      cm = setup_zip_import(@course)
      @uuid = "1234-abcd"
      allow(InstFS).to receive_messages(enabled?: true, direct_upload: @uuid)

      test_zip_import(@course, cm)
      attachment = @course.attachments.last
      expect(attachment.instfs_uuid).to eq(@uuid)
    end

    it "imports into a user" do
      cm = setup_zip_import(@user)
      expect(cm.root_account_id).to eq 0
      test_zip_import(@user, cm)
    end

    it "imports into a group" do
      group_with_user
      cm = setup_zip_import(@group)
      expect(cm.root_account).to eq @group.root_account
      test_zip_import(@group, cm)
    end

    it "does not expand the mac system folder" do
      cm = setup_zip_import(@course, "macfile.zip")
      test_zip_import(@course, cm, 4)
      expect(@course.folders.pluck(:name)).not_to include("__MACOSX")
    end

    it "updates unzip progress often" do
      cm = setup_zip_import(@course, "macfile.zip")
      expect_any_instantiation_of(cm).to receive(:update_import_progress).exactly(6).times
      run_jobs
    end

    it "updates unzip progress often with fast import" do
      cm = setup_zip_import(@course, "macfile.zip", import_immediately: true)
      expect_any_instantiation_of(cm).to receive(:update_import_progress).exactly(6).times
      run_jobs
    end
  end

  it "uses url for migration file" do
    cm = @cm
    cm.migration_type = "zip_file_importer"
    cm.migration_settings[:folder_id] = Folder.root_folders(@course).first.id
    # the double below should prevent it from actually hitting the url
    cm.migration_settings[:file_url] = "http://localhost:3000/file.zip"
    cm.save!

    expect_any_instance_of(Attachment).to receive(:clone_url).with(cm.migration_settings[:file_url], false, true, quota_context: cm.context)

    cm.queue_migration
    worker = CC::Importer::CCWorker.new
    worker.perform(cm)
  end

  def native_quiz_attachment
    source = Course.create!(account: @course.account, name: "Quiz source")
    source.enroll_teacher(@teacher, enrollment_state: "active")
    quiz = source.quizzes.create!(title: "Scored quiz")
    bank = source.assessment_question_banks.create!(title: "Contest pool")
    data = multiple_choice_question_data.except(:id, :assessment_question_id)
    question = bank.assessment_questions.create!(question_data: data)
    quiz.quiz_questions.create!(assessment_question: question, question_data: data)
    export = source.content_exports.create!(user: @teacher, export_type: ContentExport::COMMON_CARTRIDGE)
    export.export(synchronous: true)
    expect(export.error_messages).to be_empty
    export.attachment
  end

  context "account-level import" do
    it "imports questions from quizzes into question banks" do
      account = Account.create!(name: "account")
      account.account_users.create!(user: @user)
      cm = ContentMigration.new(context: account, user: @user)
      cm.migration_type = "common_cartridge_importer"
      cm.migration_settings["import_immediately"] = true
      cm.save!

      cm.attachment = native_quiz_attachment
      cm.save!

      cm.queue_migration
      run_jobs

      expect(cm.migration_issues).to be_empty

      expect(account.assessment_question_banks.count).to eq 1
      bank = account.assessment_question_banks.first
      expect(bank.title).to eq "Contest pool"

      expect(bank.assessment_questions.count).to eq 1
    end

    it "does not re-use the question_bank without overwrite_quizzes" do
      account = Account.create!(name: "account")
      account.account_users.create!(user: @user)
      cm = ContentMigration.new(context: account, user: @user)
      cm.migration_type = "common_cartridge_importer"
      cm.migration_settings["import_immediately"] = true
      cm.save!

      cm.attachment = native_quiz_attachment
      cm.save!

      cm.queue_migration
      run_jobs

      # run again
      cm.queue_migration
      run_jobs

      expect(cm.migration_issues).to be_empty

      expect(account.assessment_question_banks.count).to eq 2
      account.assessment_question_banks.each do |bank|
        expect(bank.title).to eq "Contest pool"
        expect(bank.assessment_questions.count).to eq 1
      end
    end

    it "re-uses the question_bank (and everything else) with overwrite_quizzes" do
      account = Account.create!(name: "account")
      account.account_users.create!(user: @user)
      cm = ContentMigration.new(context: account, user: @user)
      cm.migration_type = "common_cartridge_importer"
      cm.migration_settings["import_immediately"] = true

      # having this set used to always prepend the id, and it would get set it there were any other imported quizzes/questions
      cm.migration_settings["id_prepender"] = "thisusedtobreakstuff"
      cm.save!

      cm.attachment = native_quiz_attachment
      cm.save!

      cm.queue_migration
      run_jobs

      cm.migration_settings["overwrite_quizzes"] = true
      cm.migration_settings["id_prepender"] = "somethingelse"
      cm.save!
      # run again
      cm.queue_migration
      run_jobs

      expect(cm.migration_issues).to be_empty

      expect(account.assessment_question_banks.count).to eq 1
      bank = account.assessment_question_banks.first
      expect(bank.title).to eq "Contest pool"

      expect(bank.assessment_questions.count).to eq 1
    end
  end

  it "imports rich content media correctly" do
    cm = @cm
    cm.migration_type = "canvas_cartridge_importer"
    cm.migration_settings["import_immediately"] = true
    cm.save!

    package_path = File.join("#{File.dirname(__FILE__)}/../fixtures/migration/page-with-media.imscc")
    attachment = Attachment.new
    attachment.context = cm
    attachment.uploaded_data = File.open(package_path, "rb")
    attachment.filename = "file.zip"
    attachment.save!

    cm.attachment = attachment
    cm.save!

    cm.queue_migration
    run_jobs

    expect(cm.migration_issues).to be_empty

    expect(@course.wiki_pages.count).to eq 1
    page = @course.wiki_pages.first
    image = @course.attachments.find_by(display_name: "pug.jpg")
    expect(page.body).to eq %(<p><img src="/courses/#{@course.id}/files/#{image.id}/preview" alt="pug.jpg" width="72" height="72"></p>)
  end

  it "rejects a conflicting quiz even when overwrite_quizzes is requested" do
    cm = @cm
    cm.migration_type = "common_cartridge_importer"
    cm.migration_settings["import_immediately"] = true

    # having this set used to always prepend the id, and it would get set it there were any other imported quizzes/questions
    cm.migration_settings["id_prepender"] = "thisusedtobreakstuff"
    cm.save!

    attachment = native_quiz_attachment
    cm.attachment = attachment
    cm.save!

    cm.queue_migration
    run_jobs

    expect(@course.quizzes.count).to eq 1
    orig_quiz = @course.quizzes.first
    qq = orig_quiz.quiz_questions.first
    qq.update!(question_data: qq.question_data.merge(question_text: "Local question"))
    orig_quiz.destroy
    expect(qq.reload.question_data[:question_text]).to eq "Local question"

    cm.migration_settings["overwrite_quizzes"] = true
    cm.migration_settings["id_prepender"] = "somethingelse"
    cm.save!
    cm.queue_migration
    run_jobs

    expect(cm.reload).to be_failed
    expect(cm.migration_issues.pluck(:description).join).to include("conflicts")
    expect(@course.quizzes.pluck(:id)).to eq [orig_quiz.id]
    expect(orig_quiz.reload).to be_deleted
    expect(qq.reload.question_data[:question_text]).to eq "Local question"
  end

  it "keeps a selected quiz ID when the destination has no conflicting IDs" do
    cm = @cm
    cm.migration_type = "common_cartridge_importer"
    cm.migration_settings["import_immediately"] = true
    cm.save!

    attachment = native_quiz_attachment
    cm.attachment = attachment
    cm.save!

    cm.queue_migration
    run_jobs

    expect(@course.quizzes.count).to eq 1
    quiz_id = @course.quizzes.first.migration_id
    course_with_teacher(active_all: true)
    cm = @course.content_migrations.create!(user: @teacher, migration_type: "common_cartridge_importer", attachment:)
    cm.migration_settings["import_immediately"] = true

    cm.migration_settings["id_prepender"] = "blah!"
    cm.migration_settings["migration_ids_to_import"] = { "copy" => { "quizzes" => { quiz_id => "1" } } }
    cm.save!
    cm.queue_migration
    run_jobs
    expect(cm.reload).to be_imported
    expect(@course.quizzes.active.pluck(:migration_id)).to eq [quiz_id]
  end

  it "rejects tarballs disguised as cartridge ZIPs before importing questions" do
    cm = @cm
    cm.migration_type = "common_cartridge_importer"
    cm.migration_settings["import_immediately"] = true
    cm.save!

    package_path = File.join("#{File.dirname(__FILE__)}/../fixtures/migration/cc_default_qb_test.tar.gz")
    attachment = Attachment.new
    attachment.context = cm
    attachment.uploaded_data = File.open(package_path, "rb")
    attachment.filename = "file.zip"
    attachment.save!

    cm.attachment = attachment
    cm.save!

    cm.queue_migration
    run_jobs

    expect(cm.reload).to be_failed
    expect(@course.assessment_question_banks).to be_empty
  end

  it "rejects malformed XML with a missing assignment group file" do
    cm = @cm
    cm.migration_type = "canvas_cartridge_importer"
    cm.migration_settings["import_immediately"] = true
    cm.save!

    package_path = File.join("#{File.dirname(__FILE__)}/../fixtures/migration/canvas_cc_utf16_error.zip")
    attachment = Attachment.new
    attachment.context = cm
    attachment.uploaded_data = File.open(package_path, "rb")
    attachment.filename = "file.zip"
    attachment.save!

    cm.attachment = attachment
    cm.save!

    cm.queue_migration
    run_jobs

    expect(cm.reload).to be_failed
    expect(@course.assignments).to be_empty
  end

  context "migrations with skip_job_progress enabled" do
    before :once do
      @account = Account.create!(name: "account")
    end

    def create_migration
      cm = ContentMigration.new(context: @account)
      cm.migration_settings[:migration_type] = "canvas_cartridge_importer"
      cm.migration_settings[:import_immediately] = true
      cm.migration_settings[:no_archive_file] = true
      cm.migration_settings[:skip_import_notification] = true
      cm.migration_settings[:skip_job_progress] = true
      cm.save!
      cm
    end

    it "does not throw an error when checking if blocked by current migration" do
      cm = create_migration
      cm.queue_migration
      cm = create_migration
      expect(cm).to be_blocked_by_current_migration(nil, 0, nil)
    end

    it "does not throw an error checking for blocked migrations on save" do
      cm1 = create_migration
      cm1.queue_migration
      cm2 = create_migration
      cm2.queue_migration
      cm1.workflow_state = "imported"
      expect { cm1.save! }.not_to raise_error
    end
  end

  it "expires migration jobs after 48 hours" do
    cm = @cm
    cm.migration_type = "common_cartridge_importer"
    cm.workflow_state = "created"
    cm.save!
    cm.queue_migration

    expect_any_instance_of(CC::Importer::CCWorker).not_to receive(:perform)
    Timecop.travel(50.hours.from_now) do
      run_jobs
    end

    cm.reload
    expect(cm).to be_failed
    expect(cm.migration_issues).not_to be_empty
    expect(cm.migration_issues.last.error_report.message).to include "job expired"

    cm.queue_migration
    expect(cm.migration_issues).to be_empty
  end

  it "expires import jobs after 48 hours" do
    cm = @cm
    cm.migration_type = "common_cartridge_importer"
    cm.workflow_state = "exported"
    cm.save!
    expect(CC::Importer::CCWorker).not_to receive(:new)
    cm.queue_migration

    expect_any_instance_of(ContentMigration).not_to receive(:import_content)
    Timecop.travel(50.hours.from_now) do
      run_jobs
    end

    cm.reload
    expect(cm).to be_failed
    expect(cm.migration_issues).not_to be_empty
    expect(cm.migration_issues.last.error_report.message).to include "job expired"
  end

  it "delays queueing imports if one in course is already running" do
    cms = []
    Timecop.freeze do
      2.times do
        cm = ContentMigration.new(context: @course, user: @teacher)
        cm.migration_type = "common_cartridge_importer"
        cm.workflow_state = "exported"
        cm.save!
        cm.queue_migration
        cms << cm
      end

      dj = Delayed::Job.last
      expect(dj.tag).to eq "ContentMigration#queue_migration"
      expect(dj.run_at > 30.minutes.from_now).to be_truthy # should run in the future if something goes wrong
    end

    expect_any_instantiation_of(cms[1]).to receive(:queue_migration) do |_plugin, opts|
      expect(opts[:retry_count]).to eq 1
      expect(opts[:expires_at]).to be_present
    end

    run_jobs # even though the requeue is set to happen in the future, it should get run right away after the first one completes
  end

  it "tries to handle zip files with a nested root directory" do
    cm = @cm
    cm.migration_type = "common_cartridge_importer"
    cm.migration_settings["import_immediately"] = true
    cm.save!

    package_path = File.join("#{File.dirname(__FILE__)}/../fixtures/migration/cc_nested.zip")
    attachment = Attachment.new(context: cm, filename: "file.zip")
    attachment.uploaded_data = File.open(package_path, "rb")
    attachment.save!

    cm.update_attribute(:attachment, attachment)
    cm.queue_migration
    run_jobs

    expect(cm.reload.migration_issues).to be_empty
  end

  describe "#expired?" do
    it "marks as expired after X days" do
      ContentMigration.where(id: @cm.id).update_all(created_at: 405.days.ago)
      expect(@cm.reload).to be_expired
    end

    it "does not mark new exports as expired" do
      expect(@cm.reload).not_to be_expired
    end

    it "does not mark as expired if setting is 0" do
      Setting.set("content_migrations_expire_after_days", "0")
      ContentMigration.where(id: @cm.id).update_all(created_at: 405.days.ago)
      expect(@cm.reload).not_to be_expired
    end
  end

  describe "#expired" do
    it "marks as expired after X days" do
      ContentMigration.where(id: @cm.id).update_all(created_at: 405.days.ago)
      expect(ContentMigration.expired.pluck(:id)).to eq [@cm.id]
    end

    it "does not mark new exports as expired" do
      expect(ContentMigration.expired.pluck(:id)).to be_empty
    end

    it "does not mark as expired if setting is 0" do
      Setting.set("content_migrations_expire_after_days", "0")
      ContentMigration.where(id: @cm.id).update_all(created_at: 405.days.ago)
      expect(ContentMigration.expired.pluck(:id)).to be_empty
    end
  end

  describe "#import!" do
    it "passes the selected content to the course importer" do
      data = { "assignments" => [] }
      expect(Importers::CourseContentImporter).to receive(:import_content).with(@cm.context, data, @cm.migration_settings[:migration_ids_to_import], @cm)
      @cm.import!(data)
    end
  end
  context "insert_into_module_id" do
    include_context "course copy"

    it "successfully migrates headers" do
      @module_to = @copy_to.context_modules.create! name: "test"
      @module_from = @copy_from.context_modules.create! name: "test"
      @module_from.add_item(title: "Some subheader", type: "sub_header", indent: 2)
      @module_from.add_item(title: "example", type: "external_url", indent: 3, url: "http://example.com")
      @module_from.add_item(title: "Some Other subheader", type: "sub_header", indent: 2)
      @cm.migration_settings["insert_into_module_id"] = @module_to.id
      @cm.save!
      run_export_and_import
      expect(@cm.warnings).to contain_exactly(/Kept the existing course settings/)
      expect(@module_to.content_tags.pluck(:title, :indent)).to eq([["Some subheader", 2], ["example", 3], ["Some Other subheader", 2]])
    end

    it "successfully migrates quiz assignments without apparent duplication" do
      @module_to = @copy_to.context_modules.create! name: "test"
      @q = @copy_from.quizzes.create! title: "some quiz"
      @q.did_edit
      @q.offer!
      @cm.migration_settings["insert_into_module_id"] = @module_to.id
      @cm.save!
      run_export_and_import
      expect(@cm.warnings).to contain_exactly(/Kept the existing course settings/)
      expect(@module_to.content_tags.pluck(:title)).to eq(["some quiz"])
      expect(@copy_to.assignments.pluck(:title)).to eq(["some quiz"])
      expect(@copy_to.quizzes.pluck(:title)).to eq(["some quiz"])
    end
  end

  context "migration issues" do
    let(:err) { StandardError.new("TestError") }

    it "doesn't overreeact to todo issues" do
      expect do
        @cm.add_todo("test todo", { exception: err })
      end.not_to change { ErrorReport.count }
    end

    it "doesn't overreeact to warning issues" do
      expect do
        @cm.add_warning("test warn", { exception: err })
      end.not_to change { ErrorReport.count }
    end

    it "reports error issues appropriately" do
      expect do
        @cm.add_error("test error", { exception: err })
      end.to change { ErrorReport.count }.by(1)
    end

    it "accepts downgrades for real errors" do
      expect do
        @cm.add_error("test error", { exception: err, issue_level: :warning })
      end.not_to change { ErrorReport.count }
    end

    it "accepts issue level option when failing a migration" do
      expect do
        @cm.fail_with_error!(err, error_message: "foo", issue_level: :warning)
      end.not_to change { ErrorReport.count }
    end
  end

  describe "imported_migration_items_for_insert_type" do
    it "does not explode if the import type isn't in the migration item hash" do
      @cm.migration_settings[:insert_into_module_type] = "assignment"
      output = @cm.imported_migration_items_for_insert_type
      expect(output).to eq([])
    end
  end

  describe "import_class_name" do
    it "converts various forms of name to the proper AR class name" do
      expect(ContentMigration.import_class_name("assignment")).to eq "Assignment"
      expect(ContentMigration.import_class_name("assignments")).to eq "Assignment"
      expect(ContentMigration.import_class_name("attachment")).to eq "Attachment"
      expect(ContentMigration.import_class_name("attachments")).to eq "Attachment"
      expect(ContentMigration.import_class_name("file")).to eq "Attachment"
      expect(ContentMigration.import_class_name("files")).to eq "Attachment"
      expect(ContentMigration.import_class_name("page")).to eq "WikiPage"
      expect(ContentMigration.import_class_name("pages")).to eq "WikiPage"
      expect(ContentMigration.import_class_name("wiki_page")).to eq "WikiPage"
      expect(ContentMigration.import_class_name("wiki_pages")).to eq "WikiPage"
      expect(ContentMigration.import_class_name("quiz")).to eq "Quizzes::Quiz"
      expect(ContentMigration.import_class_name("quizzes")).to eq "Quizzes::Quiz"
      expect(ContentMigration.import_class_name("module")).to eq "ContextModule"
      expect(ContentMigration.import_class_name("modules")).to eq "ContextModule"
      expect(ContentMigration.import_class_name("context_module")).to eq "ContextModule"
      expect(ContentMigration.import_class_name("context_modules")).to eq "ContextModule"
      expect(ContentMigration.import_class_name("module_item")).to eq "ContentTag"
      expect(ContentMigration.import_class_name("module_items")).to eq "ContentTag"
      expect(ContentMigration.import_class_name("content_tag")).to eq "ContentTag"
      expect(ContentMigration.import_class_name("content_tags")).to eq "ContentTag"
    end
  end

  describe "find_source_course_for_import" do
    specs_require_sharding

    before :once do
      @shard1.activate do
        @other_account = Account.create! name: "Source Account"
        @other_account.account_domains.create! host: "pineapple.127.0.0.1.xip.io"
        @other_course = course_factory(account: @other_account)
      end

      @course = course_factory
    end

    it "finds a course when root account global id lines up" do
      @course.full_migration_hash = {
        context_info: {
          course_id: @other_course.local_id,
          root_account_id: @other_account.global_id,
          root_account_uuid: @other_account.uuid
        }
      }
      migration = @course.content_migrations.create!
      migration.find_source_course_for_import
      expect(migration.source_course).to eq @other_course
    end

    it "finds root account by domain when context account id doesn't exist" do
      @course.full_migration_hash = {
        context_info: {
          course_id: @other_course.local_id,
          root_account_id: -1,
          root_account_uuid: @other_account.uuid,
          canvas_domain: "pineapple.127.0.0.1.xip.io"
        }
      }
      migration = @course.content_migrations.create!
      migration.find_source_course_for_import
      expect(migration.source_course).to eq @other_course
    end

    it "finds root account by domain when context global account uuid doesn't match" do
      decoy_account = @shard1.activate { Account.create! }
      @course.full_migration_hash = {
        context_info: {
          course_id: @other_course.local_id,
          root_account_id: decoy_account.global_id,
          root_account_uuid: @other_account.uuid,
          canvas_domain: "pineapple.127.0.0.1.xip.io"
        }
      }
      migration = @course.content_migrations.create!
      migration.find_source_course_for_import
      expect(migration.source_course).to eq @other_course
    end

    it "doesn't find a course when the account uuid doesn't match" do
      @course.full_migration_hash = {
        context_info: {
          course_id: @other_course.local_id,
          root_account_id: @other_account.global_id,
          root_account_uuid: "nope"
        }
      }
      migration = @course.content_migrations.create!
      migration.find_source_course_for_import
      expect(migration.source_course).to be_nil
    end
  end

  describe "asset_map_url" do
    context "when :disable_adding_uuid_verifier_in_api flag is off" do
      before :once do
        Account.default.disable_feature!(:disable_adding_uuid_verifier_in_api)
        # not actually doing a course copy here, just simulating a finished one
        @src = course_factory
        @dst = course_factory
        @old = @src.assignments.create! title: "foo"
        @new = @dst.assignments.create! title: "foo", migration_id: CC::CCHelper.create_key(@old, global: true)

        @old_wp = @src.wiki_pages.create! title: "bar"
        @new_wp = @dst.wiki_pages.create!(
          title: "bar",
          migration_id: CC::CCHelper.create_key(@old_wp, global: true)
        )

        @cm = @dst.content_migrations.build(migration_type: "course_copy_importer", user: @teacher)
        @cm.workflow_state = "imported"
        @cm.source_course = @src
        @cm.save!
      end

      before do
        allow(HostUrl).to receive_messages(default_host: "pineapple.edu", context_hosts: ["apple.edu", "kiwi.edu:8080"])
      end

      it "returns a url to a file containing the asset map" do
        url = @cm.asset_map_url(generate_if_needed: true)

        @cm.reload
        expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
        expect(url).to include "verifier=#{@cm.asset_map_attachment.uuid}"
        expect(@cm.asset_map_attachment.context).to eq @cm
        json = JSON.parse(@cm.asset_map_attachment.open.read)
        old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
        old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
        expect(json).to eq({ "source_course" => @src.id.to_s,
                             "source_host" => "pineapple.edu",
                             "destination_course" => @dst.id.to_s,
                             "destination_hosts" => ["apple.edu", "kiwi.edu"],
                             "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                             "migration_user_uuid" => @cm.user.uuid,
                             "resource_mapping" => {
                               "assignments" => {
                                 @old.id.to_s => @new.id.to_s,
                                 old_migration_id => {
                                   "source" => { "id" => @old.id.to_s },
                                   "destination" => { "id" => @new.id.to_s }
                                 }
                               },
                               "pages" => {
                                 @old_wp.id.to_s => @new_wp.id.to_s,
                                 old_wp_migration_id => {
                                   "source" => {
                                     "id" => @old_wp.id.to_s,
                                     "url" => @old_wp.url.to_s,
                                     "current_lookup_id" => @old_wp.current_lookup_id
                                   },
                                   "destination" => {
                                     "id" => @new_wp.id.to_s,
                                     "url" => @new_wp.url.to_s,
                                     "current_lookup_id" => @new_wp.current_lookup_id
                                   }
                                 }
                               }
                             },
                             "attachment_path_id_lookup" => nil })
      end

      it "returns a url to a file containing the asset map for cartridge imports" do
        @cm.source_course = nil
        @cm.migration_type = "common_cartridge_importer"
        @cm.save!

        url = @cm.asset_map_url(generate_if_needed: true)

        @cm.reload
        expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
        expect(url).to include "verifier=#{@cm.asset_map_attachment.uuid}"
        expect(@cm.asset_map_attachment.context).to eq @cm
        json = JSON.parse(@cm.asset_map_attachment.open.read)
        old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
        old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
        expect(json).to eq({ "source_course" => nil,
                             "source_host" => nil,
                             "destination_course" => @dst.id.to_s,
                             "destination_hosts" => ["apple.edu", "kiwi.edu"],
                             "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                             "migration_user_uuid" => @cm.user.uuid,
                             "resource_mapping" => {
                               "assignments" => {
                                 old_migration_id => {
                                   "source" => {},
                                   "destination" => { "id" => @new.id.to_s }
                                 },
                               },
                               "pages" => {
                                 old_wp_migration_id => {
                                   "source" => {},
                                   "destination" => {
                                     "id" => @new_wp.id.to_s,
                                     "url" => @new_wp.url.to_s,
                                     "current_lookup_id" => @new_wp.current_lookup_id
                                   }
                                 }
                               }
                             },
                             "attachment_path_id_lookup" => nil })
      end

      context "with file_verifiers_for_quiz_links enabled" do
        before do
          Account.site_admin.enable_feature!(:file_verifiers_for_quiz_links)
        end

        it "shows files that were created for quizzes that aren't in Canvas in the asset map" do
          old = attachment_model(context: @src, filename: "foo.txt")
          attachment_model(context: @dst, filename: "foo.txt", migration_id: CC::CCHelper.create_key(old, global: true))
          att = attachment_model(context: @dst, filename: "bar.txt", migration_id: "what_quizzes_put_in_here")

          @cm.asset_map_url(generate_if_needed: true)

          @cm.reload
          json = JSON.parse(@cm.asset_map_attachment.open.read)
          expect(json["resource_mapping"]["files"]).to include({
                                                                 "what_quizzes_put_in_here" => {
                                                                   "source" => {},
                                                                   "destination" => {
                                                                     "id" => att.id.to_s,
                                                                     "media_entry_id" => nil,
                                                                     "uuid" => att.uuid
                                                                   },
                                                                 },
                                                               })
        end
      end

      it "shows files that were created for quizzes that aren't in Canvas in the asset map" do
        old = attachment_model(context: @src, filename: "foo.txt")
        attachment_model(context: @dst, filename: "foo.txt", migration_id: CC::CCHelper.create_key(old, global: true))
        att = attachment_model(context: @dst, filename: "bar.txt", migration_id: "what_quizzes_put_in_here")

        @cm.asset_map_url(generate_if_needed: true)

        @cm.reload
        json = JSON.parse(@cm.asset_map_attachment.open.read)
        expect(json["resource_mapping"]["files"]["what_quizzes_put_in_here"]["destination"]).not_to include({ "uuid" => att.uuid })
      end

      context "when the permanent_page_links flag is on" do
        before do
          Account.site_admin.enable_feature!(:permanent_page_links)
        end

        after do
          Account.site_admin.disable_feature!(:permanent_page_links)
        end

        it "returns a url to a file containing the asset map" do
          url = @cm.asset_map_url(generate_if_needed: true)

          @cm.reload
          expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
          expect(url).to include "verifier=#{@cm.asset_map_attachment.uuid}"
          expect(@cm.asset_map_attachment.context).to eq @cm
          json = JSON.parse(@cm.asset_map_attachment.open.read)
          old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
          old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
          expect(json).to eq({ "source_course" => @src.id.to_s,
                               "source_host" => "pineapple.edu",
                               "destination_course" => @dst.id.to_s,
                               "destination_hosts" => ["apple.edu", "kiwi.edu"],
                               "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                               "migration_user_uuid" => @cm.user.uuid,
                               "resource_mapping" => {
                                 "assignments" => {
                                   @old.id.to_s => @new.id.to_s,
                                   old_migration_id => {
                                     "source" => { "id" => @old.id.to_s },
                                     "destination" => { "id" => @new.id.to_s }
                                   }
                                 },
                                 "pages" => {
                                   @old_wp.id.to_s => @new_wp.id.to_s,
                                   old_wp_migration_id => {
                                     "source" => {
                                       "id" => @old_wp.id.to_s,
                                       "url" => @old_wp.url.to_s,
                                       "current_lookup_id" => @old_wp.current_lookup_id
                                     },
                                     "destination" => {
                                       "id" => @new_wp.id.to_s,
                                       "url" => @new_wp.url.to_s,
                                       "current_lookup_id" => @new_wp.current_lookup_id
                                     }
                                   }
                                 }
                               },
                               "attachment_path_id_lookup" => nil })
        end

        it "returns a url to a file containing the asset map for cartridge imports" do
          @cm.source_course = nil
          @cm.migration_type = "common_cartridge_importer"
          @cm.save!

          url = @cm.asset_map_url(generate_if_needed: true)

          @cm.reload
          expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
          expect(url).to include "verifier=#{@cm.asset_map_attachment.uuid}"
          expect(@cm.asset_map_attachment.context).to eq @cm
          json = JSON.parse(@cm.asset_map_attachment.open.read)
          old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
          old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
          expect(json).to eq({ "source_course" => nil,
                               "source_host" => nil,
                               "destination_course" => @dst.id.to_s,
                               "destination_hosts" => ["apple.edu", "kiwi.edu"],
                               "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                               "migration_user_uuid" => @cm.user.uuid,
                               "resource_mapping" => {
                                 "assignments" => {
                                   old_migration_id => {
                                     "source" => {},
                                     "destination" => { "id" => @new.id.to_s }
                                   }
                                 },
                                 "pages" => {
                                   old_wp_migration_id => {
                                     "source" => {},
                                     "destination" => {
                                       "id" => @new_wp.id.to_s,
                                       "url" => @new_wp.url.to_s,
                                       "current_lookup_id" => @new_wp.current_lookup_id
                                     }
                                   }
                                 }
                               },
                               "attachment_path_id_lookup" => nil })
        end
      end
    end

    context "when the :disable_adding_uuid_verifier_in_api flag is on" do
      before :once do
        # not actually doing a course copy here, just simulating a finished one
        @src = course_factory
        @dst = course_factory
        @old = @src.assignments.create! title: "foo"
        @new = @dst.assignments.create! title: "foo", migration_id: CC::CCHelper.create_key(@old, global: true)

        @old_wp = @src.wiki_pages.create! title: "bar"
        @new_wp = @dst.wiki_pages.create!(
          title: "bar",
          migration_id: CC::CCHelper.create_key(@old_wp, global: true)
        )

        @cm = @dst.content_migrations.build(migration_type: "course_copy_importer", user: @teacher)
        @cm.workflow_state = "imported"
        @cm.source_course = @src
        @cm.save!
      end

      before do
        allow(HostUrl).to receive_messages(default_host: "pineapple.edu", context_hosts: ["apple.edu", "kiwi.edu:8080"])
      end

      it "returns a url to a file containing the asset map" do
        url = @cm.asset_map_url(generate_if_needed: true)

        @cm.reload
        expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
        expect(url).not_to include "verifier=#{@cm.asset_map_attachment.uuid}"
        expect(@cm.asset_map_attachment.context).to eq @cm
        json = JSON.parse(@cm.asset_map_attachment.open.read)
        old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
        old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
        expect(json).to eq({ "source_course" => @src.id.to_s,
                             "source_host" => "pineapple.edu",
                             "destination_course" => @dst.id.to_s,
                             "destination_hosts" => ["apple.edu", "kiwi.edu"],
                             "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                             "migration_user_uuid" => @cm.user.uuid,
                             "resource_mapping" => {
                               "assignments" => {
                                 @old.id.to_s => @new.id.to_s,
                                 old_migration_id => {
                                   "source" => { "id" => @old.id.to_s },
                                   "destination" => { "id" => @new.id.to_s }
                                 }
                               },
                               "pages" => {
                                 @old_wp.id.to_s => @new_wp.id.to_s,
                                 old_wp_migration_id => {
                                   "source" => {
                                     "id" => @old_wp.id.to_s,
                                     "url" => @old_wp.url.to_s,
                                     "current_lookup_id" => @old_wp.current_lookup_id
                                   },
                                   "destination" => {
                                     "id" => @new_wp.id.to_s,
                                     "url" => @new_wp.url.to_s,
                                     "current_lookup_id" => @new_wp.current_lookup_id
                                   }
                                 }
                               }
                             },
                             "attachment_path_id_lookup" => nil })
      end

      it "returns a url to a file containing the asset map for cartridge imports" do
        @cm.source_course = nil
        @cm.migration_type = "common_cartridge_importer"
        @cm.save!

        url = @cm.asset_map_url(generate_if_needed: true)

        @cm.reload
        expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
        expect(url).not_to include "verifier=#{@cm.asset_map_attachment.uuid}"
        expect(@cm.asset_map_attachment.context).to eq @cm
        json = JSON.parse(@cm.asset_map_attachment.open.read)
        old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
        old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
        expect(json).to eq({ "source_course" => nil,
                             "source_host" => nil,
                             "destination_course" => @dst.id.to_s,
                             "destination_hosts" => ["apple.edu", "kiwi.edu"],
                             "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                             "migration_user_uuid" => @cm.user.uuid,
                             "resource_mapping" => {
                               "assignments" => {
                                 old_migration_id => {
                                   "source" => {},
                                   "destination" => { "id" => @new.id.to_s }
                                 },
                               },
                               "pages" => {
                                 old_wp_migration_id => {
                                   "source" => {},
                                   "destination" => {
                                     "id" => @new_wp.id.to_s,
                                     "url" => @new_wp.url.to_s,
                                     "current_lookup_id" => @new_wp.current_lookup_id
                                   }
                                 }
                               }
                             },
                             "attachment_path_id_lookup" => nil })
      end

      context "with file_verifiers_for_quiz_links enabled" do
        before do
          Account.site_admin.enable_feature!(:file_verifiers_for_quiz_links)
        end

        it "shows files that were created for quizzes that aren't in Canvas in the asset map" do
          old = attachment_model(context: @src, filename: "foo.txt")
          attachment_model(context: @dst, filename: "foo.txt", migration_id: CC::CCHelper.create_key(old, global: true))
          att = attachment_model(context: @dst, filename: "bar.txt", migration_id: "what_quizzes_put_in_here")

          @cm.asset_map_url(generate_if_needed: true)

          @cm.reload
          json = JSON.parse(@cm.asset_map_attachment.open.read)
          expect(json["resource_mapping"]["files"]).to include({
                                                                 "what_quizzes_put_in_here" => {
                                                                   "source" => {},
                                                                   "destination" => {
                                                                     "id" => att.id.to_s,
                                                                     "media_entry_id" => nil,
                                                                     "uuid" => att.uuid
                                                                   },
                                                                 },
                                                               })
        end
      end

      it "shows files that were created for quizzes that aren't in Canvas in the asset map" do
        old = attachment_model(context: @src, filename: "foo.txt")
        attachment_model(context: @dst, filename: "foo.txt", migration_id: CC::CCHelper.create_key(old, global: true))
        att = attachment_model(context: @dst, filename: "bar.txt", migration_id: "what_quizzes_put_in_here")

        @cm.asset_map_url(generate_if_needed: true)

        @cm.reload
        json = JSON.parse(@cm.asset_map_attachment.open.read)
        expect(json["resource_mapping"]["files"]["what_quizzes_put_in_here"]["destination"]).not_to include({ "uuid" => att.uuid })
      end

      context "when the permanent_page_links flag is on" do
        before do
          Account.site_admin.enable_feature!(:permanent_page_links)
        end

        after do
          Account.site_admin.disable_feature!(:permanent_page_links)
        end

        it "returns a url to a file containing the asset map" do
          url = @cm.asset_map_url(generate_if_needed: true)

          @cm.reload
          expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
          expect(url).not_to include "verifier=#{@cm.asset_map_attachment.uuid}"
          expect(@cm.asset_map_attachment.context).to eq @cm
          json = JSON.parse(@cm.asset_map_attachment.open.read)
          old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
          old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
          expect(json).to eq({ "source_course" => @src.id.to_s,
                               "source_host" => "pineapple.edu",
                               "destination_course" => @dst.id.to_s,
                               "destination_hosts" => ["apple.edu", "kiwi.edu"],
                               "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                               "migration_user_uuid" => @cm.user.uuid,
                               "resource_mapping" => {
                                 "assignments" => {
                                   @old.id.to_s => @new.id.to_s,
                                   old_migration_id => {
                                     "source" => { "id" => @old.id.to_s },
                                     "destination" => { "id" => @new.id.to_s }
                                   }
                                 },
                                 "pages" => {
                                   @old_wp.id.to_s => @new_wp.id.to_s,
                                   old_wp_migration_id => {
                                     "source" => {
                                       "id" => @old_wp.id.to_s,
                                       "url" => @old_wp.url.to_s,
                                       "current_lookup_id" => @old_wp.current_lookup_id
                                     },
                                     "destination" => {
                                       "id" => @new_wp.id.to_s,
                                       "url" => @new_wp.url.to_s,
                                       "current_lookup_id" => @new_wp.current_lookup_id
                                     }
                                   }
                                 }
                               },
                               "attachment_path_id_lookup" => nil })
        end

        it "returns a url to a file containing the asset map for cartridge imports" do
          @cm.source_course = nil
          @cm.migration_type = "common_cartridge_importer"
          @cm.save!

          url = @cm.asset_map_url(generate_if_needed: true)

          @cm.reload
          expect(url).to include "/files/#{@cm.asset_map_attachment.id}/download"
          expect(url).not_to include "verifier=#{@cm.asset_map_attachment.uuid}"
          expect(@cm.asset_map_attachment.context).to eq @cm
          json = JSON.parse(@cm.asset_map_attachment.open.read)
          old_migration_id = CC::CCHelper.create_key(@old.class.asset_string(@old.id), global: true)
          old_wp_migration_id = CC::CCHelper.create_key(@old_wp.class.asset_string(@old_wp.id), global: true)
          expect(json).to eq({ "source_course" => nil,
                               "source_host" => nil,
                               "destination_course" => @dst.id.to_s,
                               "destination_hosts" => ["apple.edu", "kiwi.edu"],
                               "destination_root_folder" => Folder.root_folders(@dst).first.name + "/",
                               "migration_user_uuid" => @cm.user.uuid,
                               "resource_mapping" => {
                                 "assignments" => {
                                   old_migration_id => {
                                     "source" => {},
                                     "destination" => { "id" => @new.id.to_s }
                                   }
                                 },
                                 "pages" => {
                                   old_wp_migration_id => {
                                     "source" => {},
                                     "destination" => {
                                       "id" => @new_wp.id.to_s,
                                       "url" => @new_wp.url.to_s,
                                       "current_lookup_id" => @new_wp.current_lookup_id
                                     }
                                   }
                                 }
                               },
                               "attachment_path_id_lookup" => nil })
        end
      end
    end
  end

  context "creating attachment associations" do
    include_context "course copy"

    it "associates imported syllabus, assignment and page links with the destination files" do
      course_file = @copy_from.attachments.create!(uploaded_data: fixture_file_upload("test_image.jpg"), display_name: "instructions.jpg")
      user_file = @teacher.attachments.create!(uploaded_data: fixture_file_upload("cn_image.jpg"), display_name: "example.jpg")
      course_image = %(<img src="/courses/#{@copy_from.id}/files/#{course_file.id}/preview">)
      user_image = %(<img src="/users/#{@teacher.id}/files/#{user_file.id}/preview">)
      @copy_from.update!(syllabus_body: course_image, updating_user: @teacher)
      @copy_from.assignments.create!(title: "Contest", description: course_image + user_image, updating_user: @teacher)
      @copy_from.wiki_pages.create!(title: "Instructions", body: course_image + user_image, saving_user: @teacher)

      run_export_and_import

      instructions = @copy_to.attachments.find_by!(migration_id: mig_id(course_file))
      example = @copy_to.attachments.find_by!(migration_id: mig_id(user_file))
      expect(@copy_to.attachment_associations.pluck(:attachment_id)).to contain_exactly(instructions.id)
      assignment = @copy_to.assignments.find_by!(title: "Contest")
      page = @copy_to.wiki_pages.find_by!(title: "Instructions")
      [assignment, page].each do |item|
        expect(item.attachment_associations.pluck(:attachment_id)).to contain_exactly(instructions.id, example.id)
      end
    end

    # Portable archives reject verifier URLs. Exercise legacy links at the
    # association step, after the migration has resolved its content links.
    def associate_page_files(*links)
      page = @copy_to.wiki_pages.create!(title: "References", importing: true, body: links.join)
      @cm.add_imported_item(page)
      @cm.create_attachment_associations
      page.attachment_associations.reload.pluck(:attachment_id)
    end

    def file_link(file, verifier: file.uuid)
      %(<a href="/#{file.context_type.tableize}/#{file.context_id}/files/#{file.id}/download?verifier=#{verifier}">File</a>)
    end

    it "associates only the user file whose own verifier matches" do
      owner = user_factory
      allowed = attachment_with_context(owner)
      denied = attachment_with_context(owner)
      expect(associate_page_files(file_link(allowed), file_link(denied, verifier: allowed.uuid))).to contain_exactly(allowed.id)
    end

    it "does not associate a file belonging to a different course even with its verifier" do
      local = attachment_with_context(@copy_to)
      foreign = attachment_with_context(@copy_from)
      expect(associate_page_files(file_link(local), file_link(foreign))).to contain_exactly(local.id)
    end

    context "with sharding" do
      specs_require_sharding

      it "associates user files with matching verifiers across shards" do
        local = attachment_with_context(user_factory)
        remote = @shard1.activate { attachment_with_context(user_factory) }
        expect(associate_page_files(file_link(local), file_link(remote))).to contain_exactly(local.id, remote.id)
      end
    end
  end

  describe "find_most_recent_by_course_ids" do
    specs_require_sharding

    before :once do
      @shard1.activate do
        @other_account = Account.create! name: "Source Account"
        @other_account.account_domains.create! host: "pineapple.127.0.0.1.xip.io"
        @other_course_cross_shard = course_factory(account: @other_account)
      end

      @source_course = course_factory

      @other_course_a = course_factory
      @other_course_b = course_factory
    end

    it "returns the correct content migration" do
      cm_to_a = ContentMigration.create!(source_course: @source_course, context: @other_course_a)
      ContentMigration.create!(source_course: @source_course, context: @other_course_b)

      expect(ContentMigration.find_most_recent_by_course_ids(@source_course.id, @other_course_a)&.id).to eq cm_to_a.id
    end

    it "works with global ids" do
      cm_to_a = ContentMigration.create!(source_course: @source_course, context: @other_course_a)
      ContentMigration.create!(source_course: @source_course, context: @other_course_b)

      expect(ContentMigration.find_most_recent_by_course_ids(@source_course.global_id, @other_course_a.global_id)&.id).to eq cm_to_a.id
    end

    it "works cross shard" do
      ContentMigration.create!(source_course: @source_course, context: @other_course_a)
      @shard1.activate do
        cm_to_cross_shard = ContentMigration.create!(source_course: @source_course, context: @other_course_cross_shard)
        expect(ContentMigration.find_most_recent_by_course_ids(@source_course.global_id, @other_course_cross_shard.global_id)&.id).to eq cm_to_cross_shard.id
      end
    end

    it "returns the most recently finished" do
      ContentMigration.create!(source_course: @source_course, context: @other_course_a, finished_at: 1.year.ago)
      cm_to_a_more_recent = ContentMigration.create!(source_course: @source_course, context: @other_course_a, finished_at: 1.day.ago)

      expect(ContentMigration.find_most_recent_by_course_ids(@source_course.id, @other_course_a)&.id).to eq cm_to_a_more_recent.id
    end
  end

  context "media cartridge migration" do
    include_context "course copy"

    def mig_id(obj)
      CC::CCHelper.create_key(obj, global: true)
    end

    before do
      # Save empty course as target
      @copy_to = @course

      # Set up new course as source
      course_with_teacher(active_all: true)
      @copy_from = @course
      root = Folder.root_folders(@copy_from).first
      uploaded_media_folder = root.sub_folders.create!(name: "Uploaded Media", context: @copy_from)
      att1_file = stub_file_data("first.webm", "asdf", "video/mp4")
      att2_file = stub_file_data("second.webm", "asdf", "video/mp4")
      @att1 = Attachment.create!(filename: "first.webm", uploaded_data: att1_file, folder: uploaded_media_folder, context: @copy_from, media_entry_id: "m-media_id_1")
      @att2 = Attachment.create!(filename: "second.webm", uploaded_data: att2_file, folder: uploaded_media_folder, context: @copy_from, media_entry_id: "m-media_id_2")
      MediaObject.create!(attachment_id: @att1.id, media_id: "m-media_id_1")
      MediaObject.create!(attachment_id: @att2.id, media_id: "m-media_id_2")
      @copy_from.wiki_pages.create! title: "wp1", body: "<iframe data-media-type=\"audio\" data-media-id=\"#{@att1.media_entry_id}\" src=\"/media_attachments_iframe/#{@att1.id}?type=audio\"></iframe>", saving_user: @teacher
      @copy_from.wiki_pages.create! title: "wp2", body: "<iframe data-media-type=\"video\" data-media-id=\"#{@att2.media_entry_id}\" src=\"/media_attachments_iframe/#{@att2.id}?type=video\"></iframe>", saving_user: @teacher

    end

    it "properly migrates webm embeds" do
      run_export_and_import
      destination_att1 = @copy_to.attachments.find_by(migration_id: mig_id(@att1))
      destination_att2 = @copy_to.attachments.find_by(migration_id: mig_id(@att2))
      expect(destination_att1.media_entry_id).to be_truthy
      expect(destination_att2.media_entry_id).to be_truthy
      @zip_file = Zip::File.open(@copy_from.content_exports.last.attachment.open.path)
      expect(@copy_to.wiki_pages.first.body).to eq(%(<iframe data-media-type="audio" data-media-id="#{destination_att1.media_entry_id}" loading="lazy" src="/media_attachments_iframe/#{destination_att1.id}?embedded=true&amp;type=audio"></iframe>))
      expect(@copy_to.wiki_pages.last.body).to eq(%(<iframe data-media-type="video" data-media-id="#{destination_att2.media_entry_id}" loading="lazy" src="/media_attachments_iframe/#{destination_att2.id}?embedded=true&amp;type=video"></iframe>))
      expect(@zip_file.find_entry("web_resources/Uploaded Media/first.webm")).not_to be_nil
      expect(@zip_file.find_entry("web_resources/Uploaded Media/second.webm")).not_to be_nil
    end

    it "properly migrates media files without extensions" do
      att1_file = fixture_file_upload("292")
      @att1.update(filename: "first", display_name: "first", uploaded_data: att1_file)

      run_export_and_import

      destination_att1 = @copy_to.attachments.find_by(migration_id: mig_id(@att1))
      expect(destination_att1.media_entry_id).not_to be_nil
      expect(destination_att1.content_type).to eq "audio/mpeg"
    end
  end

  context "old media exports with deleted assignments" do
    it "retains the destination media object attachment" do
      archive_file_path = File.join(File.dirname(__FILE__) + "/../fixtures/migration/rcx-1949.imscc")
      unzipped_file_path = create_temp_dir!
      converter = CC::Importer::Canvas::Converter.new(export_archive_path: archive_file_path, course_name: "oi", base_download_dir: unzipped_file_path)
      converter.export
      @course_data = converter.course.with_indifferent_access

      @cm.migration_type = "canvas_cartridge_importer"
      @cm.migration_settings[:migration_ids_to_import] = { copy: {} }
      Importers::CourseContentImporter.import_content(@course, @course_data, nil, @cm)
      run_jobs
      expect(@course.attachments.last.media_entry_id).not_to eq("maybe")
      expect(@course.attachments.last.file_state).not_to eq("deleted")
    end
  end

  context "imported_asset_id_map" do
    before :once do
      # not actually doing a course copy here, just simulating a finished one
      @src = course_factory
      @dst = course_factory
      @old_assignment = @src.assignments.create! title: "foo"
      @new_assignment = @dst.assignments.create! title: "foo", migration_id: CC::CCHelper.create_key(@old_assignment, global: true)

      @old_wp = @src.wiki_pages.create! title: "bar"
      @new_wp = @dst.wiki_pages.create!(
        title: "bar",
        migration_id: CC::CCHelper.create_key(@old_wp, global: true)
      )

      @cm = @dst.content_migrations.build(migration_type: "course_copy_importer", user: @teacher)
      @cm.migration_settings[:imported_assets] = {
        "Assignment" => @new_assignment.id.to_s,
        "WikiPage" => @new_wp.id.to_s,
      }
      @cm.workflow_state = "imported"
      @cm.source_course = @src
      @cm.save!
    end

    it "returns a hash mapping the source asset IDs to the destination asset IDs" do
      expect(@cm.imported_asset_id_map).to eq({
                                                "Assignment" => { @old_assignment.id => @new_assignment.id },
                                                "WikiPage" => { @old_wp.id => @new_wp.id }
                                              })
    end

    it "ignores assets that can't be mapped" do
      @cm.migration_settings[:imported_assets]["unknown_asset"] = []
      @cm.save!
      expect(@cm.imported_asset_id_map).to eq({
                                                "Assignment" => { @old_assignment.id => @new_assignment.id },
                                                "WikiPage" => { @old_wp.id => @new_wp.id }
                                              })
    end
  end

  describe "#import_module?" do
    it "returns true if explicitly importing module" do
      mig_id = "123"
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: {
          modules: { mig_id => "1" },
        }
      }
      expect(@cm.import_module?(mig_id)).to be true
      expect(@cm.import_module?("foo")).to be false
    end

    it "returns true if explicitly importing context_module" do
      mig_id = "123"
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: {
          context_modules: { mig_id => "1" },
        }
      }
      expect(@cm.import_module?(mig_id)).to be true
    end

    it "returns true if importing all modules" do
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: { all_modules: true }
      }
      expect(@cm.import_module?("anything")).to be true
    end

    it "returns true if importing all context_modules" do
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: { all_context_modules: true }
      }
      expect(@cm.import_module?("anything")).to be true
    end

    it "returns true if importing everything" do
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: { everything: true }
      }
      expect(@cm.import_module?("anything")).to be true
    end
  end

  describe "#import_module_item?" do
    it "returns true if importing all module items" do
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: { all_module_items: true }
      }
      expect(@cm.import_module_item?("anything")).to be true
    end

    it "returns true if explicitly importing items" do
      mig_id = "123"
      @cm.migration_settings[:migration_ids_to_import] = {
        copy: { module_items: { mig_id => "1" } }
      }
      expect(@cm.import_module_item?(mig_id)).to be true
      expect(@cm.import_module_item?("other")).to be false
    end
  end
end
