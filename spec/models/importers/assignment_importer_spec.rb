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
#

require_relative "../../import_helper"

describe "Importing assignments" do
  let(:migration_id) { "ib4834d160d180e2e91572e8b9e3b1bc6" }
  let(:default_input_assignment_hash) do
    {
      "migration_id" => migration_id,
      "assignment_group_migration_id" => "i2bc4b8ea8fac88f1899e5e95d76f3004",
      "grading_standard_migration_id" => nil,
      "rubric_migration_id" => nil,
      "rubric_id" => nil,
      "quiz_migration_id" => nil,
      "workflow_state" => "published",
      "title" => "",
      "grading_type" => "points",
      "submission_types" => "none",
      "muted" => false,
      "due_at" => 1_401_947_999_000,
      "position" => 6
    }
  end
  let(:date_shift_options_settings) do
    {
      migration_settings: {
        date_shift_options: {
          old_start_date: "2023-01-01",
          old_end_date: "2023-12-31",
          new_start_date: "2024-01-01",
          new_end_date: "2024-12-31"
        }
      }
    }
  end

  it "rejects a divergent deadline before importing the assignment" do
    course_model
    migration = @course.content_migrations.create!
    data = default_input_assignment_hash.merge(assignment_overrides: [{ set_type: "CourseSection", set_id: @course.default_section.id, due_at: "2027-02-01T12:00:00Z" }])
    expect do
      Importers::AssignmentImporter.import_from_migration(data, @course, migration)
    end.to raise_error(ArgumentError, /custom due_at/)
    expect(@course.assignments.where(migration_id:)).not_to exist
  end

  describe "assignment field setting" do
    describe "time_zone_edited" do
      context "when time_zone_edited provided" do
        let(:expected_time_zone_edited) { "Mountain Time (US & Canada)" }
        let(:input_hash) { { **default_input_assignment_hash, time_zone_edited: expected_time_zone_edited } }

        it "should set time_zone_edited" do
          course_model
          migration = @course.content_migrations.create!
          Importers::AssignmentImporter.import_from_migration(input_hash, @course, migration)
          assignment = @course.assignments.where(migration_id:).first
          expect(assignment.time_zone_edited).to eq expected_time_zone_edited
        end
      end

      context "when time_zone_edited is missing" do
        let(:input_hash) { { **default_input_assignment_hash } }

        it "should set time_zone_edited" do
          course_model
          migration = @course.content_migrations.create!
          Importers::AssignmentImporter.import_from_migration(input_hash, @course, migration)
          assignment = @course.assignments.where(migration_id:).first
          expect(assignment.time_zone_edited).to be_blank
        end
      end
    end

    describe "import_from_migration date shift saving method" do
      subject { Importers::AssignmentImporter.import_from_migration(default_input_assignment_hash, course, migration, item) }

      let(:course) { course_model }
      let(:migration) { course.content_migrations.create! }
      let(:item) { course.assignments.temp_record }

      context "when FF pre_date_shift_for_assignment_importing enabled" do
        before do
          Account.site_admin.enable_feature!(:pre_date_shift_for_assignment_importing)
        end

        it "should use the try_to_save_with_date_shift method" do
          expect(Importers::AssignmentImporter)
            .to receive(:try_to_save_with_date_shift).with(kind_of(Assignment), migration).and_call_original
          subject
        end

      end

      context "when FF pre_date_shift_for_assignment_importing disabled" do
        it "should not use the try_to_save_with_date_shift method" do
          expect(Importers::AssignmentImporter).not_to receive(:try_to_save_with_date_shift)
          subject
        end

      end
    end
  end

  SYSTEMS.each do |system|
    next unless import_data_exists? system, "assignment"

    it "imports assignments for #{system}" do
      data = get_import_data(system, "assignment")
      context = get_import_context(system)
      migration = context.content_migrations.create!

      data[:assignments_to_import] = {}
      expect do
        expect(Importers::AssignmentImporter.import_from_migration(data, context, migration)).to be_nil
      end.not_to change(Assignment, :count)

      data[:assignments_to_import][data[:migration_id]] = true
      expect do
        Importers::AssignmentImporter.import_from_migration(data, context, migration)
        Importers::AssignmentImporter.import_from_migration(data, context, migration)
      end.to change(Assignment, :count).by(1)
      a = Assignment.where(migration_id: data[:migration_id]).first

      expect(a.title).to eq data[:title]
      expect(a.description).to include(data[:instructions]) if data[:instructions]
      expect(a.description).to include(data[:description]) if data[:description]
      a.due_at = Time.zone.at(data[:due_date].to_i / 1000)
      expect(a.points_possible).to eq data[:grading][:points_possible].to_f
    end
  end

  it "imports grading information when rubric is included" do
    file_data = get_import_data("", "assignment")
    context = get_import_context("")
    migration = context.content_migrations.create!

    assignment_hash = file_data.find { |h| h["migration_id"] == "4469882339231" }.with_indifferent_access

    rubric = rubric_model(context:)
    rubric.migration_id = assignment_hash[:grading][:rubric_id]
    rubric.points_possible = 42
    rubric.save!

    Importers::AssignmentImporter.import_from_migration(assignment_hash, context, migration)
    a = Assignment.where(migration_id: assignment_hash[:migration_id]).first
    expect(a.points_possible).to eq rubric.points_possible
  end

  it "imports association settings when rubric is included" do
    file_data = get_import_data("", "assignment")
    context = get_import_context("")
    migration = context.content_migrations.create!

    assignment_hash = file_data.find { |h| h["migration_id"] == "4469882339231" }.with_indifferent_access
    rubric_model({ context:, migration_id: assignment_hash[:grading][:rubric_id] })
    assignment_hash[:rubric_use_for_grading] = true
    assignment_hash[:rubric_hide_points] = true

    Importers::AssignmentImporter.import_from_migration(assignment_hash, context, migration)
    ra = Assignment.where(migration_id: assignment_hash[:migration_id]).first.rubric_association
    expect(ra.use_for_grading).to be true
    expect(ra.hide_points).to be true
  end

  it "does not update the association count when importing an assignment" do
    file_data = get_import_data("", "assignment")
    context = get_import_context("")
    migration = context.content_migrations.create!

    assignment_hash = file_data.find { |h| h["migration_id"] == "4469882339231" }.with_indifferent_access
    rubric_model({ context:, migration_id: assignment_hash[:grading][:rubric_id] })
    assignment_hash[:rubric_use_for_grading] = true
    assignment_hash[:rubric_hide_points] = true

    expect(Rubric).not_to receive(:update_association_count)
    Importers::AssignmentImporter.import_from_migration(assignment_hash, context, migration)
    rubric = Rubric.find(@rubric.id)
    expect(rubric.association_count).to eq 0
    expect(rubric.read_only).to be false
  end

  describe "migrate_assignment_group_categories" do
    context "with feature off" do
      it "imports group category into existing group with same name when marked as a group assignment" do
        file_data = get_import_data("", "assignment")
        context = get_import_context("")
        assignment_hash = file_data.find { |h| h["migration_id"] == "4469882339232" }.with_indifferent_access
        migration = context.content_migrations.create!
        gc = context.group_categories.create! name: assignment_hash[:group_category]

        Importers::AssignmentImporter.import_from_migration(assignment_hash, context, migration)
        a = Assignment.where(migration_id: assignment_hash[:migration_id]).first
        expect(a).to be_has_group_category
        expect(a.group_category).to eq gc
      end
    end

    context "with feature on" do
      before do
        Account.default.enable_feature!(:migrate_assignment_group_categories)
      end

      it "copies group category" do
        file_data = get_import_data("", "assignment")
        context = get_import_context("")
        assignment_hash = file_data.find { |h| h["migration_id"] == "4469882339232" }.with_indifferent_access
        migration = context.content_migrations.create!

        Importers::AssignmentImporter.import_from_migration(assignment_hash, context, migration)
        a = Assignment.where(migration_id: assignment_hash[:migration_id]).first
        expect(a).to be_has_group_category
        expect(a.group_category.name).to eq "A Team"
        expect(context.group_categories.where(name: "Project Groups")).to be_empty
      end
    end
  end

  it "infers the default name when importing a nameless assignment" do
    course_model
    migration = @course.content_migrations.create!
    Importers::AssignmentImporter.import_from_migration(default_input_assignment_hash, @course, migration)
    assignment = @course.assignments.where(migration_id:).first
    expect(assignment.title).to eq "untitled assignment"
  end

  it "does not explode if it tries to import negative points possible" do
    course_model
    assign_hash = {
      "migration_id" => migration_id,
      "assignment_group_migration_id" => "i2bc4b8ea8fac88f1899e5e95d76f3004",
      "workflow_state" => "published",
      "title" => "weird negative assignment",
      "grading_type" => "points",
      "submission_types" => "none",
      "points_possible" => -42
    }
    migration = @course.content_migrations.create!
    allow(migration).to receive(:date_shift_options).and_return(true)
    Importers::AssignmentImporter.import_from_migration(assign_hash, @course, migration)
    assignment = @course.assignments.where(migration_id:).first
    expect(assignment.points_possible).to eq 0
  end

  it "does not clear dates if these are null in the source hash" do
    course_model
    assign_hash = {
      "migration_id" => migration_id,
      "assignment_group_migration_id" => "i2bc4b8ea8fac88f1899e5e95d76f3004",
      "workflow_state" => "published",
      "title" => "date clobber or not",
      "grading_type" => "points",
      "submission_types" => "none",
      "points_possible" => 10,
      "due_at" => nil,
      "lock_at" => nil,
      "unlock_at" => nil
    }
    migration = @course.content_migrations.create!
    assignment = @course.assignments.create! title: "test", due_at: Time.zone.now, unlock_at: 1.day.ago, lock_at: 1.day.from_now, migration_id: "ib4834d160d180e2e91572e8b9e3b1bc6"
    Importers::AssignmentImporter.import_from_migration(assign_hash, @course, migration)
    assignment.reload
    expect(assignment.title).to eq "date clobber or not"
    expect(assignment.due_at).not_to be_nil
    expect(assignment.unlock_at).not_to be_nil
    expect(assignment.lock_at).not_to be_nil
  end

  describe "post_policy" do
    let(:course) { Course.create! }
    let(:migration) { course.content_migrations.create! }
    let(:assignment_hash) do
      {
        "migration_id" => migration_id,
        "post_policy" => { "post_manually" => false }
      }.with_indifferent_access
    end

    let(:imported_assignment) do
      Importers::AssignmentImporter.import_from_migration(assignment_hash, course, migration)
      course.assignments.find_by(migration_id:)
    end

    it "sets the assignment to manually-posted if post_policy['post_manually'] is true" do
      assignment_hash[:post_policy][:post_manually] = true
      expect(imported_assignment.post_policy).to be_post_manually
    end

    it "sets the assignment to manually-posted if the assignment is anonymous" do
      assignment_hash.delete(:post_policy)
      assignment_hash[:anonymous_grading] = true
      expect(imported_assignment.post_policy).to be_post_manually
    end

    it "sets the assignment to manually-posted if the assignment is moderated" do
      assignment_hash.delete(:post_policy)
      assignment_hash[:moderated_grading] = true
      assignment_hash[:grader_count] = 2
      expect(imported_assignment.post_policy).to be_post_manually
    end

    it "sets the assignment to auto-posted if post_policy['post_manually'] is false and not anonymous or moderated" do
      expect(imported_assignment.post_policy).not_to be_post_manually
    end

    it "does not update the assignment's post policy if no post_policy element is present and not anonymous or moderated" do
      assignment_hash.delete(:post_policy)
      expect(imported_assignment.post_policy).not_to be_post_manually
    end
  end

  describe "#try_to_save_with_date_shift" do
    subject do
      Importers::AssignmentImporter.try_to_save_with_date_shift(item, migration)
    end

    let(:course) { Course.create! }
    let(:migration) { course.content_migrations.create!(date_shift_options_settings) }
    # This is not saved at this point, so there is no id
    let(:item) { course.assignments.temp_record }
    let(:original_date) { Time.zone.parse("2023-06-01") }
    # With the given date shift options, this is the expected date
    let(:expected_date) { Time.zone.parse("2024-05-30") }
    let(:deletable_error_fields) { %i[due_at lock_at unlock_at needs_update_cached_due_dates] }

    context "when there is no date_shift_options on migration" do
      let(:migration) { super().tap { |m| m.migration_settings.delete(:date_shift_options) } }

      before do
        item.update!(
          due_at: original_date,
          lock_at: original_date,
          unlock_at: original_date,
          needs_update_cached_due_dates: false
        )
      end

      it "should not change the due_at field" do
        expect(subject.due_at).to eq(original_date)
      end

      it "should not change the lock_at field" do
        expect(subject.lock_at).to eq(original_date)
      end

      it "should not change the unlock_at field" do
        expect(subject.unlock_at).to eq(original_date)
      end

      it "should not change the needs_update_cached_due_dates field" do
        expect(subject.needs_update_cached_due_dates).to be_falsey
      end

      it "should early return" do
        expect(Importers::CourseContentImporter).not_to receive(:shift_date_options_from_migration)
        subject
      end
    end

    context "when setting due_at field" do
      context "when field is given" do
        before do
          item.update!(due_at: original_date)
        end

        it "should shift the date" do
          expect(subject.due_at).to eq(expected_date)
        end
      end

      context "when date is invalid after shifting" do
        let(:title) { "test title" }

        before do
          item.update!(title:)
          item.due_at = original_date
          item.errors.add(:due_at, "a validation error message")

          allow(item).to receive(:invalid?).and_return(true)
          deletable_error_fields.each { |attr| allow(item.errors).to receive(:delete).with(attr) }
        end

        it "should keep the original incoming date" do
          expect(subject.due_at).to eq(original_date)
        end

        it "should clear the date error field" do
          expect(item.errors).to receive(:delete).with(:due_at)
          subject
        end

        it "should add a warning to the migration on record with id" do
          subject
          expected_issue_message = "Couldn't adjust dates on assignment #{title} (ID #{item.id})"
          issues = migration.migration_issues
          expect(issues.count).to eq(1)
          expect(migration.migration_issues.first.description).to eq(expected_issue_message)
        end
      end

      context "when field is missing" do
        it "should shift the date" do
          expect(subject.due_at).to be_nil
        end
      end
    end

    context "when setting lock_at field" do
      context "when field is given" do
        before do
          item.update!(lock_at: original_date)
        end

        it "should shift the date" do
          expect(subject.lock_at).to eq(expected_date)
        end
      end

      context "when date is invalid after shifting" do
        let(:title) { "test title" }

        before do
          item.update!(title:)
          item.lock_at = original_date
          item.errors.add(:lock_at, "a validation error message")

          allow(item).to receive(:invalid?).and_return(true)
          deletable_error_fields.each { |attr| allow(item.errors).to receive(:delete).with(attr) }
        end

        it "should keep the original incoming date" do
          expect(subject.lock_at).to eq(original_date)
        end

        it "should clear the date error field" do
          expect(item.errors).to receive(:delete).with(:lock_at)
          subject
        end

        it "should add a warning to the migration on record with id" do
          subject
          expected_issue_message = "Couldn't adjust dates on assignment #{title} (ID #{item.id})"
          issues = migration.migration_issues
          expect(issues.count).to eq(1)
          expect(migration.migration_issues.first.description).to eq(expected_issue_message)
        end
      end

      context "when field is missing" do
        it "should shift the date" do
          expect(subject.lock_at).to be_nil
        end
      end
    end

    context "when setting unlock_at field" do
      context "when field is given" do
        before do
          item.update!(unlock_at: original_date)
        end

        it "should shift the date" do
          expect(subject.unlock_at).to eq(expected_date)
        end
      end

      context "when date is invalid after shifting" do
        let(:title) { "test title" }

        before do
          item.update!(title:)
          item.unlock_at = original_date
          item.errors.add(:unlock_at, "a validation error message")

          allow(item).to receive(:invalid?).and_return(true)
          deletable_error_fields.each { |attr| allow(item.errors).to receive(:delete).with(attr) }
        end

        it "should keep the original incoming date" do
          expect(subject.unlock_at).to eq(original_date)
        end

        it "should clear the date error field" do
          expect(item.errors).to receive(:delete).with(:unlock_at)
          subject
        end

        it "should add a warning to the migration on record with id" do
          subject
          expected_issue_message = "Couldn't adjust dates on assignment #{title} (ID #{item.id})"
          issues = migration.migration_issues
          expect(issues.count).to eq(1)
          expect(migration.migration_issues.first.description).to eq(expected_issue_message)
        end
      end

      context "when field is missing" do
        it "should shift the date" do
          expect(subject.unlock_at).to be_nil
        end
      end
    end

    context "when setting needs_update_cached_due_dates field" do
      context "when field is given" do
        let(:item) { Assignment.new }

        before do
          allow(item).to receive(:save_without_broadcasting!)
        end

        it "should shift the date" do
          expect(subject.needs_update_cached_due_dates).to be_truthy
        end

        context "when the update_cached_due_dates? is false" do
          before do
            allow(item).to receive_messages(update_cached_due_dates?: false)
          end

          it "sets needs_update_cached_due_dates false" do
            expect(subject.needs_update_cached_due_dates).to be_falsey
          end
        end

        context "when the update_cached_due_dates? is true" do
          before do
            allow(item).to receive_messages(update_cached_due_dates?: true)
          end

          it "sets needs_update_cached_due_dates to true" do
            expect(subject.needs_update_cached_due_dates).to be true
          end
        end
      end

      context "when date is invalid after shifting" do
        let(:title) { "test title" }

        before do
          item.update!(title:)
          item.needs_update_cached_due_dates = false
          item.errors.add(:needs_update_cached_due_dates, "a validation error message")

          allow(item).to receive(:invalid?).and_return(true)
          deletable_error_fields.each { |attr| allow(item.errors).to receive(:delete).with(attr) }
        end

        it "should keep the original incoming date" do
          expect(subject.needs_update_cached_due_dates).to be_falsey
        end

        it "should clear the date error field" do
          expect(item.errors).to receive(:delete).with(:needs_update_cached_due_dates)
          subject
        end

        it "should add a warning to the migration on record with id" do
          subject
          expected_issue_message = "Couldn't adjust dates on assignment #{title} (ID #{item.id})"
          issues = migration.migration_issues
          expect(issues.count).to eq(1)
          expect(migration.migration_issues.first.description).to eq(expected_issue_message)
        end
      end
    end
  end

  describe "default assignment group" do
    let(:course) { Course.create! }
    let(:migration) { course.content_migrations.create! }
    let(:assignment_hash) do
      {
        migration_id:,
        title: "Ungraded assignment",
        submission_types: "not_graded",
        assignment_group_migration_id: nil
      }
    end

    it "uses a default assignment group when the archive has no group reference" do
      Importers::AssignmentImporter.import_from_migration(assignment_hash, course, migration)

      assignment = course.assignments.where(migration_id:).first
      expect(assignment.assignment_group.name).to eq("Imported Assignments")
    end
  end


  describe "#associate_assignment_group" do
    let(:course) { Course.create! }
    let(:assignment_group_migration_id) { "assignment_group_migration_id" }
    let(:assignment_group) { course.assignment_groups.create!(migration_id: assignment_group_migration_id) }
    let(:assignment) { course.assignments.create! }
    let(:assignment_hash) { { migration_id:, assignment_group_migration_id: } }

    it "associate assignment group that we find for assignment_group_migration_id from import hash" do
      assignment_group

      Importers::AssignmentImporter.associate_assignment_group(assignment_hash, course, assignment)

      expect(assignment.assignment_group).to eq(assignment_group)
    end

    it "keep the original assignment group on the assignment if there's no assignment_group_migration_id from import hash" do
      assignment_hash.delete(:assignment_group_migration_id)
      assignment.assignment_group = assignment_group

      Importers::AssignmentImporter.associate_assignment_group(assignment_hash, course, assignment)

      expect(assignment.assignment_group).to eq(assignment_group)
    end

    it "default to 'Imported Assignments' if there is no assignment group found for the given assignment_group_migration_id" do
      assignment_hash[:assignment_group_migration_id] = "a random migration id"
      assignment.assignment_group = assignment_group

      Importers::AssignmentImporter.associate_assignment_group(assignment_hash, course, assignment)

      expect(assignment.assignment_group.id).not_to eq(assignment_group.id)
      expect(assignment.assignment_group.name).to eq("Imported Assignments")
    end

    it "default to 'Imported Assignments' if there is no assignment_group_migration_id and assignment has no assignment_group associated" do
      assignment_hash.delete(:assignment_group_migration_id)
      assignment.assignment_group = nil

      Importers::AssignmentImporter.associate_assignment_group(assignment_hash, course, assignment)

      expect(assignment.assignment_group.id).not_to eq(assignment_group.id)
      expect(assignment.assignment_group.name).to eq("Imported Assignments")
    end
  end
end
