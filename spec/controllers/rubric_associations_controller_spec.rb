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

describe RubricAssociationsController do
  describe "POST 'create'" do
    it "requires authorization" do
      course_with_teacher(active_all: true)
      rubric_association_model(user: @user, context: @course)
      post "create", params: { course_id: @course.id, rubric_association: { rubric_id: @rubric.id } }
      assert_unauthorized
    end

    it "assigns variables" do
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course)
      post "create", params: { course_id: @course.id,
                               rubric_association: { rubric_id: @rubric.id,
                                                     title: "some association",
                                                     association_type: @rubric_association.association_object.class.name,
                                                     association_id: @rubric_association.association_object.id } }
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association].title).to eql("some association")
      expect(response).to be_successful
    end

    it "creates without manager_rubrics permission" do
      course_with_teacher_logged_in(active_all: true)
      @course.account.role_overrides.create! role: teacher_role, permission: "manage_rubrics", enabled: false
      rubric_association_model(user: @user, context: @course)
      post "create", params: { course_id: @course.id,
                               rubric_association: { rubric_id: @rubric.id,
                                                     title: "some association",
                                                     association_type: @rubric_association.association_object.class.name,
                                                     association_id: @rubric_association.association_object.id } }
      expect(response).to be_successful
    end

    describe "association_count in JSON response" do
      it "includes association_count when there is one association" do
        course_with_teacher_logged_in(active_all: true)
        rubric = @course.rubrics.create!(title: "Test Rubric")
        assignment = @course.assignments.create!(title: "Test Assignment")

        post "create", params: {
          course_id: @course.id,
          rubric_association: {
            rubric_id: rubric.id,
            association_type: "Assignment",
            association_id: assignment.id
          }
        }

        expect(response).to be_successful
        json_response = json_parse(response.body)
        expect(json_response["rubric_association"]["association_count"]).to eq 1
      end

      it "includes correct association_count when there are multiple associations" do
        course_with_teacher_logged_in(active_all: true)
        rubric = @course.rubrics.create!(title: "Test Rubric")
        assignment1 = @course.assignments.create!(title: "Test Assignment 1")
        assignment2 = @course.assignments.create!(title: "Test Assignment 2")

        # Create first association
        RubricAssociation.create!(
          rubric:,
          association_object: assignment1,
          context: @course,
          purpose: "grading"
        )

        # Create second association via API
        post "create", params: {
          course_id: @course.id,
          rubric_association: {
            rubric_id: rubric.id,
            association_type: "Assignment",
            association_id: assignment2.id
          }
        }

        expect(response).to be_successful
        json_response = json_parse(response.body)
        expect(json_response["rubric_association"]["association_count"]).to eq 2
      end
    end

    describe "rubrics associated in a different" do
      specs_require_sharding
      describe "course" do
        before do
          course_factory
          mixed_rubric_model
          @course2 = course_factory
          course_with_teacher_logged_in(active_all: true, course: @course2)
        end

        it "duplicates the associated rubric" do
          expect do
            post "create", params: { course_id: @course2.id, rubric_association: { rubric_id: @rubric.id } }
          end.to change {
            Rubric.count
          }.by(1)
          expect(assigns[:rubric].context).to eq @course2
          expect(assigns[:rubric].data).to eq @rubric.data
        end

        it "duplicates the associated rubric into the correct shard" do
          @rubric.context = @course2
          @shard2.activate do
            account_model
            @course3 = course_factory(account: @account)
            @assignment = assignment_model(course: @course3)
            course_with_teacher_logged_in(active_all: true, course: @course3)
          end
          post "create", params: { course_id: @course3.id, rubric_association: { rubric_id: @rubric.id, association_id: @assignment.id, association_type: "Assignment" } }
          expect(assigns[:rubric].context).to eq @course3
          expect(assigns[:rubric].data).to eq @rubric.data
          expect(assigns[:rubric].shard).to eq @shard2
        end
      end

      describe "account" do
        before do
          account_model
          mixed_rubric_model(context: @account)
          course_with_teacher_logged_in(active_all: true, course: @course)
        end

        it "does not duplicate the rubric" do
          expect do
            post "create", params: { course_id: @course.id, rubric_association: { rubric_id: @rubric.id } }
          end.not_to change {
            Rubric.count
          }
          expect(assigns[:rubric]).to eq @rubric
        end
      end
    end
  end

  describe "PUT 'update'" do
    it "requires authorization" do
      course_with_teacher(active_all: true)
      rubric_association_model(user: @user, context: @course)
      put "update", params: { course_id: @course.id, id: @rubric_association.id }
      assert_unauthorized
    end

    it "assigns variables" do
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course)
      put "update", params: { course_id: @course.id, id: @rubric_association.id, rubric_association: { title: "some association" } }
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association].title).to eql("some association")
      expect(response).to be_successful
    end

    it "updates the rubric if updateable" do
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course)
      put "update", params: { course_id: @course.id, id: @rubric_association.id, rubric: { title: "new title" }, rubric_association: { title: "some association" } }
      expect(assigns[:rubric]).not_to be_nil
      expect(assigns[:rubric].title).to eql("new title")
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association].title).to eql("some association")
      expect(response).to be_successful
    end

    it "does not update the rubric if not updateable (should make a new one instead)" do
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course, purpose: "grading")
      @rubric.associate_with(@course, @course, purpose: "grading")
      put "update", params: { course_id: @course.id, id: @rubric_association.id, rubric: { title: "new title" }, rubric_association: { title: "some association" } }
      expect(assigns[:rubric]).not_to be_nil
      expect(assigns[:rubric].title).not_to eql("new title")
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association].title).to eql("some association")
      expect(response).to be_successful
    end
  end

  describe "DELETE 'destroy'" do
    it "requires authorization" do
      course_with_teacher(active_all: true)
      rubric_association_model(user: @user, context: @course)
      delete "destroy", params: { course_id: @course.id, id: @rubric_association.id }
      assert_unauthorized
    end

    it "deletes the rubric if deletable" do
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course)
      delete "destroy", params: { course_id: @course.id, id: @rubric_association.id }
      expect(response).to be_successful
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association]).to be_deleted
      expect(assigns[:rubric]).not_to be_nil
      expect(assigns[:rubric]).to be_deleted
    end

    it "should_not delete the rubric if still created at the context level instead of the assignment level" do
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course)
      @rubric.associate_with(@course, @course, purpose: "bookmark")
      delete "destroy", params: { course_id: @course.id, id: @rubric_association.id }
      expect(response).to be_successful
      expect(assigns[:rubric]).not_to be_nil
      expect(assigns[:rubric]).not_to be_deleted
      expect(assigns[:rubric]).not_to be_frozen
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association]).to be_deleted
    end

    it "deletes only the association if the rubric is not deletable" do
      rubric_association_model
      course_with_teacher_logged_in(active_all: true)
      rubric_association_model(user: @user, context: @course, rubric: @rubric, purpose: "grading")
      @rubric.associate_with(@course, @course, purpose: "grading")
      @rubric.associate_with(@course, @course, purpose: "bookmark")
      delete "destroy", params: { course_id: @course.id, id: @rubric_association.id }
      expect(response).to be_successful
      expect(assigns[:rubric]).not_to be_nil
      expect(assigns[:rubric]).not_to be_deleted
      expect(assigns[:rubric]).not_to be_frozen
      expect(assigns[:association]).not_to be_nil
      expect(assigns[:association]).to be_deleted
    end

    it "deletes the rubric when its last association is removed" do
      course_with_teacher_logged_in(active_all: true)
      mixed_rubric_model
      rubric_association_model(user: @user, context: @course, rubric: @rubric)

      delete "destroy", params: { course_id: @course.id, id: @rubric_association.id }

      expect(@rubric.reload.deleted?).to be_truthy
    end
  end
end
