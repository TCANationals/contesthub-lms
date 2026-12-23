# frozen_string_literal: true

#
# Copyright (C) 2018 - present Instructure, Inc.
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

describe Csp do

  describe "account setting inheritance" do
    before :once do
      @root = Account.create!
      @sub1 = @root.sub_accounts.create!
      @sub2 = @sub1.sub_accounts.create!
      @accounts = [@root, @sub1, @sub2]
    end

    it "is not enabled by default" do
      @accounts.each { |a| expect(a.csp_enabled?).to be false }
    end

    it "inherits settings" do
      @root.enable_csp!
      @accounts.each do |a|
        expect(a.reload.csp_enabled?).to be true
        expect(a.csp_account_id).to eq @root.global_id
      end
    end

    it "overrides inherited settings if explicitly set down the chain" do
      @root.enable_csp!
      @sub1.disable_csp!
      expect(@sub2.reload.csp_enabled?).to be false
    end

    it "does not override inherited settings if explicitly set down the chain but locked" do
      @root.enable_csp!
      @sub1.disable_csp!
      @root.lock_csp!
      @accounts.each do |a|
        expect(a.reload.csp_enabled?).to be true
        expect(a.csp_account_id).to eq @root.global_id
      end
    end

    it "caches" do
      expect_any_instantiation_of(@sub1).to receive(:calculate_inherited_setting).once
      enable_cache do
        @sub1.csp_enabled?
        Account.find(@sub1.id).csp_enabled?
      end
    end

    it "invalidates caches on changes" do
      enable_cache do
        expect(@sub2.csp_enabled?).to be false
        @root.enable_csp!
        run_jobs
        expect(Account.find(@sub2.id).csp_enabled?).to be true
      end
    end

    it "invalidates caches on lock changes" do
      @root.enable_csp!
      @sub1.disable_csp!
      @root.lock_csp!
      enable_cache do
        expect(@sub2.csp_enabled?).to be true
        @root.unlock_csp!
        run_jobs
        expect(Account.find(@sub2.id).csp_enabled?).to be false
      end
    end
  end

  describe "course setting" do
    before :once do
      @root = Account.create!
      @sub = @root.sub_accounts.create!
      @course = @sub.courses.create!
    end

    it "bies disabled by default" do
      expect(@course.csp_enabled?).to be false
    end

    it "inherits from account" do
      @root.enable_csp!
      expect(@course.reload.csp_enabled?).to be true
    end

    it "is disabled if set on course" do
      @root.enable_csp!
      @course.csp_disabled = true
      @course.save!
      expect(@course.reload.csp_enabled?).to be false
    end

    it "does not allow overriding if locked by account" do
      @root.enable_csp!
      @course.csp_disabled = true
      @course.save!
      @root.lock_csp!
      expect(@course.reload.csp_enabled?).to be true
      expect(@course.csp_locked?).to be true
    end
  end

  describe "domain whitelist" do
    before :once do
      @root = Account.create!
      @root.enable_csp!
      @sub = @root.sub_accounts.create!
    end

    it "add,s remove and reactivate domains" do
      domain = "example.com"

      @root.add_domain!(domain)
      record = @root.reload.csp_domains.first
      expect(record.domain).to eq domain
      expect(record).to be_active

      @root.remove_domain!(domain)
      expect(record.reload).to be_deleted

      @root.add_domain!(domain)
      expect(record.reload).to be_active
    end

    it "caches" do
      enable_cache do
        domain = "example.com"
        expect(Csp::Domain).to receive(:domains_for_account).with(@root.global_id).and_return([domain]).once
        expect(@sub.csp_whitelisted_domains(include_files: false)).to eq [domain]
        expect(Account.find(@sub.id).csp_whitelisted_domains(include_files: false)).to eq [domain]
      end
    end

    it "invalidates the cache after saving" do
      enable_cache do
        domain1 = "blah.example.com"
        domain2 = "bloo.example.com"

        @root.enable_csp!
        @root.add_domain!(domain1)
        @sub = @root.sub_accounts.create!
        expect(@sub.csp_whitelisted_domains(include_files: false)).to eq [domain1]

        @root.add_domain!(domain2)
        expect(@sub.csp_whitelisted_domains(include_files: false)).to match_array([domain1, domain2])

        @root.remove_domain!(domain1)
        expect(@sub.csp_whitelisted_domains(include_files: false)).to match_array([domain2])
      end
    end

    it "includes the global whitelist Setting" do
      allow(Setting).to receive(:get).with("csp.global_whitelist", "").and_return("some-domain.com,another.net, a-third.io")
      expect(@sub.csp_whitelisted_domains(include_files: false)).to match_array(["some-domain.com", "another.net", "a-third.io"])
    end
  end

  describe "course-level domain list" do
    before :once do
      @root = Account.create!
      @root.enable_csp!
      @sub = @root.sub_accounts.create!
      @course = @sub.courses.create!
    end

    it "inherits allowed domains from the account" do
      @root.add_domain!("example1.com")
      expect(@course.csp_whitelisted_domains(include_files: false)).to eq(["example1.com"])
    end
  end
end
