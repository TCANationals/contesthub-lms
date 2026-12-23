# frozen_string_literal: true

#
# Copyright (C) 2017 - present Instructure, Inc.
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

describe DataFixup::PopulateRootAccountIdOnModels do
  before :once do
    course_model
    @cm = @course.context_modules.create!
    @cm.update_columns(root_account_id: nil)
    user_model
    Account.ensure_dummy_root_account
  end

  # add additional models here as they are calculated and added to migration_tables.
  context "models" do
    shared_examples_for "a datafixup that populates root_account_id" do
      let(:record) { raise "set in examples" }
      let(:reference_record) { raise "set in examples" }
      let(:sharded) { false }

      before { record.update_columns(root_account_id: nil) }

      it "populates the root_account_id" do
        expected_root_account_id =
          if reference_record.reload.is_a?(Account)
            reference_record.resolved_root_account_id
          else
            reference_record.root_account_id
          end

        expected_root_account_id = Account.find(expected_root_account_id).global_id if sharded

        expect do
          DataFixup::PopulateRootAccountIdOnModels.run
        end.to change { record.reload.root_account_id }.from(nil).to(expected_root_account_id)
        expect(expected_root_account_id).to be_present
      end
    end

    shared_examples_for "a datafixup that populates root_account_id to 0" do
      let(:record) { raise "set in examples" }
      before { record.update_columns(root_account_id: nil) }

      before do
        # Ensure dummy account exists (done in migration but may be undone by specs)
        Account.find_or_create_by!(id: 0)
               .update(name: "Dummy Root Account", workflow_state: "deleted", root_account_id: nil)
      end

      it "populates the root_account_id to 0" do
        expect do
          DataFixup::PopulateRootAccountIdOnModels.run
        end.to change { record.reload.root_account_id }.from(nil).to(0)
      end
    end

    shared_examples_for "a datafixup that does not populate root_account_id" do
      let(:record) { raise "set in examples" }
      before { record.update_columns(root_account_id: nil) }

      it "populates the root_account_id to 0" do
        expect(record.reload.root_account_id).to be_nil
        DataFixup::PopulateRootAccountIdOnModels.run
        expect(record.reload.root_account_id).to be_nil
      end
    end

    it "populates root_account_id on AssessmentQuestion" do
      aq = assessment_question_model(bank: AssessmentQuestionBank.create!(context: @course))
      aq.update_columns(root_account_id: nil)
      expect(aq.reload.root_account_id).to be_nil
      DataFixup::PopulateRootAccountIdOnModels.run
      expect(aq.reload.root_account_id).to eq @course.root_account_id
    end

    it "populates root_account_id on AssessmentQuestionBank" do
      aqb = AssessmentQuestionBank.create!(context: @course)
      aqb.update_columns(root_account_id: nil)
      expect(aqb.reload.root_account_id).to be_nil
      DataFixup::PopulateRootAccountIdOnModels.run
      expect(aqb.reload.root_account_id).to eq @course.root_account_id

      account = account_model(root_account: account_model)
      aqb = AssessmentQuestionBank.create!(context: account)
      aqb.update_columns(root_account_id: nil)
      expect(aqb.reload.root_account_id).to be_nil
      DataFixup::PopulateRootAccountIdOnModels.run
      expect(aqb.reload.root_account_id).to eq account.root_account_id
    end

    it "populates the root_account_id on AssignmentGroup" do
      ag = @course.assignment_groups.create!(name: "AssignmentGroup!")
      ag.update_columns(root_account_id: nil)
      expect(ag.root_account_id).to be_nil
      DataFixup::PopulateRootAccountIdOnModels.run
      expect(ag.reload.root_account_id).to eq @course.root_account_id
    end

    it "populates the root_account_id on AssignmentOverride" do
      assignment_model(course: @course)
      @course.enroll_student(@user)
      override1 = create_adhoc_override_for_assignment(@assignment, @user)
      override1.update_columns(root_account_id: nil)
      expect(override1.attributes["root_account_id"]).to be_nil

      quiz_model(course: @course)
      override2 = create_adhoc_override_for_assignment(@quiz, @user)
      override2.update_columns(root_account_id: nil)
      expect(override2.attributes["root_account_id"]).to be_nil

      DataFixup::PopulateRootAccountIdOnModels.run
      expect(override1.reload.attributes["root_account_id"]).to eq @course.root_account_id
      expect(override2.reload.attributes["root_account_id"]).to eq @course.root_account_id
    end

    it "populates the root_account_id on AssignmentOverrideStudent" do
      @course.enroll_student(@user)
      assignment_model(course: @course)
      create_adhoc_override_for_assignment(@assignment, @user)
      @override_student.update_columns(root_account_id: nil)
      os1 = @override_student
      expect(os1.root_account_id).to be_nil

      quiz_model(course: @course)
      create_adhoc_override_for_assignment(@quiz, @user)
      @override_student.update_columns(root_account_id: nil)
      os2 = @override_student
      expect(os2.root_account_id).to be_nil

      DataFixup::PopulateRootAccountIdOnModels.run
      expect(os1.reload.root_account_id).to eq @course.root_account_id
      expect(os2.reload.root_account_id).to eq @course.root_account_id
    end

    context "with AttachmentAssociation with a course, group or submission context" do
      let(:other_root_account) { account_model(root_account_id: nil) }
      let(:attachment_association) do
        AttachmentAssociation.create!(
          attachment: attachment_model(context: other_root_account),
          context: reference_record
        )
      end

      context "with a Course context" do
        it_behaves_like "a datafixup that populates root_account_id" do
          let(:record) { attachment_association }
          let(:reference_record) { @course }
        end
      end

      context "with a Group context" do
        it_behaves_like "a datafixup that populates root_account_id" do
          let(:record) { attachment_association }
          let(:reference_record) { group_model }
        end
      end

      context "with a Submission context" do
        it_behaves_like "a datafixup that populates root_account_id" do
          let(:record) { attachment_association }
          let(:reference_record) { submission_model }
        end
      end
    end

    context "with ContentMigration" do
      it "populates the root_account_id" do
        cm = @course.content_migrations.create!(user: @user)
        cm.update_columns(root_account_id: nil)
        expect(cm.root_account_id).to be_nil
        DataFixup::PopulateRootAccountIdOnModels.run
        expect(cm.reload.root_account_id).to eq @course.root_account_id

        account = account_model(root_account: account_model)
        cm = account.content_migrations.create!(user: @user)
        cm.update_columns(root_account_id: nil)
        expect(cm.root_account_id).to be_nil
        DataFixup::PopulateRootAccountIdOnModels.run
        expect(cm.reload.root_account_id).to eq account.root_account_id

        group_model
        cm = @group.content_migrations.create!(user: @user)
        cm.update_columns(root_account_id: nil)
        expect(cm.root_account_id).to be_nil
        DataFixup::PopulateRootAccountIdOnModels.run
        expect(cm.reload.root_account_id).to eq @group.root_account_id
      end

      context "with a User context" do
        it_behaves_like "a datafixup that populates root_account_id to 0" do
          let(:record) { @user.content_migrations.create! }
        end
      end

      context "with sharding" do
        specs_require_sharding

        it "does not fill the root_account_id using cross-shard associations" do
          # There are for some strange reason a small amount of these. ignore them.
          account = @shard1.activate { account_model }
          @shard2.activate do
            cm = ContentMigration.create(context: account_model)
            cm.update_columns(context_id: account.global_id, root_account_id: nil)
            expect(cm.reload.root_account_id).to be_nil
            expect(cm.shard.id).not_to eq(cm.context.shard.id)
            DataFixup::PopulateRootAccountIdOnModels.run
            expect(cm.reload.root_account_id).to be_nil
          end
        end
      end
    end

    context "with ContentParticipation" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) do
          ContentParticipation.create(content: reference_record, user: @user)
        end
        let(:reference_record) { submission_model }
      end
    end

    context "with ContentParticipationCount" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { @course.content_participation_counts.create! }
        let(:reference_record) { @course }
      end
    end

    it "populates the root_account_id on ContextModule" do
      expect(@cm.root_account_id).to be_nil
      DataFixup::PopulateRootAccountIdOnModels.run
      expect(@cm.reload.root_account_id).to eq @course.root_account_id
    end

    context "with ContextModuleProgression" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { reference_record.context_module_progressions.create!(user: @user) }
        let(:reference_record) { @course.context_modules.create! }
      end
    end

    context "with CustomGradebookColumn" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) do
          CustomGradebookColumn.create!(course: @course, title: "foo")
        end
        let(:reference_record) { @course }
      end
    end

    context "with CustomGradebookColumnDatum" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) do
          reference_record.custom_gradebook_column_data.create!(content: "hi", user_id: @user.id)
        end
        let(:reference_record) { CustomGradebookColumn.create!(course: @course, title: "foo") }
      end
    end

    context "with GradingPeriod" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { grading_periods(count: 1).first }
        let(:reference_record) { record.grading_period_group }
      end
    end

    context "with GradingPeriodGroup" do
      context "when it is for a course" do
        it_behaves_like "a datafixup that populates root_account_id" do
          let(:record) do
            Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
          end
          let(:reference_record) { @course }
        end
      end

      context "when it is for a (root) account" do
        it_behaves_like "a datafixup that populates root_account_id" do
          let(:record) do
            Factories::GradingPeriodGroupHelper.new.create_for_account(reference_record)
          end
          let(:reference_record) { account_model(root_account_id: nil) }
        end
      end
    end

    context "with GradingStandard with course context" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { grading_standard_for(@course) }
        let(:reference_record) { @course }
      end
    end

    context "with GradingStandard with account context" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { grading_standard_for(reference_record) }
        let(:reference_record) { account_model }
      end
    end

    context "with LatePolicy" do
      it_behaves_like "a datafixup that populates root_account_id" do
        # for some reason late_policy_model doesn't save the record
        let(:record) { late_policy_model(course: @course).tap(&:save!) }
        let(:reference_record) { @course }
      end
    end


    context "with PostPolicy" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { PostPolicy.create!(course: @course) }
        let(:reference_record) { @course }
      end
    end

    context "with Quizzes::Quiz" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { quiz_model(course: @course) }
        let(:reference_record) { @course }
      end
    end

    context "with Quizzes::QuizGroup" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) do
          reference_record.quiz_groups.create!
        end
        let(:reference_record) { quiz_model }
      end
    end

    context "with Quizzes::QuizQuestion" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) do
          reference_record.quiz_questions.create!(question_data: test_quiz_data.first)
        end
        let(:reference_record) { quiz_model }
      end
    end

    context "with Quizzes::QuizSubmission" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { quiz_with_submission }
        let(:reference_record) { record.quiz }
      end
    end

    context "with Quizzes::QuizSubmissionEvent" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:quiz_submission) { quiz_with_submission }
        let(:record) { quiz_submission.record_creation_event }
        let(:reference_record) { record.quiz_submission }
      end
    end

    context "with Score" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { reference_record.scores.create! }
        let(:reference_record) { enrollment_model }
      end
    end

    context "with ScoreStatistic" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) do
          ScoreStatistic.create!(
            assignment: reference_record, maximum: 100, minimum: 5, mean: 60, count: 10, lower_q: 20, median: 50, upper_q: 80
          )
        end
        let(:reference_record) { assignment_model }
      end
    end

    context "with Submission" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:submission) { submission_model }
        let(:record) { submission }
        let(:reference_record) { submission.assignment }
      end
    end

    context "with SubmissionVersion" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:assignment) { assignment_model }
        let(:record) do
          SubmissionVersion.create!(
            course: @course,
            version: Version.create!(versionable: assignment),
            assignment: assignment_model,
            user_id: @user.id
          )
        end
        let(:reference_record) { @course }
      end
    end

    context "with Rubric (course-context)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { rubric_model(context: @course) }
        let(:reference_record) { @course }
      end
    end

    context "with Rubric (root account-context)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { rubric_model(context: reference_record) }
        let(:reference_record) { account_model(root_account: nil) }
      end
    end

    context "with Rubric (subaccount-context)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { rubric_model(context: reference_record) }
        let(:reference_record) { account_model(root_account: account_model) }
      end
    end

    context "with RubricAssociation (account-context)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        # Gets it from the context, not the rubric
        let(:rubric) { rubric_model(context: account_model(root_account: nil)) }
        let(:record) { rubric_association_model(context: reference_record, rubric:) }
        let(:reference_record) { account_model }
      end
    end

    context "with RubricAssociation (course-context)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        # Gets it from the context, not the rubric
        let(:rubric) { rubric_model(context: account_model(root_account: nil)) }
        let(:record) { rubric_association_model(context: reference_record, rubric:) }
        let(:reference_record) { @course }
      end
    end

    context "with RubricAssessment" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { rubric_assessment_model(rubric: reference_record, user: @user) }
        let(:reference_record) { rubric_model }
      end
    end

    context "with SubmissionComment" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:submission) { submission_model }
        let(:record) { submission_comment_model(submission:) }
        let(:reference_record) { submission.assignment.context }
      end
    end

    context "with Wiki (course)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { Wiki.create!(course: @course) }
        let(:reference_record) { @course }
      end
    end

    context "with Wiki (group)" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { Wiki.create!(group: reference_record) }
        let(:reference_record) { group_model }
      end
    end

    context "with WikiPage with course context" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { wiki_page_model(context: @course) }
        let(:reference_record) { @course }
      end
    end

    context "with WikiPage with group context" do
      it_behaves_like "a datafixup that populates root_account_id" do
        let(:record) { wiki_page_model(context: reference_record) }
        let(:reference_record) { group_model }
      end
    end
  end

  describe "#run" do
    it "creates delayed jobs to backfill root_account_ids for the table" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:delay_if_production).at_least(:once).and_return(DataFixup::PopulateRootAccountIdOnModels)
      DataFixup::PopulateRootAccountIdOnModels.run
    end

    it "creates delayed jobs for override methods for the table" do
      @user.update_columns(root_account_ids: [@course.root_account_id])
      channel = CommunicationChannel.create!(user: @user, path: "canvas@example.com")
      channel.update_columns(root_account_ids: nil)
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables).and_return({ CommunicationChannel => [] })
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:populate_root_account_ids_override)
        .with(CommunicationChannel, DataFixup::PopulateRootAccountIdsOnCommunicationChannels, be <= channel.id, be >= channel.id)
      expect(DataFixup::PopulateRootAccountIdOnModels).not_to receive(:populate_root_account_ids)
      DataFixup::PopulateRootAccountIdOnModels.run
    end
  end

  describe "#clean_and_filter_tables" do
    it "removes tables from the hash that were backfilled a while ago" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ Assignment => :course, ContextModule => :course })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "removes tables from the hash that are in progress" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ ContentTag => :context, ContextModule => :course })
      DataFixup::PopulateRootAccountIdOnModels.delay(priority: Delayed::MAX_PRIORITY,
                                                     n_strand: ["root_account_id_backfill", Shard.current.database_server.id])
                                              .populate_root_account_ids(ContentTag, { course: :root_account_id }, 1, 2)
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "replaces polymorphic associations with direction associations" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ ContextModule => :context })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "removes tables from the hash that have all their root account ids filled in" do
      DeveloperKey.create!(account: @course.account)
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ DeveloperKey => :account, ContextModule => :course })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "removes tables if all the objects with given associations have root_account_ids, even if some objects do not" do
      ContentTag.create!(assignment: assignment_model, root_account_id: @assignment.root_account_id)
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ ContentTag => :assignment, ContextModule => :course })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "filters tables whose prereqs are not filled with root_account_ids" do
      submission = submission_model
      submission.update_columns(root_account_id: nil)
      submission_comment_model(submission:).update_columns(root_account_id: nil)
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ SubmissionComment => :submission, ContextModule => :course })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "filters tables whose prereqs are not direct associations and are not filled" do
      @user.update_columns(root_account_ids: [])
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:in_progress_tables).and_return([UserAccountAssociation])
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ User => [], ContextModule => :course })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end

    it "does not filter tables whose prereqs are filled with root_account_ids" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:migration_tables)
        .and_return({ ContextModule => :course })
      expect(DataFixup::PopulateRootAccountIdOnModels.clean_and_filter_tables).to eq({ ContextModule => { course: :root_account_id } })
    end
  end

  describe "in_progress_tables" do
    describe "with sharding" do
      specs_require_sharding

      it "only returns tables that are in progress for this shard" do
        @shard1.activate do
          DataFixup::PopulateRootAccountIdOnModels.delay(priority: Delayed::MAX_PRIORITY,
                                                         n_strand: ["root_account_id_backfill", Shard.current.database_server.id])
                                                  .populate_root_account_ids(ContentTag, { course: :root_account_id }, 1, 2)
        end
        DataFixup::PopulateRootAccountIdOnModels.delay(priority: Delayed::MAX_PRIORITY,
                                                       n_strand: ["root_account_id_backfill", Shard.current.database_server.id])
                                                .populate_root_account_ids(ContextModule, { course: :root_account_id }, 1, 2)
        expect(DataFixup::PopulateRootAccountIdOnModels.in_progress_tables).to eq([ContextModule])
      end
    end
  end

  describe "#hash_association" do
    it "builds a hash association when only given a table name" do
      expect(DataFixup::PopulateRootAccountIdOnModels.hash_association(:assignment)).to eq(
        { assignment: :root_account_id }
      )
    end

    it "builds a hash association when only given a hash" do
      expect(DataFixup::PopulateRootAccountIdOnModels.hash_association({ assignment: :id })).to eq(
        { assignment: :id }
      )
    end

    it "builds a hash association when given an array of strings/symbols" do
      expect(DataFixup::PopulateRootAccountIdOnModels.hash_association([:submission, :assignment])).to eq(
        { submission: :root_account_id, assignment: :root_account_id }
      )
    end

    it "builds a hash association when given an array of hashes" do
      expect(DataFixup::PopulateRootAccountIdOnModels.hash_association([{ submission: :id }, { assignment: :id }])).to eq(
        { submission: :id, assignment: :id }
      )
    end

    it "builds a hash association when given a mixed array" do
      expect(DataFixup::PopulateRootAccountIdOnModels.hash_association([{ submission: :id }, :assignment])).to eq(
        { submission: :id, assignment: :root_account_id }
      )
    end
  end

  describe "#replace_polymorphic_associations" do
    it "leaves non-polymorphic associations alone" do
      expect(DataFixup::PopulateRootAccountIdOnModels.replace_polymorphic_associations(ContextModule,
                                                                                       { course: :root_account_id })).to eq({ course: :root_account_id })
    end

    it "leaves non-association dependencies alone" do
      expect(DataFixup::PopulateRootAccountIdOnModels.replace_polymorphic_associations(User,
                                                                                       { user_account_association: :root_account_id })).to eq({})
    end

    it "replaces polymorphic associations in the hash (in original order)" do
      expect(DataFixup::PopulateRootAccountIdOnModels.replace_polymorphic_associations(
               ContentTag, { context: [:root_account_id, :id], context_module: :root_account_id }
             )).to eq(
               {
                 course: [:root_account_id, :id],
                 assignment: [:root_account_id, :id],
                 account: Account.resolved_root_account_id_sql,
                 quiz: [:root_account_id, :id],
                 context_module: :root_account_id
               }
             )
    end

    it "allows overwriting for a previous association included in a polymorphic association" do
      expect(DataFixup::PopulateRootAccountIdOnModels.replace_polymorphic_associations(
               ContentTag, { context: :root_account_id, course: [:root_account_id, :id] }
             )).to eq(
               {
                 course: [:root_account_id, :id],
                 assignment: :root_account_id,
                 account: Account.resolved_root_account_id_sql,
                 quiz: :root_account_id
               }
             )
    end

    it "replaces account association with both root_account_id and id" do
      expect(DataFixup::PopulateRootAccountIdOnModels.replace_polymorphic_associations(
               Course, { root_account: :root_account_id, account: :root_account_id }
             )).to eq(
               {
                 account: Account.resolved_root_account_id_sql,
                 root_account: :root_account_id
               }
             )
    end
  end

  describe "#check_if_table_has_root_account" do
    it "returns correctly for tables with root_account_id" do
      DeveloperKey.create!(account: @course.account)
      expect(DataFixup::PopulateRootAccountIdOnModels.check_if_table_has_root_account(DeveloperKey, [:account])).to be true

      expect(DataFixup::PopulateRootAccountIdOnModels.check_if_table_has_root_account(ContextModule, [:course])).to be false
    end


    it "returns correctly for tables with root_account_ids" do
      @user.update_columns(root_account_ids: [@course.root_account_id])
      channel = CommunicationChannel.create!(user: @user, path: "canvas@example.com")
      expect(DataFixup::PopulateRootAccountIdOnModels.check_if_table_has_root_account(CommunicationChannel, [])).to be true
      channel.update_columns(root_account_ids: nil)
      expect(DataFixup::PopulateRootAccountIdOnModels.check_if_table_has_root_account(CommunicationChannel, [])).to be false
    end
  end

  describe "#check_if_association_has_root_account" do
    it "ignores nil reflections" do
      expect(DataFixup::PopulateRootAccountIdOnModels.check_if_association_has_root_account(User, nil)).to be true
    end
  end

  describe "#populate_root_account_ids" do
    it "only updates models with an id in the given range" do
      cm2 = @course.context_modules.create!
      cm2.update_columns(root_account_id: nil)

      DataFixup::PopulateRootAccountIdOnModels.populate_root_account_ids(ContextModule, { course: :root_account_id }, cm2.id, cm2.id)
      expect(@cm.reload.root_account_id).to be_nil
      expect(cm2.reload.root_account_id).to eq @course.root_account_id
    end

    it "restarts the table fixup job if there are no other root account populate delayed jobs of this type still running" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:run).once
      DataFixup::PopulateRootAccountIdOnModels.populate_root_account_ids(ContextModule, { course: :root_account_id }, @cm.id, @cm.id)
    end

    it "does not restart the table fixup job if there are items in this table that do not have root_account_id" do
      cm2 = @course.context_modules.create!
      cm2.update_columns(root_account_id: nil)

      expect(DataFixup::PopulateRootAccountIdOnModels).not_to receive(:run)
      DataFixup::PopulateRootAccountIdOnModels.populate_root_account_ids(ContextModule, { course: :root_account_id }, cm2.id, cm2.id)
    end
  end

  describe "#populate_root_account_ids_override" do
    let(:override) { DataFixup::PopulateRootAccountIdsOnCommunicationChannels }

    before do
      @user.update_columns(root_account_ids: [@course.root_account_id])
      @channel = CommunicationChannel.create!(user: @user, path: "canvas@example.com")
      @channel.update_columns(root_account_ids: nil)
    end

    it "calls #populate on the provided module" do
      expect(override).to receive(:populate).with(@channel.id, @channel.id).once
      DataFixup::PopulateRootAccountIdOnModels.populate_root_account_ids_override(CommunicationChannel, override, @channel.id, @channel.id)
    end

    it "restarts the table fixup job when the table is fully backfilled" do
      expect(DataFixup::PopulateRootAccountIdOnModels).to receive(:run).once
      DataFixup::PopulateRootAccountIdOnModels.populate_root_account_ids_override(CommunicationChannel, override, @channel.id, @channel.id)
      expect(@channel.reload.root_account_ids).to eq [@course.root_account_id]
    end

    it "does not restart the table fixup job when another row still needs backfilling" do
      other = CommunicationChannel.create!(user: @user, path: "other@example.com")
      other.update_columns(root_account_ids: nil)

      expect(DataFixup::PopulateRootAccountIdOnModels).not_to receive(:run)
      DataFixup::PopulateRootAccountIdOnModels.populate_root_account_ids_override(CommunicationChannel, override, other.id, other.id)
      expect(other.reload.root_account_ids).to eq [@course.root_account_id]
      expect(@channel.reload.root_account_ids).to be_nil
    end
  end

  describe "#create_column_names" do
    it "creates a single column name" do
      expect(DataFixup::PopulateRootAccountIdOnModels.create_column_names(Assignment.reflections["course"], :root_account_id)).to eq(
        "courses.root_account_id"
      )
    end

    it "coalesces multiple column names on a table" do
      expect(DataFixup::PopulateRootAccountIdOnModels.create_column_names(Course.reflections["account"], [:root_account_id, :id])).to eq(
        "COALESCE(accounts.root_account_id, accounts.id)"
      )
    end

    it "uses actual table names for strangely named columns" do
      expect(DataFixup::PopulateRootAccountIdOnModels.create_column_names(AssetUserAccess.reflections["context_course"], :root_account_id)).to eq(
        "courses.root_account_id"
      )
    end
  end

  describe ".scope_for_association_does_not_exist" do
    context "for specific associations of a polymorphic association" do
      it "returns the records for when the referenced record doesn't exist" do
        # Different association, not returned:
        f1 = Folder.create!(user: @user)

        # Course does not exist. Folder record returned.
        f2 = Folder.create!(context: @course)
        f2.update_columns(context_id: Course.last.id + 9999)

        # Cross-shard -- to be ignored (can't tell if it exists or not easily)
        f3 = Folder.create!(context: @course)
        f3.update_columns(context_id: ((Shard.last&.id.to_i + 99_999) * Shard::IDS_PER_SHARD) + 1)

        # Course exists. Not returned.
        f4 = Folder.create!(context: @course)
        result = described_class.scope_for_association_does_not_exist(Folder, :course).pluck(:id)

        expect(result).not_to include(f1.id)
        expect(result).to include(f2.id)
        expect(result).not_to include(f3.id)
        expect(result).not_to include(f4.id)
      end
    end

    context "for simple associations" do
      it "returns the records for when the referenced record doesn't exist" do
        # Just need some simple association w/o an FK constraint to test
        # this ... root_account on Favorite will do
        f1 = Favorite.create!(context: @course, user: @user)
        f1.update_columns(root_account_id: Account.last.id.to_i + 9999)
        f2 = Favorite.create!(context: @course, user: user_model)
        expect(f2.root_account_id).not_to be_nil
        result = described_class.scope_for_association_does_not_exist(Favorite, :root_account).pluck(:id)
        expect(result).to include(f1.id)
        expect(result).not_to include(f2.id)
      end
    end
  end
end
