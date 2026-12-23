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

describe StickySisFields do
  def create_course
    Course.process_as_sis do
      Course.create!(name: "1", course_code: "2", account: Account.default)
    end
  end

  it "sets sis stickiness for changed fields" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "3"
    ac.sis_source_id = "4"
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.course_code = "5"
    ac.name = "1"
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.reload
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.name = "3"
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.reload
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.clear_sis_stickiness(:course_code)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.reload
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.clear_sis_stickiness(:name, :crap)
    ac.add_sis_stickiness(:name)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.reload
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.add_sis_stickiness(:name, :crap)
    ac.clear_sis_stickiness(:name)
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.reload
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.stuck_sis_fields = %i[name course_code crap]
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.reload
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
  end

  it "sets sis stickiness for changed fields without reloading" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "3"
    ac.sis_source_id = "4"
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.course_code = "5"
    ac.name = "1"
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.name = "3"
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.clear_sis_stickiness(:course_code)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.clear_sis_stickiness(:name, :crap)
    ac.add_sis_stickiness(:name)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.add_sis_stickiness(:name, :crap)
    ac.clear_sis_stickiness(:name)
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [].to_set
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.stuck_sis_fields = %i[name course_code crap]
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
  end

  it "sets sis stickiness for changed fields with new models" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "3"
    ac.sis_source_id = "4"
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.course_code = "5"
    ac.name = "1"
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.name = "3"
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.clear_sis_stickiness(:course_code)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.clear_sis_stickiness(:name, :crap)
    ac.add_sis_stickiness(:name)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.add_sis_stickiness(:name, :crap)
    ac.clear_sis_stickiness(:name)
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.stuck_sis_fields = %i[name course_code crap]
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac.save!
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
  end

  context "clear_sis_stickiness" do
    it "clears out fields that are in the saved list" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.name = "ac name"
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.clear_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
    end

    it "clears out fields that are in the stuck list" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.add_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.clear_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
    end

    it "ignores fields that already unstuck" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.name = "ac name"
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.clear_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.clear_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.clear_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
    end
  end

  context "add_sis_stickiness" do
    it "ignores fields that are in the saved list" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.name = "ac name"
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.add_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
    end

    it "ignores fields that are in the stuck list" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.add_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.add_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
    end

    it "adds fields that are in the unstuck list" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.name = "ac name"
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.clear_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.add_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
    end

    it "adds fields that aren't anywhere yet" do
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.add_sis_stickiness(:name)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
    end
  end

  it "doesn't write to the database when there's not a change" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    expect(ac).not_to receive(:[]=).with(:stuck_sis_fields, anything)
    ac.save!
    ac.add_sis_stickiness(:name)
    ac.clear_sis_stickiness(:name)
    ac.save!
  end

  it "writes to the database when there's a change" do
    ac = create_course
    ac.add_sis_stickiness(:name)
    allow(ac).to receive(:[]=).with("root_account_id", Account.default.id)
    allow(ac).to receive(:[]=).with("account_id", Account.default.id)
    allow(ac).to receive(:[]=).with("enrollment_term_id", Account.default.default_enrollment_term.id)
    expect(ac).to receive(:[]=).with("stuck_sis_fields", "name")
    ac.save!
  end

  it "always returns an empty list and not run callbacks when just overriding" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "ac name"
    ac.save!
    expect(Course.find(ac.id).stuck_sis_fields).to eq [:name].to_set
    Course.process_as_sis override_sis_stickiness: true do
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
      expect(ac.send(:calculate_currently_stuck_sis_fields)).to eq [:name].to_set
      ac.course_code = "ac short name"
      expect(ac.stuck_sis_fields).to eq [].to_set
      expect(ac.send(:calculate_currently_stuck_sis_fields)).to eq [:name, :course_code].to_set
      ac.save!
    end
    expect(Course.find(ac.id).stuck_sis_fields).to eq [:name].to_set
  end

  it "always returns an empty list and run callbacks when overriding and adding" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "ac name"
    ac.save!
    expect(Course.find(ac.id).stuck_sis_fields).to eq [:name].to_set
    Course.process_as_sis override_sis_stickiness: true, add_sis_stickiness: true do
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
      expect(ac.send(:calculate_currently_stuck_sis_fields)).to eq [:name].to_set
      ac.course_code = "ac short name"
      expect(ac.stuck_sis_fields).to eq [].to_set
      expect(ac.send(:calculate_currently_stuck_sis_fields)).to eq [:name, :course_code].to_set
      ac.save!
    end
    expect(Course.find(ac.id).stuck_sis_fields).to eq [:name, :course_code].to_set
  end

  it "always returns an empty list and run callbacks when overriding and clearing" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "ac name"
    ac.save!
    expect(Course.find(ac.id).stuck_sis_fields).to eq [:name].to_set
    Course.process_as_sis override_sis_stickiness: true, clear_sis_stickiness: true do
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [].to_set
      expect(ac.send(:calculate_currently_stuck_sis_fields)).to eq [:name].to_set
      ac.course_code = "ac short name"
      expect(ac.stuck_sis_fields).to eq [].to_set
      expect(ac.send(:calculate_currently_stuck_sis_fields)).to eq [:name, :course_code].to_set
      ac.save!
    end
    expect(Course.find(ac.id).stuck_sis_fields).to eq [].to_set
  end

  it "allows setting via stuck_sis_fields=" do
    ac = create_course
    ac.stuck_sis_fields = [:name]
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.stuck_sis_fields = []
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.save!
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.stuck_sis_fields = [:name]
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.save!
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.stuck_sis_fields = [:course_code]
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
    ac.save!
    ac = Course.find(ac.id)
    expect(ac.stuck_sis_fields).to eq [:course_code].to_set
  end

  context "clear_sis_stickiness option" do
    it "clears out the saved list" do
      ac = create_course
      ac.stuck_sis_fields = [:name]
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      ac.save!
      ac = Course.find(ac.id)
      expect(ac.stuck_sis_fields).to eq [:name].to_set
      Course.process_as_sis clear_sis_stickiness: true do
        Course.find(ac.id).save!
      end
      expect(Course.find(ac.id).stuck_sis_fields).to eq [].to_set
    end

    it "clears out the work lists and cache" do
      ac = create_course
      ac.add_sis_stickiness :name
      ac.save!
      ac.stuck_sis_fields = [:course_code]
      expect(ac.instance_variable_get(:@sis_fields_to_stick)).to eq [:course_code].to_set
      expect(ac.instance_variable_get(:@sis_fields_to_unstick)).to eq [:name].to_set
      expect(ac.send(:stuck_sis_fields_cache)).to eq [:name].to_set
      Course.process_as_sis clear_sis_stickiness: true do
        ac.save!
      end
      expect(ac.instance_variable_get(:@sis_fields_to_stick)).to eq [].to_set
      expect(ac.instance_variable_get(:@sis_fields_to_unstick)).to eq [].to_set
      expect(ac.send(:stuck_sis_fields_cache)).to eq [].to_set
      expect(ac.stuck_sis_fields).to eq [].to_set
    end
  end

  it "only processes changed fields marked as sticky" do
    old_sticky_sis_fields = Course.sticky_sis_fields
    begin
      ac = create_course
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.save!
      ac.reload
      ac.name = "name 2"
      ac.course_code = "name 3"
      ac.sis_source_id = "name 4"
      expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
      ac.save!
      ac.reload
      expect(ac.stuck_sis_fields).to eq [:name, :course_code].to_set
      ac.stuck_sis_fields = [].to_set
      ac.save!
      ac.reload
      expect(ac.stuck_sis_fields).to eq [].to_set
      Course.are_sis_sticky :name, :course_code, :sis_source_id
      expect(Course.sticky_sis_fields).to eq %i[name course_code sis_source_id].to_set
      ac.name = "name 5"
      ac.course_code = "name 6"
      ac.sis_source_id = "name 7"
      expect(ac.stuck_sis_fields).to eq %i[name course_code sis_source_id].to_set
    ensure
      Course.sticky_sis_fields = old_sticky_sis_fields
      expect(Course.sticky_sis_fields).to eq old_sticky_sis_fields
    end
  end

  it "leaves fields (that may be invalid) in the db alone if untouched" do
    old_sticky_sis_fields = Course.sticky_sis_fields
    begin
      ac = create_course
      Course.are_sis_sticky :name, :course_code, :sis_source_id
      expect(Course.sticky_sis_fields).to eq %i[name course_code sis_source_id].to_set
      expect(ac.stuck_sis_fields).to eq [].to_set
      ac.save!
      ac.reload
      ac.name = "name 3"
      ac.sis_source_id = "name 4"
      expect(ac.stuck_sis_fields).to eq [:name, :sis_source_id].to_set
      ac.save!
      Course.are_sis_sticky :name, :course_code
      ac.reload
      expect(ac.stuck_sis_fields).to eq [:name, :sis_source_id].to_set
      ac.course_code = "name 2"
      expect(ac.stuck_sis_fields).to eq %i[name course_code sis_source_id].to_set
      ac.clear_sis_stickiness :name
      expect(ac.stuck_sis_fields).to eq [:course_code, :sis_source_id].to_set
      ac.save!
      ac = Course.find ac.id
      expect(ac.stuck_sis_fields).to eq [:course_code, :sis_source_id].to_set
    ensure
      Course.sticky_sis_fields = old_sticky_sis_fields
      expect(Course.sticky_sis_fields).to eq old_sticky_sis_fields
    end
  end

  it "allows removing changed fields" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.name = "name 2"
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.clear_sis_stickiness :name
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.save!
    ac = Course.find ac.id
    expect(ac.stuck_sis_fields).to eq [].to_set
  end

  it "allows removing changed and added fields" do
    ac = create_course
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.add_sis_stickiness :name
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.name = "name 2"
    expect(ac.stuck_sis_fields).to eq [:name].to_set
    ac.clear_sis_stickiness :name
    expect(ac.stuck_sis_fields).to eq [].to_set
    ac.save!
    ac = Course.find ac.id
    expect(ac.stuck_sis_fields).to eq [].to_set
  end

  context "process_as_sis" do
    it "works nested (should save and restore options)" do
      old_sis_stickiness_options = {}
      begin
        Course.sis_stickiness_options = {}
        Course.process_as_sis do
          expect(Course.sis_stickiness_options).to eq({})
          Course.process_as_sis override_sis_stickiness: true do
            expect(Course.sis_stickiness_options).to eq({ override_sis_stickiness: true })
            Course.process_as_sis clear_sis_stickiness: true do
              expect(Course.sis_stickiness_options).to eq({ clear_sis_stickiness: true })
            end
            expect(Course.sis_stickiness_options).to eq({ override_sis_stickiness: true })
          end
          expect(Course.sis_stickiness_options).to eq({})
        end
        expect(Course.sis_stickiness_options).to eq({})
      ensure
        Course.sis_stickiness_options = old_sis_stickiness_options
        expect(Course.sis_stickiness_options).to eq old_sis_stickiness_options
      end
    end

    describe "callback firing" do
      before(:once) do
        @ac = Course.create!(
          name: "1",
          course_code: "2",
          account: Account.default,
          root_account: Account.default,
          enrollment_term: Account.default.default_enrollment_term
        )
      end

      it "fires on normal save" do
        expect(@ac).to receive(:set_sis_stickiness).once
        @ac.save!
      end

      it "doesn't fire processing_as_sis with default args" do
        expect(@ac).not_to receive(:set_sis_stickiness)
        Course.process_as_sis do
          @ac.save!
        end
      end

      it "doesn't fire processing_as_sis with sis_stickiness" do
        expect(@ac).not_to receive(:set_sis_stickiness)
        Course.process_as_sis override_sis_stickiness: true do
          @ac.save!
        end
      end

      it "fires processing_as_sis and clearing sis_stickiness" do
        expect(@ac).to receive(:set_sis_stickiness).once
        Course.process_as_sis clear_sis_stickiness: true do
          @ac.save!
        end
      end

      it "fires processing_as_sis and adding sis_stickiness" do
        expect(@ac).to receive(:set_sis_stickiness).once
        Course.process_as_sis add_sis_stickiness: true do
          @ac.save!
        end
      end
    end
  end
end
