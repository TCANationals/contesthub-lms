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

RSpec.describe ApplicationController do
  context "group 1" do
    before do
      @controller.instance_variable_set(:@domain_root_account, Account.default)
    end

    describe "#user_content" do
      before do
        course_with_teacher(active_all: true)
        controller.instance_variable_set(:@context, @course)
      end

      context "with disable_file_verifiers_in_public_syllabus ff" do
        it "adds location tag to attachment urls" do
          @course.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)
          attachment = @course.attachments.create!(uploaded_data: stub_png_data("my-pic.png"))
          @course.saving_user = @teacher
          @course.syllabus_body = "<img src='/courses/#{@course.id}/files/#{attachment.id}'/>"
          @course.save!
          expect(controller.send(:user_content, @course.syllabus_body, location: "course_syllabus_#{@course.id}")).to include("location=course_syllabus_#{@course.id}")
        end
      end

      context "with file_association_access ff" do
        it "adds location tag to attachment urls" do
          @course.root_account.enable_feature!(:file_association_access)
          attachment = @course.attachments.create!(uploaded_data: stub_png_data("my-pic.png"))
          page = @course.wiki_pages.create!(title: "Image", body: "<img src='/courses/#{@course.id}/files/#{attachment.id}' />", updating_user: @teacher)
          expect(controller.send(:user_content, page.body, location: page.asset_string.to_s)).to include("location=#{page.asset_string}")
        end
      end

      context "sharding" do
        specs_require_sharding

        it "does not replace absolute URLs from another host with relative links" do
          course1 = course_factory(active_all: true)
          course1.root_account.account_domains.new(host: "host1.example.com").save!(validate: false)
          att1 = attachment_model(id: 5, context: @course)
          teacher1 = @teacher
          @shard1.activate do
            course_factory(account: Account.create!)
            @course.root_account.account_domains.new(host: "host2.example.com").save!(validate: false)
            aq = assessment_question_model(bank: assessment_question_bank_model)
            attachment_model(id: 5, context: aq)
            @syllabus_body = "<img src=\"https://host2.example.com/assessment_questions/#{aq.id}/files/#{@attachment.id}/preview?verifier=#{@attachment.uuid}\"/>"
            @expected = "<img src=\"https://host2.example.com/assessment_questions/#{aq.id}/files/#{@attachment.id}/preview?verifier=#{@attachment.uuid}\" loading=\"lazy\">"
          end

          user_content = controller.send(:user_content, @syllabus_body, context: course1, user: teacher1)
          expect(user_content).to eq @expected
          expect(user_content).not_to include att1.uuid
        end
      end

      context "when disable_file_verifiers_in_public_syllabus is enabled but file_association_access is not" do
        it "keeps location tags in the HTML" do
          @course.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)
          content_with_location = "<p><a href='/files/123?location=course_syllabus_1'>File</a></p>"
          result = controller.send(:user_content, content_with_location, context: @course, location: "course_syllabus_#{@course.id}")
          expect(result).to include("location=course_syllabus_")
        end
      end
    end

    describe "js_env" do
      before do
        allow(controller).to receive(:api_request?).and_return(false)
      end

      it "sets items" do
        expect(HostUrl).to receive(:file_host).with(Account.default, "test.host").and_return("files.example.com")
        controller.js_env({ FOO: "bar" })
        expect(controller.js_env[:FOO]).to eq "bar"
        expect(controller.js_env[:files_domain]).to eq "files.example.com"
      end

      it "auto-sets timezone and locales" do
        I18n.with_locale(:fr) do
          Time.use_zone("Alaska") do
            expect(@controller.js_env[:LOCALES]).to eq ["fr", "en"] # 'en' is always the last fallback
            expect(@controller.js_env[:BIGEASY_LOCALE]).to eq "fr_FR"
            expect(@controller.js_env[:MOMENT_LOCALE]).to eq "fr"
            expect(@controller.js_env[:TIMEZONE]).to eq "America/Juneau"
          end
        end
      end

      context "user_cache_key" do
        it "sets user_cache_key when user is present" do
          user_factory
          @controller.instance_variable_set(:@current_user, @user)
          allow(@user).to receive(:uuid).and_return("test-uuid")
          expected_hmac = CanvasSecurity.hmac_sha512("test-uuid")
          expect(controller.js_env[:user_cache_key]).to eq(expected_hmac)
        end

        it "does not set user_cache_key when no user is present" do
          controller.instance_variable_set(:@current_user, nil)
          expect(controller.js_env[:user_cache_key]).to be_nil
        end
      end

      describe "user flags" do
        before do
          user_factory
          controller.instance_variable_set(:@domain_root_account, Account.default)
          controller.instance_variable_set(:@current_user, @user)
          allow(controller).to receive(:user_display_json).and_return({})
        end

        context "eventAlertTimeout" do
          it "is not set if the feature flag is off" do
            expect(controller.js_env[:flashAlertTimeout]).to be_nil
          end

          it "is 86400000 (1 day in milliseconds) if the feature flag is on" do
            @user.enable_feature!(:disable_alert_timeouts)
            expect(controller.js_env[:flashAlertTimeout]).to eq(1.day.in_milliseconds)
          end
        end

        context "current_user_is_student" do
          before do
            course_with_user("TeacherEnrollment", user: @user, active_all: true)
            @course_with_user_as_teacher = @course

            course_with_user("StudentEnrollment", user: @user, active_all: true)
            @course_with_user_as_student = @course

            allow(controller).to receive("api_v1_course_ping_url").and_return({})
          end

          it "for the course where user is enrolled as teacher" do
            controller.instance_variable_set(:@context, @course_with_user_as_teacher)
            expect(controller.js_env[:current_user_is_student]).to be_falsey
          end

          it "for the course where user is enrolled as student" do
            controller.instance_variable_set(:@context, @course_with_user_as_student)
            expect(controller.js_env[:current_user_is_student]).to be_truthy
          end
        end

        context "current_user_is_admin" do
          before do
            @sub_account = Account.create(name: "sub account from default account", parent_account: Account.default)
            @teacher_sub_account_admin = user_with_pseudonym(username: "nobody@example.com")
            @root_account_course = Course.create!(name: "course in root account", account: Account.default)
            @root_account_course.enroll_user(@teacher_sub_account_admin, "TeacherEnrollment", enrollment_state: "active")
            @sub_account_course = Course.create!(name: "course in sub account", account: @sub_account)
            @sub_account.account_users.create!(user: @teacher_sub_account_admin)
            @admin = user_with_pseudonym(username: "nobody2@example.com")
            Account.default.account_users.create!(user: @admin)
            allow(controller).to receive("api_v1_course_ping_url").and_return({})
          end

          it "is set to false when the user is an account admin of a different account that is not the parent account of the course" do
            controller.instance_variable_set(:@current_user, @teacher_sub_account_admin)
            controller.instance_variable_set(:@context, @root_account_course)
            expect(controller.js_env[:current_user_is_admin]).to be_falsey
          end

          it "is set to true when the user is an account admin of the account that is the parent account of the course" do
            controller.instance_variable_set(:@current_user, @teacher_sub_account_admin)
            controller.instance_variable_set(:@context, @sub_account_course)
            expect(controller.js_env[:current_user_is_admin]).to be_truthy
          end

          it "is set to true when the user is an account admin of the root account" do
            controller.instance_variable_set(:@current_user, @admin)
            controller.instance_variable_set(:@context, @root_account_course)
            expect(controller.js_env[:current_user_is_admin]).to be_truthy
          end
        end
      end

      describe "ENV.DIRECT_SHARE_ENABLED" do
        before do
          allow(controller).to receive(:user_display_json)
          allow(controller).to receive("api_v1_course_ping_url").and_return({})
          controller.instance_variable_set(:@domain_root_account, Account.default)
        end

        it "sets the env var to true when the user can use it" do
          course_with_teacher(active_all: true)
          controller.instance_variable_set(:@current_user, @teacher)
          controller.instance_variable_set(:@context, @course)
          expect(controller.js_env[:DIRECT_SHARE_ENABLED]).to be_truthy
        end

        it "sets the env var to false when the user can't use it" do
          course_with_student(active_all: true)
          controller.instance_variable_set(:@current_user, @student)
          controller.instance_variable_set(:@context, @course)
          expect(controller.js_env[:DIRECT_SHARE_ENABLED]).to be_falsey
        end

        it "sets the env var to false when the context is a group" do
          course_with_teacher(active_all: true)
          controller.instance_variable_set(:@current_user, @teacher)
          controller.instance_variable_set(:@context, group_model)
          expect(controller.js_env[:DIRECT_SHARE_ENABLED]).to be_falsey
        end

        describe "with manage_course_content_add permission disabled" do
          before do
            course_with_teacher(active_all: true, user: @teacher)
            RoleOverride.create!(context: @course.account, permission: "manage_course_content_add", role: teacher_role, enabled: false)
          end

          it "sets the env var to false if the course is active" do
            controller.instance_variable_set(:@current_user, @teacher)
            controller.instance_variable_set(:@context, @course)
            expect(controller.js_env[:DIRECT_SHARE_ENABLED]).to be_falsey
          end

          describe "when the course is concluded" do
            before do
              @course.complete!
            end

            it "sets the env var to true when the user can use it" do
              controller.instance_variable_set(:@current_user, @teacher)
              controller.instance_variable_set(:@context, @course)
              expect(controller.js_env[:DIRECT_SHARE_ENABLED]).to be_truthy
            end

            it "sets the env var to false when the user can't use it" do
              controller.instance_variable_set(:@current_user, @student)
              controller.instance_variable_set(:@context, @course)
              expect(controller.js_env[:DIRECT_SHARE_ENABLED]).to be_falsey
            end
          end
        end
      end

      it "sets the contextual timezone from the context" do
        Time.use_zone("Mountain Time (US & Canada)") do
          controller.instance_variable_set(:@context, instance_double(Course, time_zone: Time.zone, asset_string: "", class_name: nil, grants_any_right?: false))
          controller.js_env({})
          expect(controller.js_env[:CONTEXT_TIMEZONE]).to eq "America/Denver"
        end
      end

      context "session_timezone url param is given" do
        let(:context_double) { instance_double(Course, asset_string: "", class_name: nil, grants_any_right?: false) }

        before do
          allow(controller).to receive(:params).and_return({ session_timezone: "America/New_York" })
          controller.instance_variable_set(:@context, context_double)
        end

        it "sets the timezone from the url" do
          Time.use_zone("Mountain Time (US & Canada)") do
            allow(context_double).to receive(:time_zone).and_return(Time.zone)
            controller.js_env({})
            expect(controller.js_env[:TIMEZONE]).to eq "America/New_York"
          end
        end

        it "sets the contextual timezone from the url" do
          Time.use_zone("Mountain Time (US & Canada)") do
            allow(context_double).to receive(:time_zone).and_return(Time.zone)
            controller.js_env({})
            expect(controller.js_env[:CONTEXT_TIMEZONE]).to eq "America/New_York"
          end
        end

        context "session_timezone is not valid" do
          before do
            allow(controller).to receive(:params).and_return({ session_timezone: "ChawnZone" })
          end

          it "sets the contextual timezone from the context" do
            Time.use_zone("Mountain Time (US & Canada)") do
              allow(context_double).to receive(:time_zone).and_return(Time.zone)
              controller.js_env({})
              expect(controller.js_env[:CONTEXT_TIMEZONE]).to eq "America/Denver"
            end
          end

          it "sets the timezone from the context" do
            Time.use_zone("Mountain Time (US & Canada)") do
              allow(context_double).to receive(:time_zone).and_return(Time.zone)
              controller.js_env({})
              expect(controller.js_env[:TIMEZONE]).to eq "America/Denver"
            end
          end
        end
      end

      it "allows multiple items" do
        controller.js_env({ A: "a", B: "b" })
        expect(controller.js_env[:A]).to eq "a"
        expect(controller.js_env[:B]).to eq "b"
      end

      it "does not allow overwriting a key" do
        controller.js_env({ REAL_SLIM_SHADY: "please stand up" })
        expect { controller.js_env({ REAL_SLIM_SHADY: "poser" }) }.to raise_error("js_env key REAL_SLIM_SHADY is already taken")
      end

      it "overwrites a key if told explicitly to do so" do
        controller.js_env({ REAL_SLIM_SHADY: "please stand up" })
        controller.js_env({ REAL_SLIM_SHADY: "poser" }, overwrite: true)
        expect(controller.js_env[:REAL_SLIM_SHADY]).to eq "poser"
      end

      it "gets appropriate settings from the root account" do
        root_account = instance_double(Account,
                                       global_id: 1,
                                       id: 1,
                                       feature_enabled?: false,
                                       feature_allowed?: false,
                                       service_enabled?: false,
                                       open_registration?: true,
                                       can_add_pronouns?: true,
                                       show_sections_in_course_tray?: true,
                                       settings: {},
                                       cache_key: "key",
                                       uuid: "bleh",
                                       suppress_assignments?: false,
                                       lookup_feature_flag: nil)
        context = instance_double(Course, a11y_checker_enabled?: true)
        allow(context).to receive(:grants_any_right?).and_return(false)
        allow(root_account).to receive(:kill_joy?).and_return(false)
        allow(HostUrl).to receive_messages(file_host: "files.example.com")
        controller.instance_variable_set(:@domain_root_account, root_account)
        controller.instance_variable_set(:@context, context)
        expect(controller.js_env[:SETTINGS][:open_registration]).to be_truthy
        expect(controller.js_env[:SETTINGS][:can_add_pronouns]).to be_truthy
        expect(controller.js_env[:SETTINGS][:show_sections_in_course_tray]).to be_truthy
        expect(controller.js_env[:SETTINGS][:enable_content_a11y_checker]).to be_truthy
        expect(controller.js_env[:KILL_JOY]).to be_falsey
      end

      it "disables fun when set" do
        root_account = instance_double(Account,
                                       global_id: 1,
                                       id: 1,
                                       feature_enabled?: false,
                                       feature_allowed?: false,
                                       service_enabled?: false,
                                       open_registration?: true,
                                       can_add_pronouns?: true,
                                       show_sections_in_course_tray?: true,
                                       settings: {},
                                       cache_key: "key",
                                       uuid: "blah",
                                       suppress_assignments?: false,
                                       lookup_feature_flag: nil)
        allow(root_account).to receive(:kill_joy?).and_return(true)
        allow(HostUrl).to receive_messages(file_host: "files.example.com")
        controller.instance_variable_set(:@domain_root_account, root_account)
        expect(controller.js_env[:KILL_JOY]).to be_truthy
      end

      context "feature/release flags" do
        context "canvas_k6_theme" do
          before do
            controller.instance_variable_set(:@context, @course)
          end

          it "populates js_env with elementary theme setting" do
            expect(controller.js_env[:FEATURES]).to include(:canvas_k6_theme)
          end
        end
      end

      context "sharding" do
        specs_require_sharding

        it "sets the global id for the domain_root_account" do
          controller.instance_variable_set(:@domain_root_account, Account.default)
          expect(controller.js_env[:DOMAIN_ROOT_ACCOUNT_ID]).to eq Account.default.global_id
        end
      end

      it "matches against weird http_accept headers" do
        # sometimes we get browser requests for an endpoint that just pass */* as
        # the accept header. I don't think we can simulate this in a test, so
        # this test just verifies the condition in js_env works across updates
        expect(Mime::Type.new("*/*") == "*/*").to be_truthy
      end

      context "disable_keyboard_shortcuts" do
        it "is false by default" do
          expect(@controller.js_env[:disable_keyboard_shortcuts]).to be_falsey
        end

        it "is true if user disables keyboard shortcuts" do
          user = user_model
          user.enable_feature!(:disable_keyboard_shortcuts)
          expect(user.prefers_no_keyboard_shortcuts?).to be_truthy
        end
      end

      context "comment_library_suggestions_enabled" do
        before do
          user_factory
          controller.instance_variable_set(:@domain_root_account, Account.default)
          controller.instance_variable_set(:@current_user, @user)
          allow(controller).to receive(:user_display_json).and_return({})
        end

        it "is false by default" do
          expect(@controller.js_env[:comment_library_suggestions_enabled]).to be false
        end

        it "is true if user enables suggestions" do
          @user.preferences[:comment_library_suggestions_enabled] = true
          @user.save!
          expect(@controller.js_env[:comment_library_suggestions_enabled]).to be true
        end
      end

      context "canvas for elementary" do
        let(:course) { create_course }

        before do
          controller.instance_variable_set(:@context, course)
          allow(controller).to receive("api_v1_course_ping_url").and_return({})
        end

        describe "K5_HOMEROOM_COURSE" do
          describe "with canvas_for_elementary account setting on" do
            it "is true if the course is a homeroom course and in a K-5 account" do
              course.account.settings[:enable_as_k5_account] = { value: true }
              course.homeroom_course = true
              expect(@controller.js_env[:K5_HOMEROOM_COURSE]).to be_truthy
            end

            it "is false if the course is a homeroom course and not in a K-5 account" do
              course.homeroom_course = true
              expect(@controller.js_env[:K5_HOMEROOM_COURSE]).to be_falsy
            end

            it "is false if the course is not a homeroom course and in a K-5 account" do
              course.account.settings[:enable_as_k5_account] = { value: true }
              expect(@controller.js_env[:K5_HOMEROOM_COURSE]).to be_falsy
            end
          end

          it "is false with the canvas_for_elementary account setting off" do
            expect(@controller.js_env[:K5_HOMEROOM_COURSE]).to be_falsy

            course.homeroom_course = true
            expect(@controller.js_env[:K5_HOMEROOM_COURSE]).to be_falsy

            course.homeroom_course = false
            course.account.settings[:enable_as_k5_account] = { value: true }
            expect(@controller.js_env[:K5_HOMEROOM_COURSE]).to be_falsy
          end
        end
      end

      context "ACCOUNT_ID" do
        before :once do
          @subaccount = Account.default.sub_accounts.create!
        end

        it "is the account id in account context" do
          controller.instance_variable_set :@context, @subaccount
          expect(controller.js_env[:ACCOUNT_ID]).to eq @subaccount.id
        end

        it "is the course's subaccount id in course context" do
          course_factory(account: @subaccount)
          controller.instance_variable_set :@context, @course
          allow(controller).to receive(:polymorphic_url).and_return("/dummy")
          expect(controller.js_env[:ACCOUNT_ID]).to eq @subaccount.id
        end

        it "is the group's account id in account group context" do
          group = @subaccount.groups.create!
          controller.instance_variable_set :@context, group
          expect(controller.js_env[:ACCOUNT_ID]).to eq @subaccount.id
        end

        it "is the group's course's subaccount id in course group context" do
          course_factory(account: @subaccount)
          group = @course.groups.create!
          controller.instance_variable_set :@context, group
          expect(controller.js_env[:ACCOUNT_ID]).to eq @subaccount.id
        end

        it "is the domain root account id in user context" do
          user_factory
          controller.instance_variable_set :@context, @user
          controller.instance_variable_set :@domain_root_account, Account.default
          expect(controller.js_env[:ACCOUNT_ID]).to eq Account.default.id
        end
      end

      describe "translation file preloading" do
        before do
          allow(controller).to receive(:api_request?).and_return(false)
        end

        it "does not preload translation file for English locale" do
          I18n.with_locale(:en) do
            controller.js_env({})
            expect(controller.instance_variable_get(:@content_for_head)).to be_nil
          end
        end

        it "preloads translation file for non-english locale" do
          I18n.with_locale(:fr) do
            controller.js_env({})
            content_for_head = controller.instance_variable_get(:@content_for_head)
            expect(content_for_head).not_to be_nil
            expect(content_for_head.first).to include('rel="preload"')
            expect(content_for_head.first).to include('as="fetch"')
            expect(content_for_head.first).to include('type="application/json"')
            expect(content_for_head.first).to match(%r{translations/fr.*\.json})
          end
        end
      end

    end

    describe "clean_return_to" do
      before do
        req = instance_double(ActionDispatch::Request, protocol: "https://", host_with_port: "canvas.example.com")
        allow(controller).to receive(:request).and_return(req)
      end

      it "builds from a simple path" do
        expect(controller.send(:clean_return_to, "/courses")).to eq "https://canvas.example.com/courses"
      end

      it "builds from a full url" do
        # ... but always use the request host/protocol, not the given
        expect(controller.send(:clean_return_to, "http://example.org/a/b?a=1&b=2#test")).to eq "https://canvas.example.com/a/b?a=1&b=2#test"
      end

      it "rejects disallowed paths" do
        expect(controller.send(:clean_return_to, "ftp://example.com/javascript:hai")).to be_nil
      end

      it "removes /download from the end of a file path" do
        expect(controller.send(:clean_return_to, "/courses/1/files/1/download?wrap=1")).to eq "https://canvas.example.com/courses/1/files/1"
        expect(controller.send(:clean_return_to, "/courses/1~1/files/1~1/download?wrap=1")).to eq "https://canvas.example.com/courses/1~1/files/1~1"
        expect(controller.send(:clean_return_to, "/courses/1/pages/download?wrap=1")).to eq "https://canvas.example.com/courses/1/pages/download?wrap=1"
      end
    end

    describe "response_code_for_rescue" do
      it "maps certain exceptions declared outside core canvas to known codes" do
        e = CanvasHttp::CircuitBreakerError.new
        expect(controller.send(:response_code_for_rescue, e)).to eq(502)
      end
    end

    describe "#reject!" do
      it "sets the message and status in the error json" do
        expect { controller.reject!("test message", :not_found) }.to(raise_error(RequestError) do |e|
          expect(e.message).to eq "test message"
          expect(e.error_json[:message]).to eq "test message"
          expect(e.error_json[:status]).to eq "not_found"
          expect(e.response_status).to eq 404
        end)
      end

      it "defaults status to 'bad_request'" do
        expect { controller.reject!("test message") }.to(raise_error(RequestError) do |e|
          expect(e.error_json[:status]).to eq "bad_request"
          expect(e.response_status).to eq 400
        end)
      end

      it "accepts numeric status codes" do
        expect { controller.reject!("test message", 403) }.to(raise_error(RequestError) do |e|
          expect(e.error_json[:status]).to eq "forbidden"
          expect(e.response_status).to eq 403
        end)
      end

      it "accepts symbolic status codes" do
        expect { controller.reject!("test message", :service_unavailable) }.to(raise_error(RequestError) do |e|
          expect(e.error_json[:status]).to eq "service_unavailable"
          expect(e.response_status).to eq 503
        end)
      end
    end

    describe "safe_domain_file_user" do
      before :once do
        @user = User.create!
        @attachment = @user.attachments.new(filename: "foo.png")
        @attachment.content_type = "image/png"
        @attachment.save!
      end

      before do
        # safe_domain_file_url wants to use request.protocol
        allow(controller).to receive(:request).and_return(instance_double(ActionDispatch::Request, protocol: "", host_with_port: "", url: ""))

        @common_params = { only_path: true }
      end

      it "includes inline=1 in url by default" do
        expect(controller).to receive(:file_download_url)
          .with(@attachment, @common_params.merge(inline: 1))
          .and_return("")
        expect(HostUrl).to receive(:file_host_with_shard).with(42, "").and_return(["myfiles", Shard.default])
        controller.instance_variable_set(:@domain_root_account, 42)
        url = controller.send(:safe_domain_file_url, @attachment)
        expect(url).to match(/myfiles/)
      end

      it "includes :download=>1 in inline urls for relative contexts" do
        controller.instance_variable_set(:@context, @attachment.context)
        allow(controller).to receive(:named_context_url).and_return("")
        url = controller.send(:safe_domain_file_url, @attachment)
        expect(url).to match(/[?&]download=1(&|$)/)
      end

      it "does not include :download=>1 in download urls for relative contexts" do
        controller.instance_variable_set(:@context, @attachment.context)
        allow(controller).to receive(:named_context_url).and_return("")
        url = controller.send(:safe_domain_file_url, @attachment, download: true)
        expect(url).not_to match(/[?&]download=1(&|$)/)
      end

      it "includes download_frd=1 and not include inline=1 in url when specified as for download" do
        expect(controller).to receive(:file_download_url)
          .with(@attachment, @common_params.merge(download_frd: 1))
          .and_return("")
        controller.send(:safe_domain_file_url, @attachment, download: true)
      end

      it "prepends a unique file subdomain if configured" do
        override_dynamic_settings(private: { canvas: { attachment_specific_file_domain: true } }) do
          expect(controller).to receive(:file_download_url)
            .with(@attachment, @common_params.merge(inline: 1))
            .and_return("/files/#{@attachment.id}")
          expect(controller.send(:safe_domain_file_url, @attachment, host_and_shard: ["canvasfiles.com", Shard.default])).to eq "a#{@attachment.shard.id}-#{@attachment.id}.canvasfiles.com/files/#{@attachment.id}"
        end
      end
    end

    describe "get_context" do
      after do
        I18n.localizer = nil
      end

      it "finds user with api_find for api requests" do
        user_with_pseudonym
        @pseudonym.update_attribute(:sis_user_id, "test1")
        controller.instance_variable_set(:@domain_root_account, Account.default)
        allow(controller).to receive(:named_context_url).with(@user, :context_url).and_return("")
        allow(controller).to receive_messages(params: { user_id: "sis_user_id:test1" }, api_request?: true)
        controller.send(:get_context)
        expect(controller.instance_variable_get(:@context)).to eq @user
      end

      it "finds course section with api_find for api requests" do
        course_model
        @section = @course.course_sections.first
        @section.update_attribute(:sis_source_id, "test1")
        controller.instance_variable_set(:@domain_root_account, Account.default)
        allow(controller).to receive(:named_context_url).with(@section, :context_url).and_return("")
        allow(controller).to receive_messages(params: { course_section_id: "sis_section_id:test1" }, api_request?: true)
        controller.send(:get_context)
        expect(controller.instance_variable_get(:@context)).to eq @section
      end

      # this test is supposed to represent calling I18n.t before a context is set
      # and still having later localizations that depend on the locale of the
      # context work.
      it "resets the localizer" do
        # emulate all the locale related work done before/around a request
        acct = Account.default
        acct.default_locale = "es"
        acct.save!
        controller.instance_variable_set(:@domain_root_account, acct)
        controller.send(:assign_localizer)
        I18n.set_locale_with_localizer # this is what t() triggers
        expect(I18n.locale.to_s).to eq "es"
        course_model(locale: "ru")
        allow(controller).to receive(:named_context_url).with(@course, :context_url).and_return("")
        allow(controller).to receive_messages(params: { course_id: @course.id }, api_request?: false, session: {}, js_env: {})
        controller.send(:get_context)
        expect(controller.instance_variable_get(:@context)).to eq @course
        I18n.set_locale_with_localizer # this is what t() triggers
        expect(I18n.locale.to_s).to eq "ru"
      end

      it "doesn't fail if localizer exists in a contextless state" do
        # establish an instance with no request/session
        ctrl = ApplicationController.new
        ctrl.send(:assign_localizer)
        locale = nil
        expect { locale = I18n.localizer.call }.not_to raise_error
        expect(locale).to eq("en") # default locale
      end

      it "finds a deleted course if an access token is used" do
        course_model
        @course.delete

        controller.instance_variable_set(:@domain_root_account, Account.default)
        controller.instance_variable_set(:@token, "just some random thing here")
        allow(controller).to receive_messages(params: { course_id: @course.id })
        controller.send(:get_context)
        expect(controller.instance_variable_get(:@context)).to eq @course
      end
    end

    context "require_context" do
      it "properly requires account context" do
        controller.instance_variable_set(:@context, Account.default)
        expect(controller.send(:require_account_context)).to be_truthy
        course_model
        controller.instance_variable_set(:@context, @course)
        expect { controller.send(:require_account_context) }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it "properly requires course context" do
        course_model
        controller.instance_variable_set(:@context, @course)
        expect(controller.send(:require_course_context)).to be_truthy
        controller.instance_variable_set(:@context, Account.default)
        expect { controller.send(:require_course_context) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "#context_account" do
      it "returns context if context is Account" do
        controller.instance_variable_set(:@context, account_model)
        expect(controller.send(:context_account)).to eq @account
      end

      it "returns course's account if context is Course" do
        controller.instance_variable_set(:@context, course_model)
        expect(controller.send(:context_account)).to eq @course.account
      end

      it "returns group's account if context is Group" do
        controller.instance_variable_set(:@context, group_model)
        expect(controller.send(:context_account)).to eq @group.account
      end

      it "returns course section if context is a CourseSection" do
        course_model
        add_section("section 1", { course: @course })
        controller.instance_variable_set(:@context, @course_section)
        expect(controller.send(:context_account)).to eq @course.account
      end

      it "raises error if context is a User" do
        controller.instance_variable_set(:@context, user_model)
        expect { controller.send(:context_account) }.to raise_error("Account can't be derived from a User context")
      end

      it "raises error if an account can't be derived from context" do
        controller.instance_variable_set(:@context, assignment_model)
        expect { controller.send(:context_account) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "#log_asset_access" do
      before :once do
        course_model
        user_model
      end

      before do
        controller.instance_variable_set(:@current_user, @user)
        controller.instance_variable_set(:@context, @user)
      end

      it "sets @accessed_asset[asset_for_root_account_id] when asset is an array" do
        controller.send(:log_asset_access, ["assignments", @course], "assignments", "other")
        accessed_asset = controller.instance_variable_get(:@accessed_asset)
        expect(accessed_asset[:asset_for_root_account_id]).to eq(@course)
      end

      it "sets @accessed_asset[asset_for_root_account_id] when asset is not an array" do
        controller.send(:log_asset_access, @course, "assignments", "other")
        accessed_asset = controller.instance_variable_get(:@accessed_asset)
        expect(accessed_asset[:asset_for_root_account_id]).to eq(@course)
      end
    end

    describe "log_participation" do
      before :once do
        course_model
        student_in_course
        attachment_model(context: @course)
      end

      it "finds file's context instead of user" do
        controller.instance_variable_set(:@domain_root_account, Account.default)
        controller.instance_variable_set(:@context, @student)
        controller.instance_variable_set(:@accessed_asset, { level: "participate", code: @attachment.asset_string, category: "files" })
        allow(controller).to receive(:named_context_url).with(@attachment, :context_url).and_return("/files/#{@attachment.id}")
        allow(controller).to receive(:params).and_return({ file_id: @attachment.id, id: @attachment.id })
        allow(controller.request).to receive(:path).and_return("/files/#{@attachment.id}")
        controller.send(:log_participation, @student)
        expect(AssetUserAccess.find_by(user: @student, asset_code: @attachment.asset_string).context).to eq @course
      end

      it "does not error on non-standard context for file" do
        controller.instance_variable_set(:@domain_root_account, Account.default)
        controller.instance_variable_set(:@context, @student)
        controller.instance_variable_set(:@accessed_asset, { level: "participate", code: @attachment.asset_string, category: "files" })
        allow(controller).to receive(:named_context_url).with(@attachment, :context_url).and_return("/files/#{@attachment.id}")
        allow(controller).to receive(:params).and_return({ file_id: @attachment.id, id: @attachment.id })
        allow(controller.request).to receive(:path).and_return("/files/#{@attachment.id}")
        assignment_model(course: @course)
        @attachment.context = @assignment
        @attachment.save!
        expect { controller.send(:log_participation, @student) }.not_to raise_error
      end
    end

    describe "#add_interaction_seconds" do
      let(:params) do
        {
          interaction_seconds: "62",
          authenticity_token: "auth token",
          page_view_token: "page view token",
          id: "379b0dbc-f01c-4dc4-ae05-15f23588cefb"
        }
      end
      let(:page_view_info) do
        {
          request_id: "379b0dbc-f01c-4dc4-ae05-15f23588cefb",
          user_id: 10_000_000_000_004,
          created_at: "2020-06-12T17:02:44.14Z"
        }
      end
      let(:page_view) do
        {
          request_id: "379b0dbc-f01c-4dc4-ae05-15f23588cefb",
          session_id: "fc85ce4458c27360893cb7fa01632d85",
          interaction_seconds: 5.0
        }
      end

      before :once do
        student_in_course
      end

      it "updates for HTTP PUT requests that are not generated by hand" do
        allow(controller.request).to receive_messages(xhr?: 0, put?: true)
        allow(RequestContextGenerator).to receive(:store_interaction_seconds_update).and_return(true)
        allow(CanvasSecurity::PageViewJwt).to receive(:decode).and_return(page_view_info)
        allow(PageView).to receive(:find_for_update).and_return(page_view)
        expect { controller.send(:add_interaction_seconds) }.not_to raise_error
      end

      context "when page view update is disabled" do
        before do
          Setting.set("skip_pageview_updates", "true")
          Setting.set("enable_page_views", "true")
        end

        after do
          Setting.set("skip_pageview_updates", "false")
          Setting.set("enable_page_views", "false")
        end

        it "sets created_at for the page view thus allowing the interaction token to be generated correctly" do
          Timecop.freeze do
            Time.use_zone("Budapest") do
              request_id = "31877f1c-7bfc-4389-8daa-3adb48d98829"
              user_id = "123"
              interaction_seconds = 12
              created_at = 5.minutes.ago
              expected_interaction_token = "#{request_id}|#{created_at.utc.iso8601(2)}|#{interaction_seconds}"
              controller.response = instance_double(ActionDispatch::Response, headers: {})
              controller.params[:page_view_token] = CanvasSecurity::PageViewJwt.generate({ request_id:, user_id:, created_at: })
              controller.params[:interaction_seconds] = interaction_seconds
              allow(controller.request).to receive_messages(xhr?: 0, put?: true)
              allow(controller.response).to receive(:headers).and_return({})
              expect(RequestContext::Generator).to receive(:add_meta_header).with("r", expected_interaction_token)

              controller.send(:add_interaction_seconds)

              jwt_from_url = controller.response.headers["X-Canvas-Page-View-Update-Url"].split("=").last
              page_view = CanvasSecurity::PageViewJwt.decode(jwt_from_url)
              expect(page_view[:request_id]).to eq request_id
              expect(page_view[:created_at]).to be_truthy
            end
          end
        end
      end
    end

    describe "rescue_action_in_public" do
      context "sharding" do
        specs_require_sharding

        before do
          @shard2.activate do
            @account = account_model
          end
        end

        it "logs error reports to the domain_root_accounts shard" do
          allow(Canvas::Errors::Info).to receive(:useful_http_env_stuff_from_request).and_return({})

          req = instance_double(ActionDispatch::Request)
          allow(req).to receive_messages(url: "url",
                                         headers: {},
                                         authorization: nil,
                                         request_method_symbol: :get,
                                         format: "format")

          allow(controller).to receive_messages(request: req, api_request?: false)
          allow(controller).to receive(:render_rescue_action)

          controller.instance_variable_set(:@domain_root_account, @account)

          controller.send(:rescue_action_in_public, Exception.new)

          expect(ErrorReport.count).to eq 0
          @shard2.activate do
            expect(ErrorReport.count).to eq 1
          end
        end
      end
    end

    describe "content_tag_redirect" do
      def create_tag(overrides)
        ContentTag.create!(
          {
            id: 42,
            content_id: 44,
            tag_type: "context_module",
            context_type: "Account",
            context_id: 1,
            root_account_id: Account.default
          }.merge(overrides)
        )
      end

      context "when manage enabled" do
        let(:course) { course_model }

        before do
          allow(course).to receive(:grants_right?).and_return true
          controller.instance_variable_set(:@context, course)
        end

        it "redirects for an assignment" do
          tag = create_tag(content_type: "Assignment")
          expect(controller).to receive(:named_context_url).with(Account.default, :context_assignment_url, 44, { module_item_id: 42 }).and_return("nil")
          allow(controller).to receive(:redirect_to)
          controller.send(:content_tag_redirect, Account.default, tag, nil)
        end

      end

      it "redirects for a quiz" do
        tag = create_tag(content_type: "Quizzes::Quiz")
        expect(controller).to receive(:named_context_url).with(Account.default, :context_quiz_url, 44, { module_item_id: 42 }).and_return("nil")
        allow(controller).to receive(:redirect_to)
        controller.send(:content_tag_redirect, Account.default, tag, nil)
      end

      it "redirects for a wikipage" do
        tag = create_tag(content_type: "WikiPage")
        expect(controller).to receive(:polymorphic_url).with([Account.default, tag.content], { module_item_id: 42 }).and_return("nil")
        allow(controller).to receive(:redirect_to)
        controller.send(:content_tag_redirect, Account.default, tag, nil)
      end

      it "redirects for a rubric" do
        tag = create_tag(content_type: "Rubric")
        expect(controller).to receive(:named_context_url).with(Account.default, :context_rubric_url, 44, { module_item_id: 42 }).and_return("nil")
        allow(controller).to receive(:redirect_to)
        controller.send(:content_tag_redirect, Account.default, tag, nil)
      end

      it "redirects for a question bank" do
        tag = create_tag(content_type: "AssessmentQuestionBank")
        expect(controller).to receive(:named_context_url).with(Account.default, :context_question_bank_url, 44, { module_item_id: 42 }).and_return("nil")
        allow(controller).to receive(:redirect_to)
        controller.send(:content_tag_redirect, Account.default, tag, nil)
      end

      it "redirects for an attachment" do
        tag = create_tag(content_type: "Attachment")
        expect(controller).to receive(:named_context_url).with(Account.default, :context_file_url, 44, { module_item_id: 42 }).and_return("nil")
        allow(controller).to receive(:redirect_to)
        controller.send(:content_tag_redirect, Account.default, tag, nil)
      end

      it "redirects for an alignment" do
        course = course_model
        controller.instance_variable_set(:@context, course)
        allow(course).to receive(:grants_right?).and_return true
        tag = create_tag(content_type: "Assignment", tag_type: "learning_outcome")
        expect(controller).to receive(:named_context_url).with(Account.default, :context_assignment_url, 44, {}).and_return("nil")
        allow(controller).to receive(:redirect_to)
        controller.send(:content_tag_redirect, Account.default, tag, nil)
      end

    end

    describe "verify_authenticity_token" do
      before do
        # default setup is a protected non-GET non-API session-authenticated request with bogus tokens
        cookies = ActionDispatch::Cookies::CookieJar.new(controller.request)
        controller.allow_forgery_protection = true
        allow(controller.request).to receive_messages(cookie_jar: cookies, get?: false, head?: false, path: "/non-api/endpoint")
        controller.instance_variable_set(:@current_user, User.new)
        controller.instance_variable_set(:@pseudonym_session, "session-authenticated")
        controller.params[controller.request_forgery_protection_token] = "bogus"
        controller.request.headers["X-CSRF-Token"] = "bogus"
      end

      it "raises InvalidAuthenticityToken with invalid tokens" do
        allow(controller).to receive(:valid_request_origin?).and_return(true)
        expect { controller.send(:verify_authenticity_token) }.to raise_exception(ActionController::InvalidAuthenticityToken)
      end

      it "does not raise with valid token" do
        controller.request.headers["X-CSRF-Token"] = controller.form_authenticity_token
        expect { controller.send(:verify_authenticity_token) }.not_to raise_exception
      end

      it "still raises on session-authenticated api request with invalid tokens" do
        allow(controller.request).to receive(:path).and_return("/api/endpoint")
        allow(controller).to receive(:valid_request_origin?).and_return(true)
        expect { controller.send(:verify_authenticity_token) }.to raise_exception(ActionController::InvalidAuthenticityToken)
      end

      it "does not raise on token-authenticated api request despite invalid tokens" do
        allow(controller.request).to receive(:path).and_return("/api/endpoint")
        controller.instance_variable_set(:@pseudonym_session, nil)
        expect { controller.send(:verify_authenticity_token) }.not_to raise_exception
      end
    end

    describe "#check_limited_access_for_students" do
      context "feature flag is enabled on root account" do
        before do
          @account = Account.default
          @account.enable_feature!(:allow_limited_access_for_students)
          controller.instance_variable_set(:@domain_root_account, @account)
        end

        it "renders unauthorized if context is a user and a student in account with limited access" do
          user_factory
          controller.instance_variable_set(:@context, @user)
          allow(@user).to receive(:student_in_limited_access_account?).and_return(true)
          expect(controller).to receive(:render_unauthorized_action)
          controller.send(:check_limited_access_for_students)
        end

        it "renders unauthorized if context is account with limited access and user is a student in that account" do
          controller.instance_variable_set(:@context, @account)
          allow(@account).to receive(:limited_access_for_user?).and_return(true)
          expect(controller).to receive(:render_unauthorized_action)
          controller.send(:check_limited_access_for_students)
        end

        it "does nothing if context and current_user are not set" do
          expect(controller).not_to receive(:render_unauthorized_action)
          expect(controller.send(:check_limited_access_for_students)).to be_nil
        end
      end

      context "feature flag is disabled on root account" do
        it "does nothing" do
          expect(controller).not_to receive(:render_unauthorized_action)
          expect(controller.send(:check_limited_access_for_students)).to be_nil
        end
      end
    end

    describe "#check_restricted_file_access_for_students" do
      context "when current_user is not present" do
        it "does nothing" do
          expect(controller).not_to receive(:render_unauthorized_action)
          expect(controller.send(:check_restricted_file_access_for_students)).to be_nil
        end
      end

      context "when current_user is present" do
        before do
          user_factory
          controller.instance_variable_set(:@current_user, @user)
        end

        context "when context_account is not present" do
          it "does nothing" do
            expect(controller).not_to receive(:render_unauthorized_action)
            expect(controller.send(:check_restricted_file_access_for_students)).to be_nil
          end
        end

        context "when context_account is present" do
          let(:account) { Account.default }

          before do
            controller.instance_variable_set(:@context_account, account)
          end

          context "when account does not have restricted file access for user" do
            before do
              allow(account).to receive(:restricted_file_access_for_user?).with(@user).and_return(false)
            end

            it "does nothing" do
              expect(controller).not_to receive(:render_unauthorized_action)
              expect(controller.send(:check_restricted_file_access_for_students)).to be_nil
            end
          end

          context "when account has restricted file access for user" do
            before do
              allow(account).to receive(:restricted_file_access_for_user?).with(@user).and_return(true)
            end

            it "renders unauthorized action" do
              expect(controller).to receive(:render_unauthorized_action)
              controller.send(:check_restricted_file_access_for_students)
            end
          end
        end
      end
    end
  end

  describe "flash_notices" do
    it "returns notice text for each type" do
      %i[error warning info notice].each do |type|
        flash[type] = type.to_s
      end
      expect(controller.send(:flash_notices)).to match_array([
                                                               { type: "error", content: "error", icon: "warning" },
                                                               { type: "warning", content: "warning", icon: "warning" },
                                                               { type: "info", content: "info", icon: "info" },
                                                               { type: "success", content: "notice", icon: "check" }
                                                             ])
    end

    it "wraps html notification text in an object" do
      flash[:html_notice] = "<p>hello</p>"
      expect(controller.send(:flash_notices)).to match_array([
                                                               { type: "success", content: { html: "<p>hello</p>" }, icon: "check" }
                                                             ])
    end
  end

  describe "#ms_office?" do
    it "detects Word 2011 for mac" do
      controller.request.user_agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X) Word/14.57.0"
      expect(controller.send(:ms_office?)).to be true
    end
  end

  describe "#initiate_session_from_token" do
    describe "mobile webview session keys" do
      let(:user) { user_factory }
      let(:pseudonym) { user.pseudonyms.create!(unique_id: "testuser") }
      let(:token_true) { SessionToken.new(pseudonym.global_id, consent_from_mobile: true).to_s }
      let(:token_false) { SessionToken.new(pseudonym.global_id, consent_from_mobile: false).to_s }
      let(:token_nil) { SessionToken.new(pseudonym.global_id).to_s }

      before do
        allow_any_instantiation_of(pseudonym).to receive(:works_for_account?).and_return(true)
        allow(controller).to receive(:redirect_to).and_return(true)
      end

      it "has a session that contains the mobile webview keys for a consented webview" do
        controller.params[:session_token] = token_true
        controller.instance_variable_set(:@current_pseudonym, pseudonym)
        controller.send(:initiate_session_from_token)
        expect(session).to have_key(:is_mobile_webview)
        expect(session).to have_key(:mobile_cookie_consent)
        expect(session[:is_mobile_webview]).to be true
        expect(session[:mobile_cookie_consent]).to be true
      end

      it "has a session that contains the mobile webview keys for an unconsented webview" do
        controller.params[:session_token] = token_false
        controller.instance_variable_set(:@current_pseudonym, pseudonym)
        controller.send(:initiate_session_from_token)
        expect(session).to have_key(:is_mobile_webview)
        expect(session).to have_key(:mobile_cookie_consent)
        expect(session[:is_mobile_webview]).to be true
        expect(session[:mobile_cookie_consent]).to be false
      end

      it "has a session that does not contain the mobile webview keys for a non-webview session token" do
        controller.params[:session_token] = token_nil
        controller.instance_variable_set(:@current_pseudonym, pseudonym)
        controller.send(:initiate_session_from_token)
        expect(session).not_to have_key(:is_mobile_webview)
        expect(session).not_to have_key(:mobile_cookie_consent)
      end
    end

    describe "error reporting" do
      let(:user) { user_factory }
      let(:pseudonym) { user.pseudonyms.create!(unique_id: "testuser") }

      before do
        allow(controller).to receive(:redirect_to).and_return(true)
      end

      context "when the session token string cannot be parsed" do
        it "calls report_error with :parsing_error" do
          controller.params[:session_token] = "totally-invalid-token"
          expect(SessionToken).to receive(:report_error).with(reason: :parsing_error)
          controller.send(:initiate_session_from_token)
        end
      end

      context "when the session token parses but fails validation" do
        it "calls report_error with :token_invalid" do
          token = SessionToken.new(pseudonym.global_id)
          token.created_at -= (SessionToken::VALIDITY_PERIOD + 5).seconds
          controller.params[:session_token] = token.to_s
          expect(SessionToken).to receive(:report_error).with(reason: :token_invalid)
          controller.send(:initiate_session_from_token)
        end
      end

      context "when the session token is valid" do
        it "does not call report_error" do
          allow_any_instantiation_of(pseudonym).to receive(:works_for_account?).and_return(true)
          controller.instance_variable_set(:@current_pseudonym, pseudonym)
          controller.params[:session_token] = SessionToken.new(pseudonym.global_id).to_s
          expect(SessionToken).not_to receive(:report_error)
          controller.send(:initiate_session_from_token)
        end
      end
    end
  end

  describe "#native_app?" do
    context "with iOS Canvas apps" do
      it "detects Canvas iOS Teacher app" do
        controller.request.user_agent = "iosTeacher/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas iOS Teacher app with version" do
        controller.request.user_agent = "iosTeacher/2.1.0 (iOS 15.0; iPhone)"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas iOS Parent app" do
        controller.request.user_agent = "iosParent/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas iOS Parent app with version" do
        controller.request.user_agent = "iosParent/3.2.1 (iOS 16.0; iPad)"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects iCanvas app" do
        controller.request.user_agent = "iCanvas/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects iCanvas app with version" do
        controller.request.user_agent = "iCanvas/4.0.0 (iOS 14.0; iPhone)"
        expect(controller.send(:native_app?)).to be_truthy
      end
    end

    context "with Android Canvas apps" do
      it "detects Canvas Android Student app" do
        controller.request.user_agent = "candroid/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas Android Student app with version" do
        controller.request.user_agent = "candroid/2.5.0 (Android 12; Samsung Galaxy)"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas Android Parent app" do
        controller.request.user_agent = "androidParent/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas Android Parent app with version" do
        controller.request.user_agent = "androidParent/1.5.0 (Android 13; Pixel 6)"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas Android Teacher app" do
        controller.request.user_agent = "androidTeacher/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects Canvas Android Teacher app with version" do
        controller.request.user_agent = "androidTeacher/3.1.0 (Android 11; OnePlus 9)"
        expect(controller.send(:native_app?)).to be_truthy
      end
    end

    context "with case insensitive matching" do
      it "detects apps with mixed case" do
        controller.request.user_agent = "IOSTeacher/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects apps with all caps" do
        controller.request.user_agent = "CANDROID/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end

      it "detects apps with lowercase" do
        controller.request.user_agent = "iosparent/1.0"
        expect(controller.send(:native_app?)).to be_truthy
      end
    end

    context "with non-Canvas apps" do
      it "does not detect regular mobile Safari" do
        controller.request.user_agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 15_0 like Mac OS X) AppleWebKit/605.1.15 Safari/604.1"
        expect(controller.send(:native_app?)).to be_falsy
      end

      it "does not detect Chrome mobile" do
        controller.request.user_agent = "Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/96.0.4664.45 Mobile Safari/537.36"
        expect(controller.send(:native_app?)).to be_falsy
      end

      it "does not detect desktop Chrome" do
        controller.request.user_agent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/96.0.4664.110 Safari/537.36"
        expect(controller.send(:native_app?)).to be_falsy
      end

      it "does not detect Firefox" do
        controller.request.user_agent = "Mozilla/5.0 (X11; Linux x86_64; rv:95.0) Gecko/20100101 Firefox/95.0"
        expect(controller.send(:native_app?)).to be_falsy
      end

      it "returns false for nil user agent" do
        controller.request.user_agent = nil
        expect(controller.send(:native_app?)).to be_falsy
      end

      it "returns false for empty user agent" do
        controller.request.user_agent = ""
        expect(controller.send(:native_app?)).to be_falsy
      end
    end
  end

  describe "#get_all_pertinent_contexts" do
    it "doesn't show unpublished courses to students" do
      student = user_factory(active_all: true)
      c1 = course_factory
      e = c1.enroll_student(student)
      e.update_attribute(:workflow_state, "active")
      c2 = course_factory(active_all: true)
      c2.enroll_student(student).accept!

      controller.instance_variable_set(:@context, student)
      controller.send(:get_all_pertinent_contexts)
      expect(controller.instance_variable_get(:@contexts).grep(Course)).to eq [c2]
    end

    it "doesn't touch the database if there are no valid courses" do
      user_factory
      controller.instance_variable_set(:@context, @user)

      expect(Course).not_to receive(:where)
      controller.send(:get_all_pertinent_contexts, only_contexts: "Group_1")
    end

    it "doesn't touch the database if there are no valid groups" do
      user_factory
      controller.instance_variable_set(:@context, @user)

      expect(@user).not_to receive(:current_groups)
      controller.send(:get_all_pertinent_contexts, include_groups: true, only_contexts: "Course_1")
    end

    context "sharding" do
      specs_require_sharding

      it "does not asplode with cross-shard groups" do
        user_factory(active_all: true)
        controller.instance_variable_set(:@context, @user)

        @shard1.activate do
          account = Account.create!
          teacher_in_course(user: @user, active_all: true, account:)
          @other_group = group_model(context: @course)
          group_model(context: @course)
          @group.add_user(@user)
        end
        controller.send(:get_all_pertinent_contexts, include_groups: true, only_contexts: "group_#{@other_group.id},group_#{@group.id}")
        expect(controller.instance_variable_get(:@contexts).grep(Group)).to eq [@group]
      end

      it "does not include groups in courses the user doesn't have the ability to view yet" do
        user_factory(active_all: true)
        controller.instance_variable_set(:@context, @user)

        course_factory
        student_in_course(user: @user, course: @course)
        expect(@course).not_to be_available
        expect(@user.cached_currentish_enrollments).to be_empty
        @other_group = group_model(context: @course)
        group_model(context: @course)
        @group.add_user(@user)

        controller.send(:get_all_pertinent_contexts, include_groups: true)
        expect(controller.instance_variable_get(:@contexts).grep(Group)).to be_empty
      end

      it "must select all cross-shard courses the user belongs to" do
        user_factory(active_all: true)
        controller.instance_variable_set(:@context, @user)

        account = Account.create!
        enrollment1 = course_with_teacher(user: @user, active_all: true, account:)
        course1 = enrollment1.course

        enrollment2 = @shard1.activate do
          account = Account.create!
          course_with_teacher(user: @user, active_all: true, account:)
        end
        course2 = enrollment2.course

        controller.send(:get_all_pertinent_contexts, cross_shard: true)
        contexts = controller.instance_variable_get(:@contexts)
        expect(contexts).to include course1, course2
      end

      it "must select only the specified cross-shard courses when only_contexts is included" do
        user_factory(active_all: true)
        controller.instance_variable_set(:@context, @user)

        account = Account.create!
        enrollment1 = course_with_teacher(user: @user, active_all: true, account:)
        course1 = enrollment1.course

        enrollment2 = @shard1.activate do
          account = Account.create!
          course_with_teacher(user: @user, active_all: true, account:)
        end
        course2 = enrollment2.course

        controller.send(:get_all_pertinent_contexts, {
                          cross_shard: true,
                          only_contexts: "Course_#{course2.id}",
                        })
        contexts = controller.instance_variable_get(:@contexts)
        expect(contexts).not_to include course1
        expect(contexts).to include course2
      end
    end
  end

  describe "#discard_flash_if_xhr" do
    subject(:discard) do
      flash.instance_variable_get(:@discard)
    end

    before do
      flash[:notice] = "A flash notice"
    end

    it "sets flash discard if request is xhr" do
      allow(controller.request).to receive_messages(xhr?: true)

      expect(discard).to be_empty, "precondition"
      controller.send(:discard_flash_if_xhr)
      expect(discard).to all(match(/^notice$/))
    end

    it "sets flash discard if request format is text/plain" do
      allow(controller.request).to receive_messages(xhr?: false, format: "text/plain")

      expect(discard).to be_empty, "precondition"
      controller.send(:discard_flash_if_xhr)
      expect(discard).to all(match(/^notice$/))
    end

    it "leaves flash as is if conditions are not met" do
      allow(controller.request).to receive_messages(xhr?: false, format: "text/html")

      expect(discard).to be_empty, "precondition"
      controller.send(:discard_flash_if_xhr)
      expect(discard).to be_empty
    end
  end

  describe "show_student_view_button? helper" do
    context "for teachers" do
      before :once do
        course_with_teacher active_all: true
      end

      before do
        user_session @teacher
        controller.instance_variable_set(:@context, @course)
        controller.instance_variable_set(:@current_user, @user)
      end

      it "returns true on course home page" do
        controller.params[:controller] = "courses"
        controller.params[:action] = "show"
        expect(controller.send(:show_student_view_button?)).to be_truthy
      end

      it "returns true on modules page" do
        controller.params[:controller] = "context_modules"
        controller.params[:action] = "index"
        expect(controller.send(:show_student_view_button?)).to be_truthy
      end

      it "returns true on files_v2 page" do
        controller.params[:controller] = "files"
        controller.params[:action] = "react_files"
        expect(controller.send(:show_student_view_button?)).to be_truthy
      end

      it "returns false if context is not set" do
        controller.instance_variable_set(:@context, nil)
        controller.params[:controller] = "courses"
        controller.params[:action] = "show"
        expect(controller.send(:show_student_view_button?)).to be_falsey
      end

      it "returns false for pages index if pages tab is disabled" do
        @course.update_attribute(:tab_configuration, [{ "id" => Course::TAB_PAGES, "hidden" => true }])
        controller.instance_variable_set(:@context, @course)
        controller.params[:controller] = "wiki_pages"
        controller.params[:action] = "index"
        expect(controller.send(:show_student_view_button?)).to be_falsey
      end

      it "returns true for pages page even if pages tab is disabled" do
        @course.update_attribute(:tab_configuration, [{ "id" => Course::TAB_PAGES, "hidden" => true }])
        controller.instance_variable_set(:@context, @course)
        controller.params[:controller] = "wiki_pages"
        controller.params[:action] = "show"
        expect(controller.send(:show_student_view_button?)).to be_truthy
      end
    end

    context "for students" do
      before :once do
        course_with_student active_all: true
      end

      before do
        user_session @student
        controller.instance_variable_set(:@context, @course)
        controller.instance_variable_set(:@current_user, @user)
      end

      it "returns false regardless of page" do
        controller.params[:controller] = "courses"
        controller.params[:action] = "show"
        expect(controller.send(:show_student_view_button?)).to be_falsey

        controller.params[:controller] = "wiki_pages"
        controller.params[:action] = "show"
        expect(controller.send(:show_student_view_button?)).to be_falsey

        controller.params[:controller] = "assignments"
        controller.params[:action] = "syllabus"
        expect(controller.send(:show_student_view_button?)).to be_falsey
      end
    end
  end

  describe "new math equation handling feature" do
    let(:root_account) { Account.default }

    before do
      controller.instance_variable_set(:@domain_root_account, root_account)
    end

    it "sets new_math_equation_handling to true" do
      expect(@controller.use_new_math_equation_handling?).to be_truthy
      expect(@controller.js_env[:FEATURES][:new_math_equation_handling]).to be_truthy
    end

    context "with the quizzes#edit action" do
      before do
        allow(controller).to receive(:params).and_return(
          {
            controller: "quizzes/quizzes",
            action: "edit"
          }
        )
      end

      it "sets new_math_equation_handling to false" do
        expect(@controller.use_new_math_equation_handling?).to be_falsey
        expect(@controller.js_env[:FEATURES][:new_math_equation_handling]).to be_falsey
      end
    end

    context "with the question_banks controller" do
      before do
        allow(controller).to receive(:params).and_return(
          {
            controller: "question_banks"
          }
        )
      end

      it "sets new_math_equation_handling to false" do
        expect(@controller.use_new_math_equation_handling?).to be_falsey
        expect(@controller.js_env[:FEATURES][:new_math_equation_handling]).to be_falsey
      end
    end
  end

  describe "k5 helpers" do
    before do
      controller.instance_variable_set(:@current_user, @user)
      controller.instance_variable_set(:@domain_root_account, @account)
    end

    it "k5_user? calls K5::UserService with correct arguments" do
      expect(K5::UserService).to receive(:new).with(@user, @account).and_call_original
      expect_any_instance_of(K5::UserService).to receive(:k5_user?).once
      @controller.send(:k5_user?)
    end

    it "k5_disabled? calls K5::UserService with correct arguments" do
      expect(K5::UserService).to receive(:new).with(@user, @account).and_call_original
      expect_any_instance_of(K5::UserService).to receive(:k5_disabled?).once
      @controller.send(:k5_disabled?)
    end

    it "use_classic_font? calls K5::UserService with correct arguments" do
      expect(K5::UserService).to receive(:new).with(@user, @account).and_call_original
      expect_any_instance_of(K5::UserService).to receive(:use_classic_font?).once
      @controller.send(:use_classic_font?)
    end
  end

  describe "#js_env_root_account_settings" do
    subject { controller.js_env_root_account_settings }

    before do
      Account.default[:settings] = { open_registration: false }
      Account.default.save!
    end

    it "returns default settings" do
      expect(subject).to match_array([:open_registration])
    end
  end

  describe "#cached_js_env_root_account_settings" do
    subject { controller.cached_js_env_root_account_settings }

    before do
      Account.suspend_callbacks(:sync_account_with_identity) do
        Account.default[:settings] = { open_registration: true }
        Account.default.save!
        controller.instance_variable_set(:@domain_root_account, Account.default)
      end
    end

    context "when domain root account has settings attribute" do
      it "fetches settings from cache" do
        js_env_settings_hash = Digest::SHA256.hexdigest([:open_registration].sort.join(","))
        account_settings_hash = Digest::SHA256.hexdigest(Account.default[:settings].to_s)
        cache_key = ["js_env_root_account_settings", js_env_settings_hash, account_settings_hash].cache_key

        allow(MultiCache).to receive(:fetch).and_call_original
        expect(MultiCache).to receive(:fetch).with(cache_key).and_yield
        expect(subject).to match(hash_including(open_registration: true))
      end
    end
  end

  describe "#preload_translation_file" do
    before do
      controller.instance_variable_set(:@domain_root_account, Account.default)
      allow(controller).to receive_messages(api_request?: false, helpers: instance_double(ActionView::Helpers::AssetTagHelper, preload_link_tag: "<link>"))
    end

    it "handles null @js_env" do
      expect { controller.send(:preload_translation_file) }.not_to raise_error
      expect(controller.instance_variable_get(:@content_for_head)).to be_nil
    end

    it "handles unset @js_env[:LOCALES]" do
      controller.instance_variable_set(:@js_env, {})
      expect { controller.send(:preload_translation_file) }.not_to raise_error
      expect(controller.instance_variable_get(:@content_for_head)).to be_nil
    end

    it "does not add preload link for en locale" do
      controller.instance_variable_set(:@js_env, { LOCALES: ["en"], LOCALE_TRANSLATION_FILE: "/translations/en.json" })
      controller.send(:preload_translation_file)
      expect(controller.instance_variable_get(:@content_for_head)).to be_nil
    end

    it "adds preload link for non-en locale" do
      controller.instance_variable_set(:@js_env, { LOCALES: ["fr"], LOCALE_TRANSLATION_FILE: "/translations/fr.json" })
      controller.send(:preload_translation_file)
      content_for_head = controller.instance_variable_get(:@content_for_head)
      expect(content_for_head).not_to be_nil
      expect(content_for_head).to include("<link>")
    end
  end
