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

describe WikiPagesController do
  before do
    course_with_teacher_logged_in(active_all: true)
    @wiki = @course.wiki
  end

  describe "new page" do
    render_views

    context "when 'block_content_editor' feature is enabled" do
      before do
        @course.account.enable_feature!(:block_content_editor)
        @course.enable_feature!(:block_content_editor_eap)
      end

      it "renders new page" do
        get :new, params: { course_id: @course.id }
        expect(response).to have_http_status(:ok)
      end

      it "sets rce_js_env" do
        get :new, params: { course_id: @course.id }
        expect(assigns[:js_env]).to have_key :RICH_CONTENT_APP_HOST
      end
    end

    context "when 'block_content_editor' feature is disabled" do
      before do
        @course.account.enable_feature!(:block_content_editor)
        @course.disable_feature!(:block_content_editor_eap)
      end

      it "renders error page" do
        get :new, params: { course_id: @course.id }
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "GET 'front_page'" do
    it "redirects" do
      get "front_page", params: { course_id: @course.id }
      expect(response).to be_redirect
      expect(response.location).to match(%r{/courses/#{@course.id}/pages})
    end

    it "sets up js_env for view_all_pages link" do
      front_page = @course.wiki_pages.create!(title: "ponies4ever")
      @wiki.set_front_page_url!(front_page.url)
      get "front_page", params: { course_id: @course.id }
      expect(response).to be_successful
      expect(assigns[:js_env][:DISPLAY_SHOW_ALL_LINK]).to be(true)
    end

    context "assign to differentiation tags" do
      before do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: true }
          a.save!
        end
      end

      it "adds differentiation tags information if account setting is on" do
        get "index", params: { course_id: @course.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be true
        expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be true
      end

      it "does not add differentiation tags information if user cannot manage tags" do
        course_with_student(active_all: true)
        user_session(@student)
        get "index", params: { course_id: @course.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be_nil
        expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be_nil
      end
    end
  end

  context "unauthenticated user in public course" do
    before do
      @course.update!(is_public: true)
      @page = @course.wiki_pages.create!(title: "a-page", body: "hello")
      remove_user_session
    end

    %w[index front_page show show_redirect].each do |action|
      it "requires sign-in for #{action} even if a legacy course is public" do
        @course.wiki.set_front_page_url!(@page.url)
        get action, params: { course_id: @course.id, id: @page.url }
        expect(response).to be_redirect
        expect(response.location).to include("/login")
      end
    end
  end

  context "with page" do
    before do
      @page = @course.wiki_pages.create!(title: "ponies5ever", body: "")
    end

    shared_examples_for("pages enforcing differentiation") do
      before do
        student_in_course(active_all: true)
        @page.update!(editing_roles: "teachers,students")
        user_session(@student)
      end

      context "regular pages" do
        it "allows access by default" do
          expect(response).to have_http_status :ok
        end

        it "does not allow access if page has only_visible_to_overrides=true" do
          @page.update!(only_visible_to_overrides: true)
          expect(response).to be_redirect
          expect(response.location).to eq course_wiki_pages_url(@course)
        end

        it "allows access if only_visible_to_overrides=true but the user has an override" do
          override = @page.assignment_overrides.create!
          override.assignment_override_students.create!(user: @student)
          expect(response).to have_http_status :ok
        end

        it "does not allow access if page has only_visible_to_overrides=false but user does not have module override" do
          @page.update!(only_visible_to_overrides: false)
          module1 = @course.context_modules.create!(name: "module1")
          module1.add_item(id: @page.id, type: "wiki_page")
          module1.assignment_overrides.create!(set_type: "ADHOC")

          expect(response).to be_redirect
          expect(response.location).to eq course_wiki_pages_url(@course)
        end

        it "allows access if page has only_visible_to_overrides=false and user does have module override" do
          @page.update!(only_visible_to_overrides: false)
          module1 = @course.context_modules.create!(name: "module1")
          module1.add_item(id: @page.id, type: "wiki_page")

          adhoc_override = module1.assignment_overrides.create!(set_type: "ADHOC")
          adhoc_override.assignment_override_students.create!(user: @student)

          expect(response).to have_http_status :ok
        end
      end
    end

    describe "GET 'show_redirect'" do
      it "redirects" do
        get "show_redirect", params: { course_id: @course.id, id: @page.url }
        expect(response).to be_redirect
        expect(response.location).to match(%r{/courses/#{@course.id}/pages/#{@page.url}})
      end
    end

    describe "GET 'show'" do
      render_views

      it "renders the page and module navigation" do
        get "show", params: { course_id: @course.id, id: @page.url }
        expect(response).to be_successful
        expect(response.body).to include('id="wiki_page_show"', 'id="module_navigation_target"')
      end

      context "differentiation" do
        let(:response) do
          get "show", params: { course_id: @course.id, id: @page.url }
        end

        it_behaves_like "pages enforcing differentiation"
      end

      context "permanent_page_links enabled" do
        before :once do
          Account.site_admin.enable_feature!(:permanent_page_links)
        end

        before do
          @page.wiki_page_lookups.create!(slug: "an-old-url")
          allow(InstStatsd::Statsd).to receive(:distributed_increment)
        end

        it "redirects to current page url" do
          get "show", params: { course_id: @course.id, id: "an-old-url" }
          expect(response).to redirect_to(course_wiki_page_url(@course, "ponies5ever"))
        end

        it "emits wikipage.show.page_url_resolved to statsd when finding a page from a stale URL" do
          get "show", params: { course_id: @course.id, id: "an-old-url" }
          expect(InstStatsd::Statsd).to have_received(:distributed_increment).once.with("wikipage.show.page_url_resolved")
        end

        it "does not emit wikipage.show.page_url_resolved to statsd when using the current page URL" do
          get "show", params: { course_id: @course.id, id: @page.url }
          expect(InstStatsd::Statsd).not_to have_received(:distributed_increment).with("wikipage.show.page_url_resolved")
        end
      end
    end

    describe "GET 'edit'" do
      it "renders" do
        get "edit", params: { course_id: @course.id, id: @page.url }
        expect(response).to be_successful
      end

      context "differentiation" do
        let(:response) do
          get "edit", params: { course_id: @course.id, id: @page.url }
        end

        it_behaves_like "pages enforcing differentiation"
      end

      context "assign to differentiation tags" do
        before do
          @course.account.tap do |a|
            a.settings[:allow_assign_to_differentiation_tags] = { value: true }
            a.save!
          end
        end

        it "differentiation tags information is true if account setting is on and user can manage tags" do
          course_quiz
          user_session(@teacher)
          get "edit", params: { course_id: @course.id, id: @page.url }
          expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be true
          expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be true
        end
      end
    end

    describe "GET 'revisions'" do
      it "renders" do
        get "revisions", params: { course_id: @course.id, wiki_page_id: @page.url }
        expect(response).to be_successful
      end

      context "differentiation" do
        let(:response) do
          get "revisions", params: { course_id: @course.id, wiki_page_id: @page.url }
        end

        it_behaves_like "pages enforcing differentiation"
      end
    end

    context "when K5 mode is enabled and user is a student" do
      before do
        course_with_student(active_all: true)
        @course.account.enable_as_k5_account!
        @page = @course.wiki_pages.create!(title: "a page", body: "")
        user_session(@user)
      end

      it "hides the view_all_pages link" do
        get "show", params: { course_id: @course.id, id: @page.url }
        expect(response).to be_successful
        expect(controller.js_env[:DISPLAY_SHOW_ALL_LINK]).to be_falsey
      end
    end
  end

  describe "metrics" do
    before do
      allow(InstStatsd::Statsd).to receive(:distributed_increment).and_call_original
    end

    context "show" do
      context "with edit rights" do
        it "increments the count metric for a nonexistent page" do
          course_with_teacher_logged_in(active_all: true)
          bad_page_url = "something-that-doesnt-really-exist"
          get "show", params: { course_id: @course.id, id: bad_page_url }
          expect(InstStatsd::Statsd).to have_received(:distributed_increment).with("wikipage.show.page_does_not_exist.with_edit_rights")
        end

        it "does not increment the count metric when page is deleted" do
          course_with_teacher_logged_in(active_all: true)
          @page = @course.wiki_pages.create!(title: "delete me")
          @page.update(workflow_state: "deleted")
          get "show", params: { course_id: @course.id, id: @page.url }
          expect(InstStatsd::Statsd).not_to have_received(:distributed_increment).with("wikipage.show.page_does_not_exist.with_edit_rights")
        end
      end

      context "without edit rights" do
        it "increments the count metric for a nonexistent page" do
          course_with_student_logged_in(active_all: true)
          bad_page_url = "something-else-that-doesnt-really-exist"
          get "show", params: { course_id: @course.id, id: bad_page_url }
          expect(InstStatsd::Statsd).to have_received(:distributed_increment).with("wikipage.show.page_does_not_exist.without_edit_rights")
        end

        it "does not increment the count metric when page is deleted" do
          course_with_student_logged_in(active_all: true)
          @page = @course.wiki_pages.create!(title: "delete me too")
          @page.update(workflow_state: "deleted")
          get "show", params: { course_id: @course.id, id: @page.url }
          expect(InstStatsd::Statsd).not_to have_received(:distributed_increment).with("wikipage.show.page_does_not_exist.without_edit_rights")
        end
      end
    end
  end

end
