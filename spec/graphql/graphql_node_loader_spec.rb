# frozen_string_literal: true

#
# Copyright (C) 2022 - present Instructure, Inc.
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

describe GraphQLNodeLoader do
  before :once do
    @account = Account.default
    @admin = account_admin_user(account: @account)
  end

  let!(:context) { { current_user: @admin } }
  let!(:user_without_permisssion) { user_model }

  describe ".load" do
    describe "EnrollmentTerm" do
      it "returns nil if invalid sis id" do
        GraphQL::Batch.batch do
          GraphQLNodeLoader.load("TermBySis", "garbage", context).then do |result|
            expect(result).to be_nil
          end
        end
      end
    end

    describe "SubmissionByAssignmentAndUser" do
      let!(:course) { course_model }
      let!(:teacher) { teacher_in_course(active_all: true, course:).user }
      let!(:student) { student_in_course(active_all: true, course:).user }
      let(:context) { { current_user: teacher } }
      let!(:assignment) { assignment_model(course:) }

      it "returns a submission to a teacher" do
        GraphQL::Batch.batch do
          GraphQLNodeLoader.load("SubmissionByAssignmentAndUser",
                                 { assignment_id: assignment.id, user_id: student.id },
                                 context).then do |result|
            expect(result).not_to be_nil
          end
        end
      end

      it "does return a submission to a student for an assignment" do
        GraphQL::Batch.batch do
          GraphQLNodeLoader.load("SubmissionByAssignmentAndUser",
                                 { assignment_id: assignment.id, user_id: student.id },
                                 { current_user: student }).then do |result|
            expect(result).not_to be_nil
          end
        end
      end
    end
  end
end