end

describe WikiPagesController do
  describe "set_js_rights" do
    it "populates js_env with policy rights" do
      allow(controller).to receive(:default_url_options).and_return({})

      course_with_teacher_logged_in active_all: true
      controller.instance_variable_set(:@context, @course)

      get "index", params: { course_id: @course.id }

      expect(controller.js_env).to include(:WIKI_RIGHTS)
      expect(controller.js_env[:WIKI_RIGHTS].symbolize_keys).to eq(@course.wiki.check_policy(@teacher).index_with { true })
    end
  end
end

describe CoursesController do
  describe "set_js_wiki_data" do
    before do
      course_with_teacher_logged_in active_all: true
      @course.wiki_pages.create!(title: "blah").set_as_front_page!
      @course.reload
      @course.default_view = "wiki"
      @course.save!
    end

    it "populates js_env with course_home setting" do
      controller.instance_variable_set(:@context, @course)
      get "show", params: { id: @course.id }
      expect(controller.js_env).to include(:COURSE_HOME)
    end

  end

  context "validate_scopes" do
    let(:account) { instance_double(Account) }

    before do
      controller.instance_variable_set(:@domain_root_account, account)
    end

    it "does not affect session based api requests" do
      allow(controller).to receive(:request).and_return(instance_double(ActionDispatch::Request, {
                                                                          params: {}
                                                                        }))
      expect(controller.send(:validate_scopes)).to be_nil
    end

    it "does not affect api requests that use an access token with an unscoped developer key" do
      user = user_model
      developer_key = DeveloperKey.create!(name: "dev key")
      token = AccessToken.create!(user:, developer_key:)
      controller.instance_variable_set(:@access_token, token)
      allow(controller).to receive(:request).and_return(instance_double(ActionDispatch::Request, {
                                                                          params: {},
                                                                          method: "GET"
                                                                        }))
      expect(controller.send(:validate_scopes)).to be_nil
    end

    it "raises AccessTokenScopeError if scopes do not match" do
      user = user_model
      developer_key = DeveloperKey.create!(name: "dev key", require_scopes: true)
      token = AccessToken.create!(user:, developer_key:)
      controller.instance_variable_set(:@access_token, token)
      allow(controller).to receive(:request).and_return(instance_double(ActionDispatch::Request, {
                                                                          params: {},
                                                                          method: "GET",
                                                                          path: "/not_allowed_path"
                                                                        }))
      expect { controller.send(:validate_scopes) }.to raise_error(AuthenticationMethods::AccessTokenScopeError)
    end

    context "with valid scopes on dev key" do
      let(:developer_key) { DeveloperKey.create!(name: "dev key", require_scopes: true, scopes: ["url:GET|/api/v1/accounts"]) }

      it "allows adequately scoped requests through" do
        user = user_model
        token = AccessToken.create!(user:, developer_key:, scopes: ["url:GET|/api/v1/accounts"])
        controller.instance_variable_set(:@access_token, token)
        allow(controller).to receive(:request).and_return(instance_double(ActionDispatch::Request, {
                                                                            params: {},
                                                                            method: "GET",
                                                                            path: "/api/v1/accounts"
                                                                          }))
        expect(controller.send(:validate_scopes)).to be_nil
      end

      it "allows HEAD requests" do
        user = user_model
        token = AccessToken.create!(user:, developer_key:, scopes: ["url:GET|/api/v1/accounts"])
        controller.instance_variable_set(:@access_token, token)
        allow(controller).to receive(:request).and_return(instance_double(ActionDispatch::Request, {
                                                                            params: {},
                                                                            method: "HEAD",
                                                                            path: "/api/v1/accounts"
                                                                          }))
        expect(controller.send(:validate_scopes)).to be_nil
      end

      it "strips includes for adequately scoped requests" do
        user = user_model
        token = AccessToken.create!(user:, developer_key:, scopes: ["url:GET|/api/v1/accounts"])
        controller.instance_variable_set(:@access_token, token)
        params = { include: ["a"], includes: ["uuid", "b"] }
        allow(controller).to receive_messages(request: instance_double(ActionDispatch::Request, {
                                                                         method: "GET",
                                                                         path: "/api/v1/accounts"
                                                                       }),
                                              params:)
        controller.send(:validate_scopes)
        expect(params).to eq(include: [], includes: ["uuid"])
      end
    end

    context "with valid scopes and allow includes on dev key" do
      let(:developer_key) { DeveloperKey.create!(name: "dev key", require_scopes: true, allow_includes: true, scopes: ["url:GET|/api/v1/accounts"]) }

      it "keeps includes for adequately scoped requests" do
        user = user_model
        token = AccessToken.create!(user:, developer_key:, scopes: ["url:GET|/api/v1/accounts"])
        controller.instance_variable_set(:@access_token, token)
        params = { include: ["a"], includes: ["uuid", "b"] }
        allow(controller).to receive_messages(request: instance_double(ActionDispatch::Request, {
                                                                         method: "GET",
                                                                         path: "/api/v1/accounts"
                                                                       }),
                                              params:)
        controller.send(:validate_scopes)
        expect(params).to eq(include: ["a"], includes: ["uuid", "b"])
      end
    end
  end
