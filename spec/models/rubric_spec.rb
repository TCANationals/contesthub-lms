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

describe Rubric do
  context "with a standalone rubric" do
    before :once do
      assignment_model
      rubric_model(context: @course, points_possible: 10)
    end
    context "rubric_criteria" do
      before do
        root_account_id = @course.root_account.id
        RubricCriterion.create!(rubric: @rubric, description: "criterion", points: 10, order: 1, created_by: @teacher, root_account_id:)
      end

      it "returns the rubric_criteria" do
        expect(@rubric.rubric_criteria.length).to eq 1
        expect(@rubric.rubric_criteria.first.description).to eq "criterion"
        expect(@rubric.rubric_criteria.first.points).to eq 10
      end

      it "marks all rubric_criteria as deleted when rubric deleted" do
        root_account_id = @course.root_account.id
        RubricCriterion.create!(rubric: @rubric, description: "criterion 2", points: 10, order: 2, created_by: @teacher, root_account_id:)
        @rubric.destroy
        expect(@rubric.rubric_criteria.first.workflow_state).to eq "deleted"
        expect(@rubric.rubric_criteria.second.workflow_state).to eq "deleted"
      end
    end

    it "deletes a shared rubric only when the last assignment using it is destroyed" do
      rubric = @rubric
      assignment2 = @course.assignments.create!(assignment_valid_attributes)
      rubric.associate_with(@assignment, @course, purpose: "grading")
      a2 = rubric.associate_with(assignment2, @course, purpose: "grading")

      assignment2.destroy
      expect(RubricAssociation.where(id: a2).first).to be_deleted

      rubric.reload
      expect(rubric).to be_active

      @assignment.destroy
      rubric.reload
      expect(rubric).to be_deleted
    end
  end

  context "with fractional_points" do
    it "allows fractional points" do
      course_factory
      data = [
        {
          points: 0.5,
          description: "Fraction row",
          id: 1,
          ratings: [
            { points: 0.5, description: "Rockin'", criterion_id: 1, id: 2 },
            { points: 0, description: "Lame", criterion_id: 1, id: 3 }
          ]
        }
      ]
      rubric = rubric_model({ context: @course, data: })
      expect(rubric.data.first[:points]).to be(0.5)
      expect(rubric.data.first[:ratings].first[:points]).to be(0.5)
    end

    it "rounds the total points to four decimal places" do
      course_factory

      criteria = {
        "0" => {
          points: 0.33333,
          description: "a criterion",
          id: "1",
          ratings: {
            "0" => { points: 0.33333, description: "ok", id: "2" },
            "1" => { points: 0, description: "not ok", id: "3" }
          }
        },
        "1" => {
          points: 0.33333,
          description: "also a criterion",
          id: "4",
          ratings: {
            "0" => { points: 0.33333, description: "ok", id: "5" },
            "1" => { points: 0, description: "not ok", id: "6" }
          }
        }
      }

      rubric = rubric_model({ context: @course })
      rubric.update_criteria({ criteria: })
      expect(rubric.points_possible).to eq 0.6667
    end
  end

  it "changes workflow state properly when archiving when enhanced_rubrics FF enabled" do
    allow(InstStatsd::Statsd).to receive(:distributed_increment).and_call_original
    expect(InstStatsd::Statsd).to receive(:distributed_increment).with("course.rubrics.archived").at_least(:once)
    course_with_teacher
    @course.enable_feature!(:enhanced_rubrics)
    rubric = rubric_model({ context: @course })
    rubric.archive
    expect(rubric.workflow_state).to eq "archived"
  end

  it "changes workflow state propertly when unarchiving when enhanced_rubrics FF enabled" do
    course_with_teacher
    @course.enable_feature!(:enhanced_rubrics)
    rubric = rubric_model({ context: @course })
    rubric.archive
    expect(rubric.workflow_state).to eq "archived"
    rubric.unarchive
    expect(rubric.workflow_state).to eq "active"
  end

  it "does not change workflow state when archiving when enhanced_rubrics FF disabled" do
    # remove this test when FF is removed
    course_with_teacher
    @course.account.disable_feature!(:enhanced_rubrics)
    rubric = rubric_model({ context: @course })
    rubric.archive
    expect(rubric.workflow_state).to eq "active"
    @course.enable_feature!(:enhanced_rubrics)
  end

  it "is cool about duplicate titles" do
    course_with_teacher

    r1 = rubric_model({ context: @course, title: "rubric" })
    expect(r1.title).to eql "rubric"

    r2 = rubric_model({ context: @course, title: "rubric" })
    expect(r2.title).to eql "rubric (1)"

    r1.destroy

    r3 = rubric_model({ context: @course, title: "rubric" })
    expect(r3.title).to eql "rubric"

    r3.title = "rubric"
    r3.save!
    expect(r3.title).to eql "rubric"
  end

  describe "#update_with_association group 1" do
    before :once do
      course_with_teacher
      assignment_model(points_possible: 20)
      @rubric = Rubric.new title: "r", context: @course
    end

    def test_rubric_associations(opts)
      expect(@rubric).to be_new_record
      # need to run the test 2x because the code path is different for new rubrics
      2.times do
        @rubric.update_with_association(@teacher,
                                        {
                                          id: @rubric.id,
                                          title: @rubric.title,
                                          criteria: {
                                            "0" => {
                                              description: "correctness",
                                              points: 15,
                                              ratings: { "0" => { points: 15, description: "asdf" } },
                                            },
                                          },
                                        },
                                        @course,
                                        {
                                          association_object: @assignment,
                                          update_if_existing: true,
                                          use_for_grading: "1",
                                          purpose: "grading",
                                          skip_updating_points_possible: opts[:leave_different]
                                        })
        yield
      end
    end

    it "doesn't accidentally update assignment points" do
      test_rubric_associations(leave_different: true) do
        expect(@rubric.points_possible).to eq 15
        expect(@assignment.reload.points_possible).to eq 20
      end
    end

    it "does update assignment points if you want it to" do
      test_rubric_associations(leave_different: false) do
        expect(@rubric.points_possible).to eq 15
        expect(@assignment.reload.points_possible).to eq 15
      end
    end
  end

  describe "#destroy_for" do
    before do
      course_factory
      assignment_model
      rubric_model
    end

    it "does not destroy associations when deleted from an account" do
      @rubric.associate_with(@assignment, @course, purpose: "grading")
      @rubric.destroy_for(@course.account)
      expect(@rubric.rubric_associations).to be_present
    end

    it "destroys rubric associations within context when deleted from a course" do
      course_factory
      course1 = Course.first
      course2 = Course.last
      assignment2 = course2.assignments.create! title: "Assignment 2: Electric Boogaloo",
                                                points_possible: 20
      @rubric.associate_with(@assignment, course1, purpose: "grading")
      @rubric.associate_with(assignment2, course2, purpose: "grading")
      expect(@rubric.rubric_associations.length).to eq 2
      @rubric.destroy_for(course1)
      @rubric.reload
      expect(@rubric.rubric_associations.length).to eq 1
    end
  end

  it "excludes standalone reference ratings from the possible score after editing" do
    rubric = Rubric.new
    criteria = {
      "0" => { description: "Reference", ignore_for_scoring: "true", ratings: { "0" => { description: "Ready", points: 10 } } },
      "1" => { description: "Graded", ignore_for_scoring: "false", ratings: { "0" => { description: "Correct", points: 5 } } }
    }
    result = rubric.generate_criteria({ title: "Contest", criteria: })
    expect(result.points_possible).to eq 5
    expect(result.criteria.first[:ignore_for_scoring]).to be true
    expect(result.criteria.first[:ratings].first[:points]).to eq 10
  end

  it "normalizes criteria for comparison" do
    criteria = [{ id: "45_392",
                  description: "Description of criterion",
                  long_description: "",
                  points: 5,
                  ignore_for_scoring: nil,
                  title: "Description of criterion",
                  ratings: [{ description: "Full Marks",
                              id: "blank",
                              criterion_id: "45_392",
                              points: 5 },
                            { description: "No Marks",
                              id: "blank_2",
                              criterion_id: "45_392",
                              points: 0 }] }]
    expect(Rubric.normalize(criteria)).to eq(
      [{ "description" => "Description of criterion",
         "points" => 5.0,
         "id" => "45_392",
         "ratings" =>
          [{ "description" => "Full Marks",
             "points" => 5.0,
             "criterion_id" => "45_392",
             "id" => "blank" },
           { "description" => "No Marks",
             "points" => 0.0,
             "criterion_id" => "45_392",
             "id" => "blank_2" }] }]
    )
  end

  describe ".normalize long_description line endings" do
    it "normalizes \\r\\n to \\n in criterion long_description" do
      criteria = [{ id: "c1", description: "Criterion", long_description: "line1\r\nline2\r\nline3", points: 5, ratings: [] }]
      result = Rubric.normalize(criteria)
      expect(result[0]["long_description"]).to eq("line1\nline2\nline3")
    end

    it "leaves \\n-only long_description unchanged" do
      criteria = [{ id: "c1", description: "Criterion", long_description: "line1\nline2", points: 5, ratings: [] }]
      result = Rubric.normalize(criteria)
      expect(result[0]["long_description"]).to eq("line1\nline2")
    end

    it "treats criteria with \\r\\n and \\n long_descriptions as equal after normalization" do
      with_crlf = [{ id: "c1", description: "Criterion", long_description: "line1\r\nline2", points: 5, ratings: [] }]
      with_lf   = [{ id: "c1", description: "Criterion", long_description: "line1\nline2", points: 5, ratings: [] }]
      expect(Rubric.normalize(with_crlf)).to eq(Rubric.normalize(with_lf))
    end
  end

  describe "#update_criteria" do
    context "populates blank titles" do
      before do
        rubric_model
        @rubric.update_criteria(
          criteria: {
            "0" => {
              description: "",
              ratings: {
                "0" => {
                  description: ""
                }
              }
            }
          }
        )
      end

      it "populates blank criterion title" do
        expect(@rubric.criteria[0][:description]).to eq "No Description"
      end

      it "populates blank rating title" do
        expect(@rubric.criteria[0][:ratings][0][:description]).to eq "No Description"
      end
    end

    context "updates description to be xss safe" do
      before do
        assignment_model
        rubric_model(context: @course)
        @rubric.update_criteria(
          criteria: {
            "0" => {
              long_description: "<script>alert('danger');</script>",
              ratings: {
                "0" => {
                  description: ""
                }
              }
            }
          }
        )
      end

      it "cannot be used for XSS when edited directly" do
        expect(@rubric.criteria[0][:long_description]).to eq "&lt;script&gt;alert(&#39;danger&#39;);&lt;/script&gt;"
      end
    end

    describe "ordering of contents" do
      let(:rubric) { Rubric.new }

      it "sorts criteria based on the numerical values of their hash keys" do
        rubric.update_criteria(
          criteria: {
            "206000" => {
              description: "aaaaa",
              ratings: { "0" => { description: "" } }
            },
            "106215" => {
              description: "bbbbb",
              ratings: { "0" => { description: "" } }
            },
            "6043341" => {
              description: "ccccc",
              ratings: { "0" => { description: "" } }
            },
            "fred" => {
              description: "ddddd",
              ratings: { "0" => { description: "" } }
            }
          },
          title: "my rubric"
        )

        expect(rubric.criteria.pluck(:description)).to eq %w[ddddd bbbbb aaaaa ccccc]
      end

      it "sorts ratings within each criterion by the number of points in descending order" do
        rubric.update_criteria(
          criteria: {
            "1" => {
              description: "aaaaa",
              ratings: {
                "0" => { description: "ok", points: 5 },
                "1" => { description: "good", points: 10 },
                "2" => { description: "bad" }
              }
            }
          },
          title: "my rubric"
        )

        criterion = rubric.criteria.first
        expect(criterion[:ratings].pluck(:description)).to eq %w[good ok bad]
      end

      it "sorts ratings with the same number of points by description" do
        rubric.update_criteria(
          criteria: {
            "1" => {
              description: "aaaaa",
              ratings: {
                "0" => { description: "ok", points: 5 },
                "1" => { description: "also ok", points: 5 },
                "2" => { description: "ok too", points: 5 }
              }
            }
          },
          title: "my rubric"
        )

        criterion = rubric.criteria.first
        expect(criterion[:ratings].pluck(:description)).to eq ["also ok", "ok", "ok too"]
      end
    end
  end

  describe "create" do
    let(:root_account) { Account.default }

    it "sets the root_account_id using course" do
      course_model
      rubric_for_course
      expect(@rubric.root_account_id).to eq @course.root_account_id
    end

    it "sets the root_account_id using root account" do
      rubric_model
      expect(@rubric.root_account_id).to eq root_account.id
    end

    it "sets the root_account_id using sub account" do
      sub_account = root_account.sub_accounts.create!
      rubric_model({ context: sub_account })
      expect(@rubric.root_account_id).to eq sub_account.root_account_id
    end
  end

  context "scope methods" do
    before do
      student_in_course
    end

    def make_rubric(*attributes, **opts)
      opts[:context] ||= @course
      opts[:user] ||= @student
      rubric = rubric_model(opts)

      if attributes.intersect?([:assessed, :associated])
        assignment = assignment_model(course: @course)
        association = rubric_association_model(**opts, rubric:, association_object: assignment, purpose: "grading")
        rubric_assessment_model(**opts, rubric:, rubric_association: association) if attributes.include?(:assessed)
      end

      rubric
    end

    describe "unassessed" do
      it "distinguishes assessed from unassessed" do
        _assessed_account_rubric = make_rubric(:assessed, context: @account)
        _assessed_course_rubric = make_rubric(:assessed)
        unassessed_account_rubric = make_rubric(:associated, context: @account)
        unassessed_course_rubric = make_rubric(:associated)
        new_account_rubric = make_rubric(context: @account)
        new_course_rubric = make_rubric

        expect(Rubric.unassessed).to contain_exactly(new_account_rubric, new_course_rubric, unassessed_account_rubric, unassessed_course_rubric)
      end

      it "excludes deleted and assessed rubrics when combined with active" do
        make_rubric(:assessed)
        make_rubric.destroy
        unassessed = make_rubric(:associated)
        expect(Rubric.active.unassessed).to contain_exactly(unassessed)
      end
    end
  end

  it "allows updates to button_display" do
    course_factory
    rubric_model
    expect(@rubric.button_display).to eq "numeric"
    @rubric.button_display = "points"
    @rubric.save!
    expect(@rubric.button_display).to eq "points"
  end

  describe "#associations_need_update?" do
    let_once(:course) { Course.create! }
    let(:rubric) do
      Rubric.create!(
        title: "Test Rubric",
        context: course,
        data: [{
          description: "Criterion 1",
          points: 10,
          id: "crit1",
          ratings: [
            { description: "Good", points: 10, id: "rat1", criterion_id: "crit1" },
            { description: "Bad", points: 0, id: "rat2", criterion_id: "crit1" }
          ]
        }]
      )
    end

    it "returns true when workflow_state changes" do
      rubric.update!(workflow_state: "deleted")
      expect(rubric.associations_need_update?).to be true
    end

    it "returns true when criteria content changes" do
      changed_data = [{
        description: "Changed Criterion",
        points: 10,
        id: "crit1",
        ratings: [
          { description: "Good", points: 10, id: "rat1", criterion_id: "crit1" },
          { description: "Bad", points: 0, id: "rat2", criterion_id: "crit1" }
        ]
      }]
      rubric.update!(data: changed_data)
      expect(rubric.associations_need_update?).to be true
    end

    it "returns false when data is saved but criteria are semantically unchanged" do
      rubric.update!(data: rubric.data)
      expect(rubric.associations_need_update?).to be false
    end

    it "returns false when neither workflow_state nor data changes" do
      rubric.update!(title: "New Title")
      expect(rubric.associations_need_update?).to be false
    end
  end

  describe "#criteria_has_changed?" do
    let_once(:course) { Course.create! }
    let(:original_data) do
      [{
        description: "Criterion 1",
        points: 10,
        id: "crit1",
        ratings: [
          { description: "Good", points: 10, id: "rat1", criterion_id: "crit1" },
          { description: "Bad", points: 0, id: "rat2", criterion_id: "crit1" }
        ]
      }]
    end
    let(:rubric) { Rubric.create!(title: "Test Rubric", context: course, data: original_data) }

    it "returns false when criteria are identical" do
      expect(rubric.criteria_has_changed?(original_data)).to be false
    end

    it "returns true when criterion description changes" do
      changed = original_data.deep_dup
      changed[0][:description] = "Different Description"
      expect(rubric.criteria_has_changed?(changed)).to be true
    end

    it "returns true when criterion points change" do
      changed = original_data.deep_dup
      changed[0][:points] = 20
      expect(rubric.criteria_has_changed?(changed)).to be true
    end

    it "returns true when a rating is added" do
      changed = original_data.deep_dup
      changed[0][:ratings] << { description: "Okay", points: 5, id: "rat3", criterion_id: "crit1" }
      expect(rubric.criteria_has_changed?(changed)).to be true
    end

    it "returns true when a rating description changes" do
      changed = original_data.deep_dup
      changed[0][:ratings][0][:description] = "Excellent"
      expect(rubric.criteria_has_changed?(changed)).to be true
    end

    it "returns false when criterion_use_range is false and previous criterion_use_range was not set" do
      data_with_range = original_data.deep_dup
      data_with_range[0][:criterion_use_range] = false
      rubric.update!(data: data_with_range)
      expect(rubric.criteria_has_changed?(data_with_range)).to be false
    end

    it "returns false when long_description differs only in \\r\\n vs \\n line endings" do
      crlf_data = original_data.deep_dup
      crlf_data[0][:long_description] = "line1\r\nline2"
      rubric.update!(data: crlf_data)
      lf_data = original_data.deep_dup
      lf_data[0][:long_description] = "line1\nline2"
      expect(rubric.criteria_has_changed?(lf_data)).to be false
    end
  end
end
