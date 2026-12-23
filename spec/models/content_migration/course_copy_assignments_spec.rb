# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

require_relative "course_copy_helper"

describe ContentMigration do
  context "course copy assignments" do
    include_context "course copy"

    context "pre_date_shift_for_assignment_importing" do
      before do
        @copy_to.enroll_user(User.create!, "StudentEnrollment", enrollment_state: "active")
        @copy_to.update!(workflow_state: "available")
        @cm.migration_settings["date_shift_options"] = { "remove_dates" => "1" }
        @cm.save!
      end

      context "when FF is enabled" do
        before do
          Account.site_admin.enable_feature!(:pre_date_shift_for_assignment_importing)
        end

        it "generates submissions for assignment with date shift options" do
          @copy_from.assignments.create!(title: "title")

          run_course_copy

          to_assign = @copy_to.assignments.first
          expect(to_assign.submissions.length).to eq(1)
        end

        it "generates submissions for quiz with date shift options" do
          quiz = @copy_from.quizzes.create!(title: "quiz")
          quiz.publish!

          run_course_copy

          to_assign = @copy_to.assignments.first
          expect(to_assign.submissions.length).to eq(1)
        end
      end

      context "when FF is disabled" do
        before do
          Account.site_admin.disable_feature!(:pre_date_shift_for_assignment_importing)
        end

        it "generates submissions for assignment with date shift options" do
          @copy_from.assignments.create!(title: "title")

          run_course_copy

          to_assign = @copy_to.assignments.first
          expect(to_assign.submissions.length).to eq(1)
        end

        it "generates submissions for quiz with date shift options" do
          quiz = @copy_from.quizzes.create!(title: "quiz")
          quiz.publish!

          run_course_copy

          to_assign = @copy_to.assignments.first
          expect(to_assign.submissions.length).to eq(1)
        end
      end
    end

    it "copies an account rubric into the contest with its rating scale" do
      create_rubric_asmnt(@copy_from.account)
      run_course_copy

      rubric = @copy_to.assignments.find_by!(migration_id: mig_id(@assignment)).rubric
      expect(rubric.context).to eq @copy_to
      expect(rubric.data.first[:description]).to eq @rubric.data.first[:description]
      expect(rubric.data.first[:ratings].pluck(:points)).to eq [5.5, 0]
    end

    it "does not overwrite assignment points possible on import" do
      rubric_model(context: @copy_from)
      from_assign = @copy_from.assignments.create! title: "some assignment"
      @rubric.associate_with(from_assign, @copy_from, purpose: "grading", use_for_grading: true)
      from_assign.update_attribute(:points_possible, 1)

      run_course_copy

      to_assign = @copy_to.assignments.where(migration_id: mig_id(from_assign)).first!
      expect(to_assign.points_possible).to eq 1
      expect(to_assign.rubric.rubric_associations.for_grading.first.use_for_grading).to be_truthy

      run_course_copy
      expect(to_assign.reload.points_possible).to eq 1
    end

    it "keeps the rating scale in selective copies" do
      rubric_model(context: @copy_from)
      from_assign = @copy_from.assignments.create! title: "some assignment"
      @rubric.associate_with(from_assign, @copy_from, purpose: "grading")
      @cm.copy_options = { assignments: { mig_id(from_assign) => true } }
      run_course_copy
      rubric = @copy_to.assignments.find_by!(migration_id: mig_id(from_assign)).rubric
      expect(rubric.data.first[:ratings].pluck(:points)).to eq @rubric.data.first[:ratings].pluck(:points)
    end

    it "links assignments to assignment groups when copying all assignments" do
      g = @copy_from.assignment_groups.create!(name: "group")
      from_assign = @copy_from.assignments.create!(title: "some assignment", assignment_group_id: g.id)

      @cm.copy_options = { all_assignments: true }
      run_course_copy

      to_assign = @copy_to.assignments.where(migration_id: mig_id(from_assign)).first!
      expect(to_assign.assignment_group).to eq @copy_to.assignment_groups.where(migration_id: mig_id(g)).first
    end

    it "links assignments to assignment groups when copying entire assignment group" do
      g = @copy_from.assignment_groups.create!(name: "group")
      from_assign = @copy_from.assignments.create!(title: "some assignment", assignment_group_id: g.id)

      @cm.copy_options = { assignment_groups: { mig_id(g) => true }, assignments: { mig_id(from_assign) => true } }
      run_course_copy

      to_assign = @copy_to.assignments.where(migration_id: mig_id(from_assign)).first!
      expect(to_assign.assignment_group).to eq @copy_to.assignment_groups.where(migration_id: mig_id(g)).first
    end

    it "does not link assignments to assignment groups when copying single assignment" do
      g = @copy_from.assignment_groups.create!(name: "group")
      from_assign = @copy_from.assignments.create!(title: "some assignment", assignment_group_id: g.id)

      @cm.copy_options = { assignments: { mig_id(from_assign) => true } }
      run_course_copy

      to_assign = @copy_to.assignments.where(migration_id: mig_id(from_assign)).first!
      expect(@copy_to.assignment_groups.where(migration_id: mig_id(g)).first).to be_nil
      expect(to_assign.assignment_group.migration_id).to be_nil
    end

    it "links assignments to assignment groups on complete export" do
      g = @copy_from.assignment_groups.create!(name: "group")
      from_assign = @copy_from.assignments.create!(title: "some assignment", assignment_group_id: g.id)
      run_export_and_import
      to_assign = @copy_to.assignments.where(migration_id: mig_id(from_assign)).first!
      expect(to_assign.assignment_group).to eq @copy_to.assignment_groups.where(migration_id: mig_id(g)).first
    end

    it "does not link assignments to assignment groups on selective export" do
      g = @copy_from.assignment_groups.create!(name: "group")
      from_assign = @copy_from.assignments.create!(title: "some assignment", assignment_group_id: g.id)
      # test that we neither export nor reference the assignment group
      unrelated_group = @copy_to.assignment_groups.create! name: "unrelated group with coincidentally matching migration id"
      unrelated_group.update_attribute :migration_id, mig_id(g)
      run_export_and_import do |export|
        export.selected_content = { "assignments" => { mig_id(from_assign) => "1" } }
      end
      to_assign = @copy_to.assignments.where(migration_id: mig_id(from_assign)).first!
      expect(to_assign.assignment_group).not_to eq unrelated_group
      expect(unrelated_group.reload.name).not_to eql g.name
    end

    it "copies assignment attributes" do
      assignment_model(course: @copy_from, points_possible: 0, submission_types: "online_upload", grading_type: "points")
      @assignment.allowed_extensions = ["doc", "xls"]
      @assignment.position = 2
      @assignment.muted = true
      @assignment.hide_in_gradebook = true
      @assignment.omit_from_final_grade = true
      @assignment.only_visible_to_overrides = true
      @assignment.allowed_attempts = 10

      @assignment.save!

      attrs = %i[grade_group_students_individually
                 allowed_extensions
                 position
                 hide_in_gradebook
                 omit_from_final_grade
                 allowed_attempts]

      run_course_copy

      new_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      attrs.each do |attr|
        if @assignment[attr].instance_of?(Hash)
          expect(@assignment[attr].stringify_keys).to eq new_assignment[attr].stringify_keys
        else
          expect(@assignment[attr]).to eq new_assignment[attr]
        end
      end
      expect(new_assignment.muted).to be true
      expect(new_assignment.only_visible_to_overrides).to be_falsey
    end

    it "copies an assignment's post policy along with the assignment" do
      assignment_model(course: @copy_from, points_possible: 40)
      @assignment.post_policy.update!(post_manually: true)

      run_course_copy

      new_assignment = @copy_to.assignments.find_by(migration_id: mig_id(@assignment))
      expect(new_assignment.post_policy).to be_post_manually
    end

    it "unsets allowed extensions" do
      assignment_model(course: @copy_from,
                       points_possible: 40,
                       submission_types: "online_upload",
                       grading_type: "points",
                       allowed_extensions: ["txt", "doc"])

      run_course_copy

      new_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      expect(new_assignment.allowed_extensions).to eq ["txt", "doc"]
      @assignment.update_attribute(:allowed_extensions, [])

      run_course_copy

      expect(new_assignment.reload.allowed_extensions).to eq []
    end

    it "only auto-imports into an active assignment group" do
      assign = @copy_from.assignments.create!
      run_export_and_import do |export|
        export.selected_content = { "assignments" => { mig_id(assign) => "1" } }
      end
      group = @copy_to.assignments.first.assignment_group
      expect(group.name).to eq "Imported Assignments" # hi
      group.destroy # bye

      assign2 = @copy_from.assignments.create!(title: "Second assignment")
      run_export_and_import do |export|
        export.selected_content = { "assignments" => { mig_id(assign2) => "1" } }
      end
      new_group = @copy_to.assignments.where(migration_id: mig_id(assign2)).first.assignment_group
      expect(new_group).not_to eq group
      expect(new_group).to be_available
      expect(new_group.name).to eq "Imported Assignments"
    end

    describe "allowed_attempts copying" do
      it "copies nil over properly" do
        assignment_model(course: @copy_from, points_possible: 40, submission_types: "online_upload", grading_type: "points")
        @assignment.allowed_attempts = nil
        @assignment.save!

        run_course_copy
        new_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).last
        expect(new_assignment.allowed_attempts).to be_nil
      end

      it "copies -1 over properly" do
        assignment_model(course: @copy_from, points_possible: 40, submission_types: "online_upload", grading_type: "points")
        @assignment.allowed_attempts = -1
        @assignment.save!

        run_course_copy
        new_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).last
        expect(new_assignment.allowed_attempts).to eq(-1)
      end

      it "copies values > 0 over properly" do
        assignment_model(course: @copy_from, points_possible: 40, submission_types: "online_upload", grading_type: "points")
        @assignment.allowed_attempts = 3
        @assignment.save!

        run_course_copy
        new_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).last
        expect(new_assignment.allowed_attempts).to eq(3)
      end
    end

    describe "student annotation assignments" do
      let(:source_attachment) do
        attachment_model(course: @copy_from, filename: "some_attachment")
      end

      let!(:source_assignment) do
        assignment_model(
          course: @copy_from,
          annotatable_attachment: source_attachment,
          submission_types: "online_text_entry,student_annotation"
        )
      end

      let(:copied_assignment) { @copy_to.assignments.find_by!(migration_id: mig_id(source_assignment)) }
      let(:copied_attachment) { copied_assignment.annotatable_attachment }

      let(:copied_annotation_attachments) do
        @copy_to.student_annotation_documents_folder.attachments.where(migration_id: mig_id(source_attachment))
      end

      context "when copying the whole course" do
        it "also copies annotatable attachments" do
          run_course_copy

          aggregate_failures do
            expect(copied_attachment).to be_present
            expect(copied_assignment.annotatable_attachment).to eq copied_attachment
          end
        end

        it "adds the copied attachment to the destination course's annotated documents folder" do
          run_course_copy
          expect(copied_attachment.folder).to eq @copy_to.student_annotation_documents_folder
        end
      end

      context "when copying a single assignment" do
        let(:content_migration) { @cm }

        before do
          content_migration.copy_options = { assignments: { mig_id(source_assignment) => true } }
        end

        it "also copies the assignment's annotatable attachment" do
          run_course_copy

          aggregate_failures do
            expect(copied_attachment).to be_present
            expect(copied_assignment.annotatable_attachment).to eq copied_attachment
          end
        end

        it "adds the copied attachment to the destination course's annotated documents folder" do
          run_course_copy
          expect(copied_attachment.folder).to eq @copy_to.student_annotation_documents_folder
        end
      end

      context "when copying multiple assignments" do
        let(:content_migration) { @cm }
        let(:other_assignment) do
          assignment_model(
            annotatable_attachment: source_attachment,
            course: @copy_from,
            submission_types: "online_upload,student_annotation"
          )
        end

        before do
          content_migration.copy_options = {
            assignments: {
              mig_id(source_assignment) => true,
              mig_id(other_assignment) => true
            }
          }
        end

        it "creates at most one copy of each attachment" do
          run_course_copy

          aggregate_failures do
            annotation_attachments = @copy_to.student_annotation_documents_folder.attachments
            expect(annotation_attachments.count).to eq 1
            expect(@copy_to.assignments.pluck(:annotatable_attachment_id).uniq).to eq [annotation_attachments.first.id]
          end
        end
      end

      it "does not copy the attachment if it has been deleted" do
        source_attachment.destroy!
        run_course_copy

        aggregate_failures do
          expect(copied_assignment.annotatable_attachment).to be_nil
          expect(Attachment.where(root_attachment: source_attachment)).to be_empty
        end
      end

      it "does not copy the attachment if the assignment does not allow annotations" do
        source_assignment.update!(submission_types: "online_text_entry")

        expect do
          run_course_copy
        end.not_to change {
          copied_annotation_attachments.count
        }
      end
    end

    it "copies group assignment setting" do
      assignment_model(course: @copy_from,
                       points_possible: 40,
                       submission_types: "online_upload",
                       grading_type: "points")

      group_category = @copy_from.group_categories.create!(name: "category")
      @assignment.group_category = group_category
      @assignment.save!

      run_course_copy

      new_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      expect(new_assignment).to be_has_group_category
      expect(new_assignment.group_category.name).to eq "Project Groups"
    end

    it "includes implied objects for context modules" do
      mod1 = @copy_from.context_modules.create!(name: "some module")
      asmnt1 = @copy_from.assignments.create!(title: "some assignment")
      mod1.add_item({ id: asmnt1.id, type: "assignment", indent: 1 })
      page = @copy_from.wiki_pages.create!(title: "some page")
      page2 = @copy_from.wiki_pages.create!(title: "some page 2")
      mod1.add_item({ id: page.id, type: "wiki_page" })
      att = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai"), folder: Folder.root_folders(@copy_from).first, context: @copy_from)
      att2 = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai"), folder: Folder.root_folders(@copy_from).first, context: @copy_from)
      mod1.add_item({ id: att.id, type: "attachment" })
      mod1.add_item({ title: "Example 1", type: "external_url", url: "http://a.example.com/" })
      mod1.add_item type: "context_module_sub_header", title: "Sub Header"
      quiz = @copy_from.quizzes.create!(title: "quiz")
      quiz2 = @copy_from.quizzes.create!(title: "quiz2")
      mod1.add_item type: "quiz", id: quiz.id
      mod1.save!

      mod2 = @copy_from.context_modules.create!(name: "not copied")
      asmnt2 = @copy_from.assignments.create!(title: "some assignment again")
      mod2.add_item({ id: asmnt2.id, type: "assignment", indent: 1 })
      mod2.save!

      @cm.copy_options = {
        context_modules: { mig_id(mod1) => "1", mig_id(mod2) => "0" },
      }
      @cm.save!

      run_course_copy

      mod1_copy = @copy_to.context_modules.where(migration_id: mig_id(mod1)).first
      expect(mod1_copy).not_to be_nil
      expect(mod1_copy.content_tags.count).to eq 6

      expect(@copy_to.assignments.where(migration_id: mig_id(asmnt1)).first).not_to be_nil
      expect(@copy_to.wiki_pages.where(migration_id: mig_id(page)).first).not_to be_nil
      expect(@copy_to.attachments.where(migration_id: mig_id(att)).first).not_to be_nil
      expect(@copy_to.quizzes.where(migration_id: mig_id(quiz)).first).not_to be_nil

      expect(@copy_to.context_modules.where(migration_id: mig_id(mod2)).first).to be_nil
      expect(@copy_to.assignments.where(migration_id: mig_id(asmnt2)).first).to be_nil
      expect(@copy_to.attachments.where(migration_id: mig_id(att2)).first).to be_nil
      expect(@copy_to.wiki_pages.where(migration_id: mig_id(page2)).first).to be_nil
      expect(@copy_to.quizzes.where(migration_id: mig_id(quiz2)).first).to be_nil
    end

    it "copies module prerequisites" do
      enable_cache do
        mod = @copy_from.context_modules.create!(name: "first module")
        mod2 = @copy_from.context_modules.create(name: "next module")
        mod2.position = 2
        mod2.prerequisites = "module_#{mod.id}"
        mod2.save!

        run_course_copy

        to_mod = @copy_to.context_modules.where(migration_id: mig_id(mod)).first
        to_mod2 = @copy_to.context_modules.where(migration_id: mig_id(mod2)).first
        expect(to_mod2.prerequisites).not_to eq []
        expect(to_mod2.prerequisites[0][:id]).to eql(to_mod.id)
      end
    end

    it "does not try to restore deleted assignments to an unpublished state if unable to" do
      a_from = assignment_model(course: @copy_from, points_possible: 40, submission_types: "online_text_entry", grading_type: "points")
      a_from.unpublish!

      run_course_copy

      @copy_to.offer!
      student_in_course(course: @copy_to, active_user: true)

      a_to = @copy_to.assignments.where(migration_id: mig_id(a_from)).first
      a_to.publish!
      a_to.submit_homework(@student, submission_type: "online_text_entry")
      a_to.destroy

      run_course_copy
      a_to.reload
      expect(a_to).to be_published
    end

    context "copying frozen assignments" do
      before :once do
        @setting = PluginSetting.create!(name: "assignment_freezer", settings: { "no_copying" => "yes" })

        @asmnt = @copy_from.assignments.create!(title: "lock locky")
        @asmnt.copied = true
        @asmnt.freeze_on_copy = true
        @asmnt.save!
        @quiz = @copy_from.quizzes.create(title: "quiz", quiz_type: "assignment")
        @quiz.workflow_state = "available"
        @quiz.save!
        @quiz.assignment.copied = true
        @quiz.assignment.freeze_on_copy = true
        @quiz.save!
        @admin = account_admin_user
      end

      it "copies for admin" do
        @cm.user = @admin
        @cm.save!

        run_course_copy

        expect(@copy_to.assignments.count).to eq(2)
        expect(@copy_to.quizzes.count).to eq 1
        expect(@cm.content_export.error_messages).to eq []
      end

      it "copies for teacher if flag not set" do
        @setting.settings = {}
        @setting.save!

        run_course_copy

        expect(@copy_to.assignments.count).to eq(2)
        expect(@copy_to.quizzes.count).to eq 1
        expect(@cm.content_export.error_messages).to eq []
      end

      it "does not copy for teacher" do
        warnings = [
          "The assignment \"lock locky\" could not be copied because it is locked.",
          "The quiz \"quiz\" could not be copied because it is locked."
        ]

        run_course_copy(warnings)

        expect(@copy_to.assignments.count).to eq 0
        expect(@copy_to.quizzes.count).to eq 0
        expect(@cm.content_export.error_messages.sort).to eq(warnings.sort.map { |w| [w, nil] })
      end

      it "does not mark assignment as copied if not set to be frozen" do
        @asmnt.freeze_on_copy = false
        @asmnt.copied = false
        @asmnt.save!

        warnings = ["The quiz \"quiz\" could not be copied because it is locked."]

        run_course_copy(warnings)

        asmnt_2 = @copy_to.assignments.where(migration_id: mig_id(@asmnt)).first
        expect(asmnt_2.freeze_on_copy).to be false
        expect(asmnt_2.copied).to be false
      end
    end

    describe "grading standards" do
      it "retains reference to account grading standard" do
        gs = make_grading_standard(@copy_from.root_account)
        @copy_from.grading_standard = gs
        @copy_from.grading_standard_enabled = true
        @copy_from.save!

        run_course_copy

        expect(@copy_to.grading_standard).to eq gs
      end

      it "retains reference to points based account grading standard" do
        gs = make_grading_standard(@copy_from.root_account, { points_based: true, scaling_factor: 4.0 })
        @copy_from.grading_standard = gs
        @copy_from.grading_standard_enabled = true
        @copy_from.save!

        run_course_copy

        expect(@copy_to.grading_standard).to eq gs
      end

      it "copies a course grading standard not owned by the copy_from course" do
        @other_course = course_model
        gs = make_grading_standard(@other_course)
        @copy_from.grading_standard = gs
        @copy_from.grading_standard_enabled = true
        @copy_from.save!

        run_course_copy

        expect(@copy_to.grading_standard_enabled).to be_truthy
        expect(@copy_to.grading_standard.data).to eq gs.data
      end

      it "creates a warning if an account grading standard can't be found" do
        gs = make_grading_standard(@copy_from.root_account)
        @copy_from.grading_standard = gs
        @copy_from.grading_standard_enabled = true
        @copy_from.save!

        gs.delete

        run_course_copy(["Couldn't find account grading standard for the course."])

        expect(@copy_to.grading_standard).to be_nil
      end

      it "does not copy deleted grading standards" do
        gs = make_grading_standard(@copy_from)
        @copy_from.grading_standard_enabled = true
        @copy_from.save!

        gs.destroy
        @copy_from.reload

        run_course_copy

        expect(@copy_to.grading_standards).to be_empty
      end

      it "does not copy grading standards if nothing is selected" do
        gs = make_grading_standard(@copy_from)
        @copy_from.update_attribute(:grading_standard, gs)
        @cm.copy_options = { "everything" => "0" }
        @cm.save!
        run_course_copy
        expect(@copy_to.grading_standards).to be_empty
      end

      it "copies the course's grading standard (once) if course_settings are selected" do
        gs = make_grading_standard(@copy_from, title: "What")
        @copy_from.update_attribute(:grading_standard, gs)
        @cm.copy_options = { "everything" => "0", "all_course_settings" => "1" }
        @cm.save!
        run_course_copy
        expect(@copy_to.grading_standards.count).to be 1 # no dupes
        expect(@copy_to.grading_standard.title).to eql gs.title
      end

      it "does not copy grading standards if nothing is selected (export/import)" do
        gs = make_grading_standard(@copy_from, title: "What")
        @copy_from.update_attribute(:grading_standard, gs)
        @cm.copy_options = { "everything" => "0" }
        @cm.migration_ids_to_import = { "copy" => { "everything" => "0" } }
        @cm.save!
        run_export_and_import
        expect(@cm.warnings).to be_empty
        expect(@copy_to.grading_standards).to be_empty
      end

      it "copies the course's grading standard (once) if course_settings are selected (export/import)" do
        gs = make_grading_standard(@copy_from, title: "What")
        @copy_from.update_attribute(:grading_standard, gs)
        @cm.copy_options = { "everything" => "0", "all_course_settings" => "1" }
        @cm.migration_ids_to_import = { "copy" => { "all_course_settings" => "1" } }
        @cm.save!
        run_export_and_import
        expect(@cm.warnings).to be_empty
        expect(@copy_to.grading_standards.count).to be 1 # no dupes
        expect(@copy_to.grading_standard.title).to eql gs.title
      end

      it "copies grading standards referenced by exported assignments" do
        _gs1, gs2 = make_grading_standard(@copy_from, title: "One"), make_grading_standard(@copy_from, title: "Two")
        assign = @copy_from.assignments.build
        assign.grading_standard = gs2
        assign.save!
        @cm.copy_options = { "everything" => "0", "assignments" => { mig_id(assign) => "1" } }
        run_course_copy
        expect(@copy_to.grading_standards.map(&:title)).to eql %w[Two]
        expect(@copy_to.assignments.first.grading_standard.title).to eql "Two"
      end

      it "copies referenced grading standards in complete export" do
        gs = make_grading_standard(@copy_from, title: "GS")
        assign = @copy_from.assignments.build
        assign.grading_standard = gs
        assign.save!
        run_export_and_import
        expect(@copy_to.assignments.first.grading_standard.title).to eql gs.title
      end

      it "does not copy referenced grading standards in selective export" do
        gs = make_grading_standard(@copy_from, title: "One")
        assign = @copy_from.assignments.build
        assign.grading_standard = gs
        assign.save!
        # test that we neither export nor reference the grading standard
        unrelated_grading_standard = make_grading_standard(@copy_to, title: "unrelated grading standard with coincidentally matching migration id")
        unrelated_grading_standard.update_attribute :migration_id, mig_id(gs)
        run_export_and_import do |export|
          export.selected_content = { "assignments" => { mig_id(assign) => "1" } }
        end
        expect(@copy_to.assignments.count).to be 1
        expect(@copy_to.assignments.first.grading_standard).to be_nil
        expect(unrelated_grading_standard.reload.title).not_to eql gs.title
      end
    end
  end
end