end

RSpec.describe ApplicationController, "#render_unauthorized_action" do
  controller do
    def index
      render_unauthorized_action
    end
  end

  before :once do
    @teacher = course_with_teacher(active_all: true).user
  end

  before do
    user_session(@teacher)
    get :index, format:
  end

  describe "pdf format" do
    let(:format) { :pdf }

    specify { expect(response.headers.fetch("Content-Type")).to match(%r{\Atext/html}) }
    specify { expect(response).to have_http_status :unauthorized }
    specify { expect(response).to render_template("shared/unauthorized") }
  end

  describe "html format" do
    let(:format) { :html }

    specify { expect(response.headers.fetch("Content-Type")).to match(%r{\Atext/html}) }
    specify { expect(response).to have_http_status :unauthorized }
    specify { expect(response).to render_template("shared/unauthorized") }
  end

  describe "json format" do
    let(:format) { :json }

    specify { expect(response.headers["Content-Type"]).to match(%r{\Aapplication/json}) }
    specify { expect(response).to have_http_status :forbidden }
    specify { expect(json_parse.fetch("status")).to eq "unauthorized" }
  end
end

RSpec.describe ApplicationController, "#redirect_to_login" do
  controller do
    def index
      redirect_to_login
    end
  end

  describe "format specified" do
    before do
      get :index, format:
    end

    context "given an unauthenticated json request" do
      let(:format) { :json }

      specify { expect(response).to have_http_status :unauthorized }
      specify { expect(json_parse.fetch("status")).to eq "unauthenticated" }
    end

    shared_examples "redirectable to html login page" do
      specify { expect(flash[:warning]).to eq "You must be logged in to access this page" }
      specify { expect(session[:return_to]).to eq controller.clean_return_to(request.fullpath) }
      specify { expect(response).to redirect_to login_url }
      specify { expect(response).to have_http_status :found }
      specify { expect(response.location).to eq login_url }
    end

    context "given an unauthenticated html request" do
      it_behaves_like "redirectable to html login page" do
        let(:format) { :html }
      end
    end

    context "given an unauthenticated pdf request" do
      it_behaves_like "redirectable to html login page" do
        let(:format) { :pdf }
      end
    end
  end

  describe "format unspecified" do
    before do
      request.headers["HTTP_ACCEPT"] = "*/*"
      get :index
    end

    context "given an unauthenticated request" do
      specify { expect(session[:return_to]).to eq controller.clean_return_to(request.fullpath) }
      specify { expect(response).to redirect_to login_url }
      specify { expect(response).to have_http_status :found }
      specify { expect(response.location).to eq login_url }
    end
  end
