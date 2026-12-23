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

describe StreamItemsHelper do
  before :once do
    Notification.create!(name: "Assignment Created", category: "TestImmediately")
    course_with_teacher(active_all: true)

    @context = @course
    @assignment = assignment_model(course: @course)
  end

  context "categorize_stream_items" do
    it "categorizes different types correctly" do
      @items = @teacher.recent_stream_items
      expect(@items.size).to eq 1
      @categorized = helper.categorize_stream_items(@items, @teacher)
      expect(@categorized["Assignment"].size).to eq 1
    end

    it "normalizes output into common fields" do
      @items = @teacher.recent_stream_items
      expect(@items.size).to eq 1
      @categorized = helper.categorize_stream_items(@items, @teacher)
      @categorized.values.flatten.each do |presenter|
        item = @items.detect { |si| si.id == presenter.stream_item_id }
        expect(item).not_to be_nil
        expect(presenter.updated_at).not_to be_nil
        expect(presenter.path).not_to be_nil
        expect(presenter.context).not_to be_nil
        expect(presenter.summary).not_to be_nil
      end
    end

    context "across shards" do
      specs_require_sharding

      it "stream item ids should always be relative to the user's shard" do
        course_with_teacher(active_all: 1)
        @user2 = @shard1.activate { user_model }
        @course.enroll_student(@user2).accept!
        @course.assignments.create!(title: "title")

        items = @user2.recent_stream_items
        categorized = helper.categorize_stream_items(items, @user2)
        categorized1 = @shard1.activate { helper.categorize_stream_items(items, @user2) }
        categorized2 = @shard2.activate { helper.categorize_stream_items(items, @user2) }
        si_id = @shard1.activate { items[0].id }
        expect(categorized["Assignment"][0].stream_item_id).to eq si_id
        expect(categorized1["Assignment"][0].stream_item_id).to eq si_id
        expect(categorized2["Assignment"][0].stream_item_id).to eq si_id
      end

      it "links to stream item assets should be relative to the active shard" do
        @shard1.activate { course_with_teacher(account: Account.create, active_all: 1) }
        @shard2.activate { course_with_teacher(account: Account.create, active_all: 1, user: @teacher) }
        assignment = @course.assignments.create!(title: "title")

        items = @teacher.recent_stream_items
        categorized = helper.categorize_stream_items(items, @teacher)
        categorized1 = @shard1.activate { helper.categorize_stream_items(items, @teacher) }
        categorized2 = @shard2.activate { helper.categorize_stream_items(items, @teacher) }
        expect(categorized["Assignment"][0].path).to eq "/courses/#{Shard.short_id_for(@course.global_id)}/assignments/#{Shard.short_id_for(assignment.global_id)}"
        expect(categorized1["Assignment"][0].path).to eq "/courses/#{Shard.short_id_for(@course.global_id)}/assignments/#{Shard.short_id_for(assignment.global_id)}"
        expect(categorized2["Assignment"][0].path).to eq "/courses/#{@course.local_id}/assignments/#{assignment.local_id}"
      end

      it "links to stream item contexts should be relative to the active shard" do
        @shard1.activate { course_with_teacher(account: Account.create, active_all: 1) }
        @shard2.activate { course_with_teacher(account: Account.create, active_all: 1, user: @teacher) }
        @course.assignments.create!(title: "title")

        items = @teacher.recent_stream_items
        categorized = helper.categorize_stream_items(items, @teacher)
        categorized1 = @shard1.activate { helper.categorize_stream_items(items, @teacher) }
        categorized2 = @shard2.activate { helper.categorize_stream_items(items, @teacher) }
        expect(categorized["Assignment"][0].context.linked_to).to eq "/courses/#{Shard.short_id_for(@course.global_id)}/assignments"
        expect(categorized1["Assignment"][0].context.linked_to).to eq "/courses/#{Shard.short_id_for(@course.global_id)}/assignments"
        expect(categorized2["Assignment"][0].context.linked_to).to eq "/courses/#{@course.local_id}/assignments"
      end
    end
  end

  context "extract_path" do
    it "links to correct place" do
      @items = @teacher.recent_stream_items
      expect(@items.size).to eq 1
      @categorized = helper.categorize_stream_items(@items, @teacher)
      expect(@categorized["Assignment"].first.path).to match("/courses/#{@course.id}/assignments/#{@assignment.id}")
    end
  end

  context "extract_context" do
    it "finds the correct context" do
      @items = @teacher.recent_stream_items
      expect(@items.size).to eq 1
      @categorized = helper.categorize_stream_items(@items, @teacher)
      expect(@categorized["Assignment"].first.context.id).to eq @course.id
    end
  end

  context "extract_summary" do
    it "finds the right content" do
      @items = @teacher.recent_stream_items
      expect(@items.size).to eq 1
      @categorized = helper.categorize_stream_items(@items, @teacher)
      expect(@categorized["Assignment"].first.summary).to match(/Assignment Created/)
    end
  end
end
