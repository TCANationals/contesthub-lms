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
#

describe ContextModulesHelper do
  include ContextModulesHelper

  let_once(:t_course) { course_factory(active_all: true) }
  let_once(:t_module) { t_course.context_modules.create! name: "test module" }

  describe "module_item_unpublishable?" do
    it "returns true for a nil item" do
      expect(module_item_unpublishable?(nil)).to be_truthy
    end

    it "returns true for an itemless item like a subheader" do
      item = t_module.add_item(type: "context_module_sub_header")
      expect(module_item_unpublishable?(item)).to be_truthy
    end

    it "returns true for an item that doesn't respond to can_unpublish?" do
      tag = t_module.content_tags.build
      tag.tag_type = "context_module"
      tag.content = Thumbnail.new
      expect(module_item_unpublishable?(tag)).to be_truthy
    end

    it "returns the content's can_unpublish?" do
      assignment = t_course.assignments.create!(title: "Upload", submission_types: "online_text_entry")
      student_in_course(course: t_course)
      item = t_module.add_item(type: "assignment", id: assignment.id)
      expect(module_item_unpublishable?(item)).to be_truthy
      item.reload
      assignment.submit_homework(@student, body: "Answer")
      expect(module_item_unpublishable?(item)).to be_falsey
    end
  end

  describe "module_item_publishable?" do
    it "returns true for an itemless item like a subheader" do
      item = t_module.add_item(type: "context_module_sub_header")
      expect(module_item_publishable?(item)).to be_truthy
    end

    it "returns true for an item that doesn't respond to can_publish?" do
      tag = t_module.content_tags.build
      tag.tag_type = "context_module"
      tag.content = Thumbnail.new
      expect(module_item_publishable?(tag)).to be_truthy
    end

    it "returns the content's can_publish?" do
      assignment = t_course.assignments.create(workflow_state: "unpublished")
      student_in_course(course: t_course)
      item = t_module.add_item(type: "assignment", id: assignment.id)
      expect(assignment.can_publish?).to be_truthy
      expect(module_item_publishable?(item)).to be_truthy
      assignment.publish!
      item.content.reload
      item.reload
      expect(assignment.can_publish?).to be_truthy
      expect(module_item_publishable?(item)).to be_truthy
      assignment.workflow_state = "deleted"
      assignment.save!
      item.content.reload
      item.reload
      expect(assignment.can_publish?).to be_falsey
      expect(module_item_publishable?(item)).to be_falsey
    end
  end

  describe "module_item_translated_content_type" do
    it 'returns "" for nil item' do
      expect(module_item_translated_content_type(nil)).to eq ""
    end

    it "returns a string for a recognized content type" do
      item = t_module.add_item(type: "context_module_sub_header")
      expect(module_item_translated_content_type(item)).to eq "Context Module Sub Header"
    end

    it "returns unknown if the content_type is not recognized" do
      item = t_module.add_item(type: "context_module_sub_header")
      ContentTag.where(id: item).update_all(content_type: "Blah")
      expect(module_item_translated_content_type(item.reload)).to eq "Unknown Content Type"
    end
  end

  describe "process_module_data" do
    let_once(:assg) { t_course.assignments.create }
    let_once(:item) { t_module.add_item(type: "assignment", id: assg.id) }

    before do
      @context = t_course
    end


    describe "process_module_items_data" do
      it "works with module items input" do
        module_data = process_module_items_data([item], t_module, @student, @session, student: true)

        expect(module_data[:items].length).to eq(1)
        expect(module_data[:items].first).to eq(item)
      end
    end

  end


  describe "module_performance_improvement_is_enabled?" do
    subject { module_performance_improvement_is_enabled?(context, current_user) }

    context "when provided context and user are falsey" do
      let(:context) { nil }
      let(:current_user) { nil }

      it { is_expected.to be_falsey }
    end

    context "when provided context is falsey" do
      let(:context) { nil }
      let(:current_user) { double }

      it { is_expected.to be_falsey }
    end

    context "when provided current_user is falsey" do
      let(:context) { double }
      let(:current_user) { nil }

      it { is_expected.to be_falsey }
    end

    context "when provided context and user exist" do
      let(:current_user) { instance_double(User) }
      let(:visible_items) { instance_double(ActiveRecord::Relation, count: items_count) }
      let(:items_count) { 100 }
      let(:context) do
        course = course_model
        allow(course).to receive(:module_items_visible_to).with(current_user).and_return(visible_items)
        course
      end

      context "when modules_perf FF is on" do
        before { allow(context.account).to receive(:feature_enabled?).with(:modules_perf).and_return(true) }

        it "should call the module_items_visible_to" do
          expect(context).to receive(:module_items_visible_to).with(current_user)

          subject
        end

        it "should call the Settings.get with correct key and default value" do
          expect(Setting).to receive(:get).with("module_perf_threshold", 100)

          subject
        end

        context "when there is more than 100 modules" do
          let(:items_count) { 101 }

          it { is_expected.to be_truthy }
        end

        context "when there is less than 100 modules" do
          let(:items_count) { 99 }

          it { is_expected.to be_falsey }
        end

        context "when there are 100 modules" do
          let(:items_count) { 100 }

          it { is_expected.to be_falsey }
        end
      end

      context "when modules_perf FF is off" do
        before { allow(context.account).to receive(:feature_enabled?).with(:modules_perf).and_return(false) }

        it { is_expected.to be_falsey }

        it "should not call the module_items_visible_to" do
          expect(context).not_to receive(:module_items_visible_to).with(current_user)

          subject
        end
      end
    end
  end

  describe "cache_if_no_module_perf_enabled" do
    let(:context) { instance_double(Course, account: instance_double(Account)) }
    let(:user) { instance_double(User) }
    let(:cache_key) { "test_cache_key" }

    before do
      allow(context.account).to receive(:feature_enabled?).with(:modules_perf).and_return(false)
    end

    it "yields when module performance improvement is enabled" do
      allow(helper).to receive(:module_performance_improvement_is_enabled?).with(context, user).and_return(true)

      expect(helper).not_to receive(:cache).with(cache_key, {}).and_yield
      expect { |b| helper.cache_if_no_module_perf_enabled(cache_key, context, user, &b) }.to yield_control
    end

    it "caches when module performance improvement is not enabled" do
      allow(helper).to receive(:module_performance_improvement_is_enabled?).with(context, user).and_return(false)

      expect(helper).to receive(:cache).with(cache_key, {}).and_yield
      expect { |b| helper.cache_if_no_module_perf_enabled(cache_key, context, user, &b) }.to yield_control
    end
  end

  describe "cache_if_module" do
    subject { helper.cache_if_module(nil, true, true, true, true, true, true, user, context, &proc {}) }

    let(:context_module) { instance_double(ContextModule, cache_key: "context_module_key", id: 1) }
    let(:user) { instance_double(User, learning_object_visibilities: %w[assignment1 assignment2]) }
    let(:context) { instance_double(Course) }

    context "when context_module is present and module performance improvement is not enabled" do
      before do
        allow(helper).to receive(:module_performance_improvement_is_enabled?).with(context, user).and_return(false)
      end

      it "caches the result with the correct cache key" do
        expect(helper).to receive(:cache).with(a_string_including(context_module.cache_key), {}).and_yield
        expect { |b| helper.cache_if_module(context_module, true, true, true, true, true, true, user, context, &b) }.to yield_control
      end
    end

    context "when context_module is present and module performance improvement is enabled" do
      before do
        allow(helper).to receive(:module_performance_improvement_is_enabled?).with(context, user).and_return(true)
      end

      it "does not cache and directly yields" do
        expect(helper).not_to receive(:cache)
        expect { |b| helper.cache_if_module(context_module, true, true, true, true, true, true, user, context, &b) }.to yield_control
      end
    end

    context "when context_module is not present" do
      it "does not cache and directly yields" do
        expect(helper).not_to receive(:cache)
        expect { |b| helper.cache_if_module(nil, true, true, true, true, true, true, user, context, &b) }.to yield_control
      end
    end
  end
end