end

RSpec.describe ApplicationController, "#respect_account_privacy" do
  controller do
    before_action :require_user, only: :index

    def index
      render json: [{}]
    end

    def login
      render json: [{}]
    end

    def public
      render json: "anyone can see this"
    end
  end

  context "when the account it set to require requests be authenticated" do
    let(:account) { Account.default }

    before do
      controller.instance_variable_set(:@domain_root_account, account)
      account.settings[:require_user] = true
      account.save
    end

    after do
      account.settings.delete(:require_user)
      account.save
    end

    it "allows unauthenticated users to login" do
      routes.draw { get "login" => "anonymous#login" }
      params = { controller: "login/test_controller" }
      allow(controller).to receive(:params).and_return(params)
      response = get "login"
      expect(response.code).not_to eq("302")
    end

    it "redirects requests to login for unauthenticated users" do
      routes.draw { get "public" => "anonymous#public" }
      response = get "public"
      expect(response.code).to eq("302")
    end

    context "with an authenticated user" do
      before do
        user_factory
        user_session(@user)
      end

      it "allows requests" do
        response = get "index"
        expect(response.code).not_to eq("302")
      end
    end
  end
end

RSpec.describe ApplicationController, "#compute_http_cost" do
  include WebMock::API

  controller do
    skip_before_action :require_user

    def index
      if params[:do_http].to_i > 0
        CanvasHttp.get("http://www.example.com/test")
      end
      if params[:do_error].to_i > 0
        raise StandardError, "Test Error Handling"
      end

      render json: [{}]
    end
  end

  it "has no cost for non http actions" do
    get :index, params: { do_http: 0, do_error: 0 }
    expect(response).to have_http_status :success
    expect(CanvasHttp.cost).to eq(0)
    expect(controller.request.env["extra-request-cost"]).to be_nil
  end

  it "has some cost for http actions (in seconds)" do
    stub_request(:get, "http://www.example.com/test")
      .to_return(status: 200, body: "", headers: {})
    start_time = Time.zone.now
    get :index, params: { do_http: 1, do_error: 0 }
    expect(response).to have_http_status :success
    end_time = Time.zone.now
    expect(CanvasHttp.cost > 0).to be_truthy
    expect(CanvasHttp.cost <= (end_time - start_time)).to be_truthy
    expect(controller.request.env["extra-request-cost"]).to eq(CanvasHttp.cost)
  end

  it "tracks costs through errors" do
    stub_request(:get, "http://www.example.com/test")
      .to_return(status: 200, body: "", headers: {})
    get :index, params: { do_http: 1, do_error: 1 }
    expect(response).to have_http_status :internal_server_error
    expect(CanvasHttp.cost > 0).to be_truthy
    expect(controller.request.env["extra-request-cost"]).to eq(CanvasHttp.cost)
  end
