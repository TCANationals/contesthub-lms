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
  context "course copy rubrics" do
    include_context "course copy"

    it "creates rubrics in new course if external context not found" do
      hash = {
        "reusable" => false,
        "public" => false,
        "hide_score_total" => nil,
        "free_form_criterion_comments" => nil,
        "points_possible" => nil,
        "data" => [{ "id" => "1",
                     "description" => "Accuracy",
                     "long_description" => nil,
                     "points" => 3,
                     "title" => "Accuracy",
                     "ratings" => [{ "description" => "Rockin'",
                                     "id" => "2",
                                     "criterion_id" => "1",
                                     "points" => 3 }] }],
        "read_only" => false,
        "description" => nil,
        "external_identifier" => "0",
        "title" => "root rubric",
        "migration_id" => "id1072dcf40e801c6468d9eaa5774e56d"
      }

      Importers::RubricImporter.import_from_migration(hash, @cm)

      expect(@cm.warnings).to be_empty

      new_rubric = @copy_to.rubrics.first
      expect(new_rubric.id).not_to eq 0
      expect(new_rubric.title).to eq hash["title"]
    end

    it "copies assignment rubric associations and their grading settings" do
      create_rubric_asmnt
      @assoc.summary_data = { saved_comments: { "309_6312" => ["what the comment", "hey"] } }
      @assoc.save!

      run_course_copy

      rub = @copy_to.rubrics.where(migration_id: mig_id(@rubric)).first
      expect(rub).not_to be_nil

      %i[description id points].each do |k|
        expect(rub.data.first[k]).to eq @rubric.data.first[k]
      end
      %i[criterion_id description id points].each do |k|
        rub.data.first[:ratings].each_with_index do |criterion, i|
          expect(criterion[k]).to eq @rubric.data.first[:ratings][i][k]
        end
      end

      asmnt2 = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      expect(asmnt2.rubric.id).to eq rub.id
      expect(asmnt2.rubric_association.use_for_grading).to be true
      expect(asmnt2.rubric_association.hide_score_total).to be true
      expect(asmnt2.rubric_association.summary_data).to eq @assoc.summary_data
    end

    it "copies rubrics associated with assignments when rubric isn't selected" do
      create_rubric_asmnt
      @cm.copy_options = {
        assignments: { mig_id(@assignment) => "1" },
      }
      @cm.save!
      run_course_copy

      rub = @copy_to.rubrics.where(migration_id: mig_id(@rubric)).first
      expect(rub).not_to be_nil
      asmnt2 = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      expect(asmnt2.rubric.id).to eq rub.id
    end
  end
end
