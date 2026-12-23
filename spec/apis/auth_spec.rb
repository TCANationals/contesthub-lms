# frozen_string_literal: true

#
# Copyright (C) 2011 - 2014 Instructure, Inc.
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

require_relative "api_spec_helper"

describe "API Authentication", type: :request do
  before :once do
    @key = DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}")
    enable_developer_key_account_binding!(@key)
  end

  before do
    enable_forgery_protection
  end

  around do |example|
    consider_all_requests_local(false, &example)
  end

  if Canvas.redis_enabled? # eventually we're going to have to just require redis to run the specs
    describe "session authentication" do
      before :once do
        user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234")
        course_with_teacher(user: @user)
        Account.site_admin.account_users.create!(user: @user)
      end

      before do
        # Trust the referer
        allow_any_instance_of(Account).to receive(:trusted_referer?).and_return(true)
        post "/login/canvas", params: { "pseudonym_session[unique_id]" => "test1@example.com", "pseudonym_session[password]" => "test1234" }
      end

      it "does not need developer key when we have an actual application session" do
        expect(response).to redirect_to("http://www.example.com/?login_success=1")
        get "/api/v1/courses.json", params: {}
        expect(response).to be_successful
      end

      it "does not allow post without authenticity token in application session" do
        post "/api/v1/courses/#{@course.id}/assignments.json",
             params: { assignment: { name: "test assignment", points_possible: "5.3", grading_type: "points" },
                       authenticity_token: "asdf" }
        expect(response.response_code).to eq 422
      end

      it "allows post with cookie authenticity token in application session" do
        get "/api/v1/courses.json"
        post "/api/v1/courses/#{@course.id}/assignments.json",
             params: { assignment: { name: "test assignment", points_possible: "5.3", grading_type: "points" },
                       authenticity_token: cookies["_csrf_token"] }
        expect(response).to be_successful
        expect(@course.assignments.count).to eq 1
      end

      it "does not allow replacing the authenticity token with api_key without basic auth" do
        post "/api/v1/courses/#{@course.id}/assignments.json?api_key=invalid",
             params: { assignment: { name: "test assignment", points_possible: "5.3", grading_type: "points" } }
        expect(response.response_code).to eq 422
      end
    end

    describe "basic authentication" do
      before :once do
        user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234")
        course_with_teacher(user: @user)
      end

      it "does not allow basic auth with api key" do
        get "/api/v1/courses.json?api_key=invalid",
            headers: { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials("test1@example.com", "test1234") }
        expect(response.response_code).to eq 401
      end
    end
  end

  describe "InstAccess tokens" do
    include_context "InstAccess setup"

    before :once do
      user_obj = user_with_pseudonym
      course_with_teacher(user: user_obj)
    end

    it "allows API access with a valid InstAccess token" do
      token = InstAccess::Token.for_user(user_uuid: @user.uuid, account_uuid: @user.account.uuid).to_unencrypted_token_string
      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer #{token}"
      }
      assert_status(200)
      expect(JSON.parse(response.body).size).to eq 1
    end

    it "allows API access for a masquerading user" do
      user = @user
      real_user = user_with_pseudonym
      token = InstAccess::Token.for_user(
        user_uuid: user.uuid,
        account_uuid: user.account.uuid,
        real_user_uuid: real_user.uuid,
        real_user_shard_id: real_user.shard.id
      ).to_unencrypted_token_string

      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer #{token}"
      }
      assert_status(200)
      expect(JSON.parse(response.body).size).to eq 1
      expect(assigns["current_user"]).to eq user
      expect(assigns["real_current_user"]).to eq real_user
    end

    it "errors if the InstAccess token is expired" do
      token = InstAccess::Token.for_user(user_uuid: @user.uuid, account_uuid: @user.account.uuid).to_unencrypted_token_string
      Timecop.travel(3601) do
        get "/api/v1/courses", headers: {
          "HTTP_AUTHORIZATION" => "Bearer #{token}"
        }
        assert_status(401)
        expect(response.body).to match(/Invalid access token/)
      end
    end

    it "requires an active pseudonym" do
      token = InstAccess::Token.for_user(user_uuid: @user.uuid, account_uuid: @user.account.uuid).to_unencrypted_token_string
      @user.pseudonym.destroy
      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer #{token}"
      }
      assert_status(401)
      expect(response.body).to match(/Invalid access token/)
    end
  end

  describe "services JWT" do
    include_context "JWT setup"

    before :once do
      user_params = {
        active_user: true,
        username: "test1@example.com",
        password: "test1234"
      }
      user_obj = user_with_pseudonym(user_params)
      course_with_teacher(user: user_obj)
    end

    def wrapped_jwt_from_service(payload = { sub: @user.global_id })
      services_jwt = CanvasSecurity::ServicesJwt.generate(payload, base64: false, symmetric: true)
      payload = {
        iss: "some other service",
        user_token: services_jwt
      }
      wrapped_jwt = Canvas::Security.create_jwt(payload, nil, fake_signing_secret)
      Canvas::Security.base64_encode(wrapped_jwt)
    end

    it "allows API access with a wrapped JWT" do
      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer #{wrapped_jwt_from_service}"
      }
      assert_status(200)
      expect(JSON.parse(response.body).size).to eq 1
    end

    it "allows access for a JWT masquerading user" do
      token = wrapped_jwt_from_service({
                                         sub: @user.global_id,
                                         masq_sub: User.first.global_id
                                       })
      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer #{token}"
      }
      assert_status(200)
      expect(JSON.parse(response.body).size).to eq 1
      expect(assigns["current_user"]).to eq @user
      expect(assigns["real_current_user"]).to eq User.first
    end

    it "errors if the JWT is expired" do
      expired_services_jwt = nil
      Timecop.travel(3.days.ago) do
        expired_services_jwt = wrapped_jwt_from_service
      end
      auth_header = { "HTTP_AUTHORIZATION" => "Bearer #{expired_services_jwt}" }
      get "/api/v1/courses", headers: auth_header
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
    end

    it "requires an active pseudonym" do
      CanvasPartman::PartitionManager.create(Auditors::ActiveRecord::PseudonymRecord).ensure_partitions
      @user.pseudonym.destroy
      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer #{wrapped_jwt_from_service}"
      }
      assert_status(401)
      expect(response.body).to match(/Invalid access token/)
    end

    it "falls through to checking access token for non-JWT but JWT-like strings" do
      get "/api/v1/courses", headers: {
        "HTTP_AUTHORIZATION" => "Bearer 1050~LvwezC5Dd3ZK9CR1lusJTRv24dN0263txia3KF3mU6pDjOv5PaoX8Jv4ikdcvoiy"
      }
      # this error message proves that it ended up throwing an AccessTokenError
      # rather than dying mid-jwt-parse. That can only happen if
      #  1) the JWT is good, but no user/pseudony associated with it
      #  2) load_pseudonym_from_access_token parsed it and decided nobody
      #      was associated with it.
      #  Therefore, this is valid proof that we're hitting the access_token loader
      #   because the token provided above is _not_ a valid JWT

      assert_status(401)
      expect(response.body).to match(/Invalid access token/)
    end
  end

  describe "access token" do
    before :once do
      user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234")
      course_with_teacher(user: @user)
      @token = @user.access_tokens.create!(developer_key: @key)
    end

    def check_used
      expect(@token.last_used_at).to be_nil
      yield
      expect(response).to be_successful
      expect(@token.reload.last_used_at).not_to be_nil
    end

    it "allows passing the access token in the query string" do
      check_used { get "/api/v1/courses?access_token=#{@token.full_token}" }
      expect(JSON.parse(response.body).size).to eq 1
    end

    it "doesn't allow usage of a suspended pseudonym" do
      @pseudonym.update!(workflow_state: "suspended")

      get "/api/v1/courses?access_token=#{@token.full_token}"
      expect(response).to have_http_status :unauthorized
    end

    it "allows passing the access token in the authorization header" do
      check_used { get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" } }
      expect(JSON.parse(response.body).size).to eq 1
    end

    it "allows passing the access token in the post body" do
      @me = @user
      Account.default.account_users.create!(user: @user)
      u2 = user_factory
      Account.default.pseudonyms.create!(unique_id: "user", user: u2)
      @user = @me
      check_used do
        post "/api/v1/accounts/#{Account.default.id}/admins", params: {
          "user_id" => u2.id,
          "access_token" => @token.full_token,
        }
      end
      expect(Account.default.reload.users).to include(u2)
    end

    it "errors if the access token is non-existent" do
      get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer blahblah" }
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
    end

    it "errors if the access token is revoked" do
      @token.update_attribute(:workflow_state, "deleted")
      get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" }
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
      json = JSON.parse(response.body)
      expect(json["errors"].first["message"]).to eq "Revoked access token."
    end

    it "errors if the access token is permanently expired" do
      @token.update_attribute(:permanent_expires_at, 1.hour.ago)
      get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" }
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
      json = JSON.parse(response.body)
      expect(json["errors"].first["message"]).to eq "Expired access token."
      expect(json["errors"].first["expired_at"]).to eq @token.permanent_expires_at.iso8601
    end

    it "errors if the developer key is inactive" do
      @token.developer_key.deactivate!
      get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" }
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
    end

    it "requires an active pseudonym for the access token user" do
      @user.pseudonym.destroy
      get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" }
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
      json = JSON.parse(response.body)
      expect(json["errors"].first["message"]).to eq "Invalid access token."
    end

    it "errors if no access token is given and authorization is required" do
      get "/api/v1/courses"
      assert_status(401)
      expect(response["WWW-Authenticate"]).to eq %(Bearer realm="canvas-lms")
      json = json_parse
      expect(json["errors"].first["message"]).to eq "user authorization required"
    end

    context "account access" do
      before :once do
        @account = Account.create!

        @sub_account1 = @account.sub_accounts.create!
        @sub_account2 = @account.sub_accounts.create!

        @not_sub_account = Account.create!
        @key = DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}", account: @account)
      end

      it "allows a token previously linked to a dev key same account to work" do
        enable_forgery_protection do
          enable_cache do
            user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234", account: @account)
            course_with_teacher(user: @user, account: @account)
            developer_key = DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}", account: @account)
            enable_developer_key_account_binding!(developer_key)
            @token = @user.access_tokens.create!(developer_key:)

            allow(LoadAccount).to receive(:default_domain_root_account).and_return(@account)
            check_used { get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" } }
            expect(JSON.parse(response.body).size).to eq 1
          end
        end
      end

      it "allows a token previously linked to a dev key allowed sub account to work" do
        enable_forgery_protection do
          enable_cache do
            user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234", account: @sub_account1)
            course_with_teacher(user: @user, account: @sub_account1)
            developer_key = DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}", account: @account)
            enable_developer_key_account_binding!(developer_key)
            @token = @user.access_tokens.create!(developer_key:)

            allow(LoadAccount).to receive(:default_domain_root_account).and_return(@account)
            check_used { get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" } }
            expect(JSON.parse(response.body).size).to eq 1
          end
        end
      end

      it "does not allow a token previously linked to a dev key on foreign account to work" do
        enable_forgery_protection do
          enable_cache do
            user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234", account: @account)
            course_with_teacher(user: @user, account: @account)
            developer_key = DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}", account: @not_sub_account)
            @token = @user.access_tokens.create!(developer_key:)

            allow(LoadAccount).to receive(:default_domain_root_account).and_return(@account)
            get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" }
            assert_status(401)
          end
        end
      end
    end

    context "sharding" do
      specs_require_sharding

      it "works for an access token from a different shard with the developer key on the default shard" do
        @shard1.activate do
          @account = Account.create!
          enable_default_developer_key!
          user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234", account: @account)
          course_with_teacher(user: @user, account: @account)
          @token = @user.access_tokens.create!(developer_key: DeveloperKey.default, purpose: "test")
          expect(@token.developer_key.shard).to be_default
        end
        allow(LoadAccount).to receive(:default_domain_root_account).and_return(@account)

        check_used { get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" } }
        expect(JSON.parse(response.body).size).to eq 1
      end

      it "does not work for an access token from the default shard with the developer key on the different shard" do
        @account = Account.create!
        user_with_pseudonym(active_user: true, username: "test1@example.com", password: "test1234", account: @account)
        course_with_teacher(user: @user, account: @account)

        @shard1.activate do
          # create the dev key on a different account
          account2 = Account.create!
          developer_key = DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}", account: account2)
          enable_developer_key_account_binding!(developer_key)
          @token = @user.access_tokens.create!(developer_key:)
          expect(@token.developer_key.shard).to be @shard1
        end

        allow(LoadAccount).to receive(:default_domain_root_account).and_return(@account)
        get "/api/v1/courses", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token.full_token}" }
        assert_status(401)
      end
    end
  end

  describe "as_user_id" do
    before :once do
      course_with_teacher(active_all: true)
      @course1 = @course
      course_with_student(user: @user, active_all: true)
      user_with_pseudonym(user: @student, username: "blah@example.com")
      @student_pseudonym = @pseudonym
      @course2 = @course
    end

    it "allows as_user_id" do
      account_admin_user(account: Account.site_admin)
      user_with_pseudonym(user: @user)

      json = api_call(:get,
                      "/api/v1/users/self/profile?as_user_id=#{@student.id}",
                      controller: "profile",
                      action: "settings",
                      user_id: "self",
                      format: "json",
                      as_user_id: @student.id.to_param)
      expect(assigns["current_user"]).to eq @student
      expect(assigns["current_pseudonym"]).to eq @student_pseudonym
      expect(assigns["real_current_user"]).to eq @user
      expect(assigns["real_current_pseudonym"]).to eq @pseudonym
      expect(json).to eq({
                           "id" => @student.id,
                           "name" => "User",
                           "short_name" => "User",
                           "sortable_name" => "User",
                           "login_id" => "blah@example.com",
                           "title" => nil,
                           "bio" => nil,
                           "pronunciation" => nil,
                           "primary_email" => "blah@example.com",
                           "sis_user_id" => nil,
                           "integration_id" => nil,
                           "time_zone" => "Etc/UTC",
                           "locale" => nil,
                           "effective_locale" => "en",
                           "k5_user" => false,
                           "use_classic_font_in_k5" => false
                         })

      # as_user_id is ignored if it's not allowed
      @user = @student
      user_with_pseudonym(user: @user, username: "nobody2@example.com")
      raw_api_call(:get,
                   "/api/v1/users/self/profile?as_user_id=#{@admin.id}",
                   controller: "profile",
                   action: "settings",
                   user_id: "self",
                   format: "json",
                   as_user_id: @admin.id.to_param)
      expect(assigns["current_user"]).to eq @student
      expect(assigns["real_current_user"]).to be_nil
      expect(json).to eq({
                           "id" => @student.id,
                           "name" => "User",
                           "short_name" => "User",
                           "sortable_name" => "User",
                           "login_id" => "blah@example.com",
                           "title" => nil,
                           "bio" => nil,
                           "pronunciation" => nil,
                           "primary_email" => "blah@example.com",
                           "sis_user_id" => nil,
                           "integration_id" => nil,
                           "time_zone" => "Etc/UTC",
                           "locale" => nil,
                           "effective_locale" => "en",
                           "k5_user" => false,
                           "use_classic_font_in_k5" => false
                         })

      # as_user_id is ignored if it's blank
      raw_api_call(:get,
                   "/api/v1/users/self/profile?as_user_id=",
                   controller: "profile",
                   action: "settings",
                   user_id: "self",
                   format: "json",
                   as_user_id: "")
      expect(assigns["current_user"]).to eq @student
      expect(assigns["real_current_user"]).to be_nil
      expect(json).to eq({
                           "id" => @student.id,
                           "name" => "User",
                           "short_name" => "User",
                           "sortable_name" => "User",
                           "login_id" => "blah@example.com",
                           "title" => nil,
                           "bio" => nil,
                           "pronunciation" => nil,
                           "primary_email" => "blah@example.com",
                           "sis_user_id" => nil,
                           "integration_id" => nil,
                           "time_zone" => "Etc/UTC",
                           "locale" => nil,
                           "effective_locale" => "en",
                           "k5_user" => false,
                           "use_classic_font_in_k5" => false
                         })
    end

    it "allows sis_user_id as an as_user_id" do
      account_admin_user(account: Account.site_admin)
      user_with_pseudonym(user: @user)
      @student_pseudonym.update_attribute(:sis_user_id, "1234")

      json = api_call(:get,
                      "/api/v1/users/self/profile?as_user_id=sis_user_id:#{@student.pseudonym.sis_user_id}",
                      controller: "profile",
                      action: "settings",
                      user_id: "self",
                      format: "json",
                      as_user_id: "sis_user_id:#{@student.pseudonym.sis_user_id.to_param}")
      expect(assigns["current_user"]).to eq @student
      expect(assigns["real_current_pseudonym"]).to eq @pseudonym
      expect(assigns["real_current_user"]).to eq @user
      expect(json).to eq({
                           "id" => @student.id,
                           "name" => "User",
                           "short_name" => "User",
                           "sortable_name" => "User",
                           "login_id" => "blah@example.com",
                           "sis_user_id" => "1234",
                           "integration_id" => nil,
                           "bio" => nil,
                           "pronunciation" => nil,
                           "title" => nil,
                           "primary_email" => "blah@example.com",
                           "time_zone" => "Etc/UTC",
                           "locale" => nil,
                           "effective_locale" => "en",
                           "k5_user" => false,
                           "use_classic_font_in_k5" => false
                         })
    end

    it "allows integration_id as an as_user_id" do
      account_admin_user(account: Account.site_admin)
      user_with_pseudonym(user: @user)
      @student_pseudonym.update_attribute(:integration_id, "1234")
      @student_pseudonym.update_attribute(:sis_user_id, "1234")

      json = api_call(:get,
                      "/api/v1/users/self/profile?as_user_id=sis_integration_id:#{@student.pseudonym.integration_id}",
                      controller: "profile",
                      action: "settings",
                      user_id: "self",
                      format: "json",
                      as_user_id: "sis_integration_id:#{@student.pseudonym.integration_id.to_param}")
      expect(assigns["current_user"]).to eq @student
      expect(assigns["real_current_pseudonym"]).to eq @pseudonym
      expect(assigns["real_current_user"]).to eq @user
      expect(json).to eq({
                           "id" => @student.id,
                           "name" => "User",
                           "short_name" => "User",
                           "sortable_name" => "User",
                           "login_id" => "blah@example.com",
                           "sis_user_id" => "1234",
                           "integration_id" => "1234",
                           "bio" => nil,
                           "pronunciation" => nil,
                           "title" => nil,
                           "primary_email" => "blah@example.com",
                           "time_zone" => "Etc/UTC",
                           "locale" => nil,
                           "effective_locale" => "en",
                           "k5_user" => false,
                           "use_classic_font_in_k5" => false
                         })
    end

    it "is not silent about an unknown as_user_id" do
      account_admin_user(account: Account.site_admin)
      user_with_pseudonym(user: @user)

      raw_api_call(:get,
                   "/api/v1/users/self/profile?as_user_id=sis_user_id:bogus",
                   controller: "profile",
                   action: "settings",
                   user_id: "self",
                   format: "json",
                   as_user_id: "sis_user_id:bogus")
      assert_status(401)
      expect(JSON.parse(response.body)).to eq({ "errors" => "Invalid as_user_id" })
    end

    it "does not allow non-admins to become other people" do
      account_admin_user(account: Account.site_admin)

      @user = @student
      raw_api_call(:get,
                   "/api/v1/users/self/profile?as_user_id=#{@admin.id}",
                   controller: "profile",
                   action: "settings",
                   user_id: "self",
                   format: "json",
                   as_user_id: @admin.id.to_param)
      assert_status(401)
      expect(JSON.parse(response.body)).to eq({ "errors" => "Invalid as_user_id" })
    end

    it "401s for a deleted user" do
      account_admin_user(account: Account.site_admin)
      deleted = user_with_pseudonym(active_all: true)
      deleted.destroy
      admin = @user
      user_with_pseudonym(user: admin)

      raw_api_call(:get,
                   "/api/v1/users/self/profile?as_user_id=#{deleted.id}",
                   controller: "profile",
                   action: "settings",
                   user_id: "self",
                   format: "json",
                   as_user_id: deleted.id.to_s)
      assert_status(401)
      expect(JSON.parse(response.body)).to eq({ "errors" => "Invalid as_user_id" })
    end

    it "includes the merged_into_user_id for a merged user" do
      from_user = user_with_pseudonym(active_all: true)
      to_user = user_with_pseudonym(active_all: true)
      UserMerge.from(from_user).into(to_user)

      account_admin_user(account: Account.site_admin)

      raw_api_call(:get,
                   "/api/v1/users/self/profile?as_user_id=#{from_user.id}",
                   controller: "profile",
                   action: "settings",
                   user_id: "self",
                   format: "json",
                   as_user_id: from_user.id.to_s)
      assert_status(401)
      expect(JSON.parse(response.body)).to eq({ "errors" => "Invalid as_user_id", "merged_into_user_id" => to_user.id })
    end
  end
end