end

RSpec.describe ApplicationController, "#set_js_env" do
  context "when a context is set" do
    let(:account) { Account.default }
    let(:context) { course_model }

    before do
      controller.instance_variable_set(:@domain_root_account, account)
      controller.instance_variable_set(:@context, context)
      allow(controller).to receive(:request).and_return(request)
    end

    it "does not set current_context when the user does not have :read or :read_as_admin rights" do
      student = student_in_course(course: context).user
      controller.instance_variable_set(:@current_user, student)
      expect(controller.js_env[:current_context]).to be_nil
    end

    context "when user has access to the context" do
      it "sets current_context when the user has :read rights" do
        teacher = teacher_in_course(course: context, active_all: true).user
        controller.instance_variable_set(:@current_user, teacher)
        expect(controller.js_env[:current_context]).to eq(
          {
            id: context.id,
            url: "http://test.host/courses/#{context.id}",
            name: context.name,
            type: "Course"
          }
        )
      end

      it "sets current_context when the user has :read_as_admin rights" do
        admin = account_admin_user(account:)
        controller.instance_variable_set(:@current_user, admin)
        expect(controller.js_env[:current_context]).to eq(
          {
            id: context.id,
            url: "http://test.host/courses/#{context.id}",
            name: context.name,
            type: "Course"
          }
        )
      end
    end
  end
end

RSpec.describe ApplicationController, "#cached_js_env_account_features" do
  it "does not include course-level feature flags" do
    flags = controller.cached_js_env_account_features

  end
end
