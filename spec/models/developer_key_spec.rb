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

require_relative "../lib/token_scopes/last_known_accepted_scopes"
require_relative "../lib/token_scopes/spec_helper"

describe DeveloperKey do
  let(:account) { Account.create! }

  let(:developer_key_saved) do
    DeveloperKey.create(
      name: "test",
      email: "test@test.com",
      account_id: account.id
    )
  end

  # Tests that use this key will run faster because they don't need to
  # save an account and a developer_key to the db
  let(:developer_key_not_saved) do
    DeveloperKey.new(name: "test")
  end

  describe "#find_cached" do
    it "raises error when not found, and caches that" do
      enable_cache do
        expect(DeveloperKey).to receive(:find_by).once.and_call_original
        expect { DeveloperKey.find_cached(0) }.to raise_error(ActiveRecord::RecordNotFound)
        # only calls the original once
        expect { DeveloperKey.find_cached(0) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end

  describe "site_admin" do
    subject { DeveloperKey.site_admin }

    let!(:site_admin_key) { DeveloperKey.create! }
    let!(:root_account_key) { DeveloperKey.create!(account: Account.default) }

    it { is_expected.to match_array [site_admin_key] }
  end

  describe "usable_in_context?" do
    let(:account) { account_model }
    let(:developer_key) { DeveloperKey.create!(account:) }

    shared_examples_for "a boolean indicating the key is usable in context" do
      subject { developer_key.usable_in_context?(context) }

      let(:context) { raise "set in examples" }

      context "when the key is usable and the binding is on" do
        before do
          developer_key.account_binding_for(account).update!(workflow_state: "on")
        end

        it { is_expected.to be true }
      end

      context "when the key is not usable" do
        before { developer_key.update!(workflow_state: "deleted") }

        it { is_expected.to be false }
      end

      context "when the binding is not on" do
        it { is_expected.to be false }
      end
    end

    context "when the context is an account" do
      it_behaves_like "a boolean indicating the key is usable in context" do
        let(:context) { account }
      end
    end

    context "when the context is a course" do
      it_behaves_like "a boolean indicating the key is usable in context" do
        let(:context) { course_model(account:) }
      end
    end
  end

  describe "callbacks" do
    it "de-duplicates the scope list" do
      key = DeveloperKey.create!(
        scopes: [
          "url:GET|/api/v1/courses/:course_id/quizzes",
          "url:GET|/api/v1/courses/:course_id/users",
          "url:GET|/api/v1/courses/:course_id/quizzes",
          "url:GET|/api/v1/courses/:course_id/users",
        ]
      )

      expect(key.scopes.sort).to eq [
        "url:GET|/api/v1/courses/:course_id/quizzes",
        "url:GET|/api/v1/courses/:course_id/users",
      ]
    end

    it "does validate scopes" do
      expect do
        DeveloperKey.create!(
          scopes: ["not_a_valid_scope"]
        )
      end.to raise_exception ActiveRecord::RecordInvalid
    end

    it "rejects changes to routes.rb if it would break an existing scope" do
      all_routes = Set.new(TokenScopes.api_routes.pluck(:verb, :path))

      # Stubbing CanvasRails::Application may affect the routes only if it is the first spec
      # to run and therefore has the potential to make specs flaky.
      stub_const("CanvasRails::Application", TokenScopesHelper::SpecHelper::MockCanvasRails::Application)

      modified_scopes = TokenScopesHelper::SpecHelper.last_known_accepted_scopes.reject do |scope|
        all_routes.include? scope
      end

      error_message = <<~TEXT
        These routes are used by developer key scopes, and have been changed:
        #{modified_scopes.map { |scope| "- #{scope[0]}: #{scope[1]}" }.join("\n")}

        If these routes must be changed, it will require a data fixup to change
        the scope attribute of any developer keys that refer to those routes.
        The list of API routes used by developer keys can be changed in
        spec/lib/token_scopes/last_known_scopes.yml.
      TEXT
      expect(modified_scopes).to be_empty, error_message
    end

    it "ensures that newly added routes are included in the known scopes list" do
      newly_added_routes = Set.new(TokenScopes.api_routes.pluck(:verb, :path)).reject do |route|
        TokenScopesHelper::SpecHelper.last_known_accepted_scopes.include? route
      end

      error_message = <<~TEXT
        These routes have been added by your commit, and need to be included
        in spec/lib/token_scopes/last_known_accepted_scopes.rb.
        #{newly_added_routes.map { |scope| "- #{scope[0]}: #{scope[1]}" }.join("\n")}

        This allows us to keep track of which API routes can be specified on a
        developer key, so that we can avoid making breaking changes to those
        API routes later.
      TEXT

      expect(newly_added_routes).to be_empty, error_message
    end

    it "ensures scopes are sorted" do
      error_message = <<~TEXT
        The scopes in spec/lib/token_scopes/last_known_accepted_scopes.rb are not sorted.

        Please sort them by path and then by verb.
      TEXT

      scopes = TokenScopesHelper::SpecHelper.last_known_accepted_scopes
      expect(scopes).to eql(scopes.sort_by { |s| [s[1], s[0]] }), error_message
    end

    context "with scoped API tokens" do
      let(:valid_scopes) do
        %w[url:GET|/api/v1/courses/:course_id/quizzes url:GET|/api/v1/courses/:id]
      end

      describe "after_update" do
        let(:user) { user_model }
        let(:developer_key_with_scopes) do
          DeveloperKey.create!(scopes: valid_scopes, require_scopes: true, name: "provisioning", account:)
        end
        let(:access_token) { user.access_tokens.create!(developer_key: developer_key_with_scopes) }
        before { access_token }

        it "deletes its associated access tokens if scopes are removed" do
          developer_key_with_scopes.update!(scopes: [valid_scopes.first])
          expect(developer_key_with_scopes.access_tokens).to be_empty
        end

        it "does not delete its associated access tokens if scopes are not changed" do
          developer_key_with_scopes.update!(email: "test@test.com")
          expect(developer_key_with_scopes.access_tokens).to match_array [access_token]
        end

        it "does not delete its associated access tokens if a new scope was added" do
          developer_key_with_scopes.update!(scopes: valid_scopes + ["url:PUT|/api/v1/courses/:course_id/quizzes/:id"])
          expect(developer_key_with_scopes.access_tokens).to match_array [access_token]
        end
      end

      it "raises an error if scopes contain invalid scopes" do
        expect do
          DeveloperKey.create!(
            scopes: ["not_a_valid_scope"]
          )
        end.to raise_exception("Validation failed: Scopes cannot contain not_a_valid_scope")
      end

      it "does not raise an error if all scopes are valid scopes" do
        expect do
          DeveloperKey.create!(
            scopes: valid_scopes
          )
        end.not_to raise_exception
      end
    end

    describe "after_save" do
      describe "set_root_account" do
        context "when account is site admin" do
          subject { developer_key_not_saved.root_account }

          let(:account) { nil }

          before { developer_key_not_saved.update!(account:) }

          it { is_expected.to eq Account.site_admin }
        end

        context "when account is root account" do
          let(:account) { account_model }

          it "set root account equal to account" do
            expect(developer_key_not_saved.root_account).to be_nil
            developer_key_not_saved.account = account
            developer_key_not_saved.save!
            expect(developer_key_not_saved.root_account).to eq account
          end
        end
      end
    end
  end

  describe "destroy" do
    subject { developer_key.destroy }

    let_once(:account) { account_model }
    let_once(:developer_key) { developer_key_model(account:) }

    it "marks the key as deleted" do
      subject
      expect(developer_key.reload).to be_deleted
    end
  end

  describe "associations" do
    let(:developer_key_account_binding) { developer_key_saved.developer_key_account_bindings.first }

    it "destroys developer key account bindings when destroyed" do
      binding_id = developer_key_account_binding.id
      developer_key_saved.destroy_permanently!
      expect(DeveloperKeyAccountBinding.find_by(id: binding_id)).to be_deleted
    end
  end

  describe "#account_binding_for" do
    let(:site_admin_key) { DeveloperKey.create!(account: nil) }
    let(:root_account_key) { DeveloperKey.create!(account: root_account) }
    let(:root_account) { account_model }

    context "when account passed is nil" do
      it "returns nil" do
        expect(site_admin_key.account_binding_for(nil)).to be_nil
        expect(root_account_key.account_binding_for(nil)).to be_nil
      end
    end

    context "when site admin" do
      context 'when binding state is "allow"' do
        before do
          site_admin_key.developer_key_account_bindings.create!(
            account: root_account, workflow_state: "allow"
          )
        end

        it "finds the site admin binding when requesting site admin account" do
          binding = site_admin_key.account_binding_for(Account.site_admin)
          expect(binding.account).to eq Account.site_admin
        end

        it "finds the root account binding when requesting root account" do
          site_admin_key.developer_key_account_bindings.first.update!(workflow_state: "allow")
          binding = site_admin_key.account_binding_for(root_account)
          expect(binding.account).to eq root_account
        end
      end

      context 'when binding state is "on" or "off"' do
        before do
          site_admin_key.developer_key_account_bindings.create!(account: root_account, workflow_state: "on")
          sa_binding = site_admin_key.developer_key_account_bindings.find_by(account: Account.site_admin)
          sa_binding.update!(workflow_state: "off")
        end

        it "finds the site admin binding when requesting site admin account" do
          binding = site_admin_key.account_binding_for(Account.site_admin)
          expect(binding.account).to eq Account.site_admin
        end

        it "finds the site admin binding when requesting root account" do
          binding = site_admin_key.account_binding_for(root_account)
          expect(binding.account).to eq Account.site_admin
        end
      end
    end

    context "when not site admin" do
      context 'when binding state is "allow"' do
        it "finds the root account binding when requesting root account" do
          binding = root_account_key.account_binding_for(root_account)
          expect(binding.account).to eq root_account
        end
      end

      context 'when binding state is "on" or "off"' do
        before do
          root_account_key.developer_key_account_bindings.create!(account: Account.site_admin, workflow_state: "on")
          ra_binding = root_account_key.developer_key_account_bindings.find_by(account: root_account)
          ra_binding.update!(workflow_state: "off")
        end

        it "finds the site admin binding when requesting site admin account" do
          binding = root_account_key.account_binding_for(Account.site_admin)
          expect(binding.account).to eq Account.site_admin
        end

        it "finds the root account binding when requesting root account" do
          binding = root_account_key.account_binding_for(root_account)
          expect(binding.account).to eq root_account
        end
      end
    end

    context "sharding" do
      specs_require_sharding

      let(:root_account_shard) { @shard1 }
      let(:root_account) { root_account_shard.activate { account_model } }
      let(:sa_developer_key) { Account.site_admin.shard.activate { DeveloperKey.create!(name: "SA Key") } }
      let(:root_account_binding) do
        root_account_shard.activate do
          DeveloperKeyAccountBinding.create!(
            account_id: root_account.id,
            developer_key_id: sa_developer_key.global_id
          )
        end
      end
      let(:sa_account_binding) { sa_developer_key.developer_key_account_bindings.find_by(account: Account.site_admin) }

      context "when the developer key and account are on different, non site-admin shards" do
        it "doesn't return a binding for an account with the same local ID on a different shard" do
          expect(root_account.shard.id).not_to eq(@shard2.id)
          @shard2.activate do
            account = Account.find_by(id: root_account.local_id)
            account ||= Account.create!(id: root_account.local_id)
            shard2_developer_key = DeveloperKey.create!(name: "Shard 2 Key", account_id: account.id)
            expect(shard2_developer_key.account_binding_for(account)).not_to be_nil
            expect(shard2_developer_key.account_binding_for(root_account)).to be_nil
          end
        end
      end

      context "when the developer key and account are on different shards" do
        it "doesn't return a binding for an developer key with the same local ID on a different shard" do
          root_account2 = @shard2.activate { account_model }
          developer_key = root_account_shard.activate do
            DeveloperKey.create!(account: root_account)
          end

          @shard2.activate do
            dk2 = DeveloperKey.create!(account: root_account2, id: developer_key.local_id)
            DeveloperKeyAccountBinding.find_or_initialize_by(
              account: root_account2, developer_key: dk2
            ).update(workflow_state: :on)
            expect(developer_key.account_binding_for(root_account2)).to be_nil
          end
          expect(developer_key.account_binding_for(root_account2)).to be_nil

          root_account_shard.activate do
            # specifically, this one will fail if we look up by developer key id (local id on that shard)
            expect(developer_key.account_binding_for(root_account2)).to be_nil
          end
        end
      end

      context "when developer key binding is on the site admin shard" do
        it 'finds the site admin binding if it is set to "on"' do
          root_account_binding.update!(workflow_state: "on")
          sa_account_binding.update!(workflow_state: "off")
          binding = root_account_shard.activate { sa_developer_key.account_binding_for(root_account) }
          expect(binding.account).to eq Account.site_admin
        end

        it 'finds the site admin binding if it is set to "off"' do
          root_account_binding.update!(workflow_state: "off")
          sa_account_binding.update!(workflow_state: "on")
          binding = root_account_shard.activate { sa_developer_key.account_binding_for(root_account) }
          expect(binding.account).to eq Account.site_admin
        end

        it 'finds the root account binding if site admin binding is set to "allow"' do
          root_account_binding.update!(workflow_state: "on")
          sa_account_binding.update!(workflow_state: "allow")
          binding = root_account_shard.activate { sa_developer_key.account_binding_for(root_account) }
          expect(binding.account).to eq root_account
        end
      end
    end
  end

  describe "default" do
    context "when create_if_missing: false is passed" do
      before do
        allow(DeveloperKey).to receive(:get_special_key) do |*args, **kwargs|
          DeveloperKey.original_get_special_key(*args, **kwargs)
        end
      end

      it "does not create a key" do
        DeveloperKey.delete_all
        expect(DeveloperKey.count).to eq 0
        DeveloperKey.default(create_if_missing: false)
        expect(DeveloperKey.count).to eq 0
      end

      it "finds existing keys" do
        expect(DeveloperKey.default).not_to be_nil
        expect(DeveloperKey.default(create_if_missing: false)).not_to be_nil
      end
    end

    context "sharding" do
      specs_require_sharding

      it "always creates the default key on the default shard" do
        @shard1.activate do
          expect(DeveloperKey.default.shard).to be_default
        end
      end

      it "uses integer special keys properly because the query does not like strings" do
        # this test mirrors what happens in production when retrieving keys, but does not test it
        # directly because there's a short circuit clause in 'get_special_key' that pops out with a
        # different finder because of the transactions-in-test issue. this confirms that setting
        # a key id does not translate it to a string and therefore can be used with 'where(id: key_id)'
        # safely

        Setting.set("rspec_developer_key_id", developer_key_saved.id)
        key_id = Setting.get("rspec_developer_key_id", nil)
        expect(DeveloperKey.where(id: key_id).first).to eq(developer_key_saved)
      end
    end
  end

  it "returns the last_used_at value for a key" do
    expect(developer_key_saved.last_used_at).to be_nil
    at = AccessToken.create!(user: user_model, developer_key: developer_key_saved)
    at.used!
    expect(developer_key_saved.last_used_at).not_to be_nil
  end

  context "Account scoped keys" do
    shared_examples "authorized_for_account?" do
      it "allows access to its own account" do
        expect(@key.authorized_for_account?(Account.find(@account.id))).to be true
      end

      it "does not allow access to a foreign account" do
        expect(@key.authorized_for_account?(@not_sub_account)).to be false
      end

      it "allows access if the account is in its account chain" do
        sub_account = Account.create!(parent_account: @account)
        expect(@key.authorized_for_account?(sub_account)).to be true
      end
    end

    context "with sharding" do
      specs_require_sharding

      before :once do
        @account = Account.create!

        @not_sub_account = Account.create!
        @key = DeveloperKey.create!(account: @account)
        enable_developer_key_account_binding!(@key)
      end

      it_behaves_like "authorized_for_account?"

      describe "#access_token_count" do
        let_once(:developer_key) do
          @shard1.activate { DeveloperKey.create!(account: account_model, name: "dk") }
        end

        it "returns the correct count of access_tokens" do
          expect(developer_key.access_token_count).to eq 0

          AccessToken.create!(user: user_model, developer_key:)
          AccessToken.create!(user: user_model, developer_key:)
          AccessToken.create!(user: user_model, developer_key:)

          expect(developer_key.reload.access_token_count).to eq 3
        end
      end
    end

    context "without sharding" do
      before :once do
        @account = Account.create!

        @not_sub_account = Account.create!
        @key = DeveloperKey.create!(account: @account)
        enable_developer_key_account_binding!(@key)
      end

      it_behaves_like "authorized_for_account?"
    end
  end

  it "doesn't allow the default key to be deleted" do
    expect { DeveloperKey.default.destroy }.to raise_error "Please don't turn off the default developer key"
    expect { DeveloperKey.default.deactivate }.to raise_error "Please never delete the default developer key"
  end
end
