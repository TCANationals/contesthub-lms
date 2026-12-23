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

describe Group do
  before :once do
    course_model
    group_model(context: @course)
  end

  context "validation" do
    it "creates a new instance given valid attributes" do
      group_model
    end
  end

  it "delegates time_zone through to its context" do
    zone = ActiveSupport::TimeZone["America/Denver"]
    @course.time_zone = zone
    expect(@group.time_zone.to_s).to match(/Mountain Time/)
  end

  it "identifies a group as active correctly" do
    course_with_student(active_all: true)
    group_model(context: @course)
    @group.add_user(@student)
    expect(@group.inactive?).to be false
  end

  it "identifies a destroyed course as not active" do
    course_with_student(active_all: true)
    group_model(context: @course)
    @group.add_user(@student)
    @course.destroy!
    expect(@group.inactive?).to be true
  end

  it "identifies a concluded course as not active" do
    course_with_student(active_all: true)
    group_model(context: @course)
    @group.add_user(@student)
    @course.complete!
    expect(@group.inactive?).to be true
  end

  it "identifies an account group as not active correctly" do
    @account = account_model
    group_model(context: @account)
    @group.context.destroy
    expect(@group.inactive?).to be true
  end

  it "identifies an account group as active" do
    @account = account_model
    group_model(context: @account)
    expect(@group.inactive?).to be false
  end

  it "sets the root_account_id for GroupMemberships when bulk adding users" do
    @account = account_model
    group_model(context: @account)
    @group.bulk_add_users_to_group([user_model])
    @group.group_memberships.each do |gm|
      expect(gm.root_account_id).not_to be_nil
    end
  end

  describe "#grading_standard_or_default" do
    context "when the Group belongs to a Course" do
      it "returns the grading scheme being used by the course, if one exists" do
        standard = grading_standard_for(@course)
        @course.update!(grading_standard: standard)
        expect(@group.grading_standard_or_default).to be standard
      end

      it "returns the Canvas default grading scheme if the course is not using a grading scheme" do
        expect(@group.grading_standard_or_default.data).to eq GradingStandard.default_grading_standard
      end
    end

    context "Group belonging to an Account" do
      it "returns the Canvas default grading scheme" do
        group = group_model(context: Account.default)
        expect(group.grading_standard_or_default.data).to eq GradingStandard.default_grading_standard
      end
    end
  end

  describe "#peer_groups" do
    it "finds all peer groups" do
      context = course_model
      group_category = context.group_categories.create(name: "worldCup")
      other_category = context.group_categories.create(name: "other category")
      group1 = Group.create!(name: "group1", group_category:, context:)
      group2 = Group.create!(name: "group2", group_category:, context:)
      group3 = Group.create!(name: "group3", group_category:, context:)
      group4 = Group.create!(name: "group4", group_category: other_category, context:)
      expect(group1.peer_groups.length).to eq 2
      expect(group1.peer_groups).to include(group2)
      expect(group1.peer_groups).to include(group3)
      expect(group1.peer_groups).not_to include(group1)
      expect(group1.peer_groups).not_to include(group4)
    end
  end

  context "add_user" do
    it "is able to add a person to the group" do
      user_model
      pseudonym_model(user_id: @user.id)
      @group.add_user(@user)
      expect(@group.users).to include(@user)
    end

    it "is not able to add a person to the group twice" do
      user_model
      pseudonym_model(user_id: @user.id)
      @group.add_user(@user)
      expect(@group.users).to include(@user)
      expect(@group.users.count).to eq 1
      @group.add_user(@user)
      @group.reload
      expect(@group.users).to include(@user)
      expect(@group.users.count).to eq 1
    end

    it "removes that user from peer groups" do
      context = course_model
      group_category = context.group_categories.create!(name: "worldCup")
      group1 = Group.create!(name: "group1", group_category:, context:)
      group2 = Group.create!(name: "group2", group_category:, context:)
      user_model
      pseudonym_model(user_id: @user.id)
      group1.add_user(@user)
      expect(group1.users).to include(@user)

      group2.add_user(@user)
      expect(group2.users).to include(@user)
      group1.reload
      expect(group1.users).not_to include(@user)
    end
  end

  it "grants manage permissions for associated objects to group managers" do
    e = course_with_teacher(active_course: true)
    course = e.context
    teacher = e.user
    group = course.groups.create
    expect(course.grants_right?(teacher, :manage_groups_add)).to be_truthy
    expect(course.grants_right?(teacher, :manage_groups_manage)).to be_truthy
    expect(course.grants_right?(teacher, :manage_groups_delete)).to be_truthy
    expect(group.grants_right?(teacher, :manage_files_add)).to be_truthy
    expect(group.grants_right?(teacher, :manage_files_edit)).to be_truthy
    expect(group.grants_right?(teacher, :manage_files_delete)).to be_truthy
    attachment = group.attachments.build
    expect(attachment.grants_right?(teacher, :create)).to be_truthy
  end

  it "does not allow a concluded student to participate" do
    course_with_student(active_all: true)
    group = @course.groups.create
    group.add_user(@student)

    @student.enrollments.first.conclude
    expect(group.grants_right?(@student, :participate)).to be_falsey
  end

  it "limits file uploads and roster access to team members and staff" do
    course_with_student(active_all: true)
    group = @course.groups.create!
    expect(group.grants_right?(@student, :read_roster)).to be_falsey
    expect(group.attachments.build.grants_right?(@student, :create)).to be_falsey

    group.add_user(@student)
    expect(group.grants_right?(@student, :read_roster)).to be_truthy
    expect(group.attachments.build.grants_right?(@student, :create)).to be_truthy
    expect(group.grants_any_right?(@student, :manage, :update, :create, :delete)).to be_falsey
  end

  describe "root account" do
    it "gets the root account assigned" do
      course_with_teacher
      group = @course.groups.create!
      expect(group.account).to eq Account.default
      expect(group.root_account).to eq Account.default

      new_root_acct = account_model
      new_sub_acct = new_root_acct.sub_accounts.create!(name: "sub acct")
      group.context = new_sub_acct
      group.save!
      expect(group.account).to eq new_sub_acct
      expect(group.root_account).to eq new_root_acct
    end
  end

  describe "#full?" do
    it "returns true when category group_limit has been met" do
      @group.group_category = @course.group_categories.build(name: "foo", group_limit: 1)
      @group.add_user user_model, "accepted"
      @group.association(:participating_users).reset
      expect(@group).to be_full
    end

    it "returns true when max_membership has been met" do
      @group.group_category = @course.group_categories.build(name: "foo", group_limit: 0)
      @group.max_membership = 1
      @group.add_user user_model, "accepted"
      @group.association(:participating_users).reset
      expect(@group).to be_full
    end

    it "returns false when max_membership has not been met" do
      @group.group_category = @course.group_categories.build(name: "foo", group_limit: 0)
      @group.max_membership = 2
      @group.add_user user_model, "accepted"
      @group.association(:participating_users).reset
      expect(@group).not_to be_full
    end

    it "returns false when category group_limit has not been met" do
      # no category
      expect(@group).not_to be_full
      # not full
      @group.group_category = @course.group_categories.build(name: "foo", group_limit: 2)
      @group.add_user user_model, "accepted"
      @group.association(:participating_users).reset
      expect(@group).not_to be_full
    end
  end

  context "has_member?" do
    it "only recognizes active members" do
      user = user_model
      membership = @group.add_user(user)
      expect(@group.has_member?(user)).to be_truthy
      membership.destroy
      expect(@group.reload.has_member?(user)).to be_falsey
    end
  end

  it "defaults to a regular category unless a category is specified" do
    course_with_teacher
    group = @course.groups.create!
    expect(group.group_category.context).to eq @course
    expect(group.group_category.role).to be_nil
    expect(@course.groups.create!.group_category).to eq group.group_category

    group_category = @course.group_categories.create(name: "random category")
    group = @course.groups.create(group_category:)
    expect(group.group_category).to eq group_category
  end

  it "as_json should include group_category" do
    course_factory
    gc = group_category(name: "Something")
    group = Group.create(group_category: gc)
    hash = group.as_json
    expect(hash["group"]["group_category"]).to eq "Something"
  end

  describe ".ids_hidden_by_section_restriction" do
    before :once do
      course_with_teacher(active_all: true)
      @section1 = @course.default_section
      @section2 = @course.course_sections.create!
    end

    it "hides a group whose members are only in a different section" do
      viewer = @section1.enroll_user(user_model, "StudentEnrollment").user
      other = @section2.enroll_user(user_model, "StudentEnrollment").user
      group = @course.groups.create!
      group.add_user(other)

      hidden = Group.ids_hidden_by_section_restriction([group.id], viewer, @course)
      expect(hidden).to include(group.id)
    end

    it "never hides a group the user is a member of" do
      viewer = @section1.enroll_user(user_model, "StudentEnrollment").user
      other = @section2.enroll_user(user_model, "StudentEnrollment").user
      group = @course.groups.create!
      group.add_user(other)
      group.add_user(viewer)

      hidden = Group.ids_hidden_by_section_restriction([group.id], viewer, @course)
      expect(hidden).not_to include(group.id)
    end

    it "does not hide an empty group" do
      viewer = @section1.enroll_user(user_model, "StudentEnrollment").user
      group = @course.groups.create!

      hidden = Group.ids_hidden_by_section_restriction([group.id], viewer, @course)
      expect(hidden).not_to include(group.id)
    end

    it "does not hide a group with members in the same section" do
      viewer = @section1.enroll_user(user_model, "StudentEnrollment").user
      same_section = @section1.enroll_user(user_model, "StudentEnrollment").user
      group = @course.groups.create!
      group.add_user(same_section)

      hidden = Group.ids_hidden_by_section_restriction([group.id], viewer, @course)
      expect(hidden).not_to include(group.id)
    end

    it "returns an empty Set for empty input" do
      viewer = @section1.enroll_user(user_model, "StudentEnrollment").user

      hidden = Group.ids_hidden_by_section_restriction([], viewer, @course)
      expect(hidden).to eq(Set.new)
    end

    it "does not hide a group when the viewer shares a section via a second enrollment" do
      viewer = user_model
      @course.enroll_user(viewer, "StudentEnrollment", section: @section1, enrollment_state: "active")
      @course.enroll_user(viewer, "StudentEnrollment", section: @section2, enrollment_state: "active", allow_multiple_enrollments: true)
      other = @section2.enroll_user(user_model, "StudentEnrollment").user
      group = @course.groups.create!
      group.add_user(other)

      hidden = Group.ids_hidden_by_section_restriction([group.id], viewer, @course)
      expect(hidden).not_to include(group.id)
    end

    it "excludes members with inactive enrollments from the section check" do
      viewer = @section1.enroll_user(user_model, "StudentEnrollment").user
      other = @section1.enroll_user(user_model, "StudentEnrollment").user
      group = @course.groups.create!
      group.add_user(other)
      Enrollment.where(user_id: other.id, course_id: @course.id).update_all(workflow_state: "inactive")

      hidden = Group.ids_hidden_by_section_restriction([group.id], viewer, @course)
      expect(hidden).not_to include(group.id)
    end
  end

  describe "quota" do
    it "defaults to Group.default_storage_quota" do
      expect(@group.quota).to eq Group.default_storage_quota
    end

    it "is overridden by the account's default_group_storage_quota" do
      a = @group.account
      a.default_group_storage_quota = 10.decimal_megabytes
      a.save!

      @group.reload
      expect(@group.quota).to eq 10.decimal_megabytes
    end

    it "inherits from a parent account's default_group_storage_quota" do
      enable_cache do
        account = account_model
        subaccount = account.sub_accounts.create!

        account.default_group_storage_quota = 10.decimal_megabytes
        account.save!

        course_factory(account: subaccount)
        @group = group(group_context: @course)

        expect(@group.quota).to eq 10.decimal_megabytes

        # should reload
        account.default_group_storage_quota = 20.decimal_megabytes
        account.save!
        run_jobs
        @group = Group.find(@group.id)

        expect(@group.quota).to eq 20.decimal_megabytes
      end
    end
  end

  describe "#update_max_membership_from_group_category" do
    it "sets max_membership if there is a group category" do
      @group.group_category = @course.group_categories.build(name: "foo")
      @group.group_category.group_limit = 1
      @group.update_max_membership_from_group_category
      expect(@group.max_membership).to eq 1
    end

    it "does nothing if there is no group category" do
      expect(@group.max_membership).to be_nil
      @group.update_max_membership_from_group_category
      expect(@group.max_membership).to be_nil
    end
  end

  describe "#destroy" do
    before :once do
      @gc = GroupCategory.create! name: "groups", course: @course
      @group = @gc.groups.create! name: "group1", context: @course
    end

    it "softs delete" do
      expect(@group.deleted_at).to be_nil
      @group.destroy
      expect(@group.deleted_at).not_to be_nil
    end

    it "does not delete memberships" do
      student_in_course active_all: true
      @group.users << @student
      @group.save!

      expect(@group.users).to eq [@student]
      @group.destroy
      expect(@group.users.reload).to eq [@student]
    end
  end

  describe "includes_user?" do
    before do
      user_model
      pseudonym_model(user_id: @user.id)
    end

    it "returns true if a user is in the group" do
      @group.add_user(@user)
      expect(@group.includes_user?(@user)).to be_truthy
    end

    it "returns false if the user is not in the group" do
      expect(@group.includes_user?(@user)).to be_falsey
    end

    it "returns false if no user object is given" do
      expect(@group.includes_user?(nil)).to be_falsey
    end

    it "returns false if an unsaved user is given" do
      @user = User.new
      expect(@group.includes_user?(@user)).to be_falsey
    end
  end

  describe "#favorite_for_user?" do
    before do
      context = course_model
      @group_fave = Group.create!(name: "group1", context:)
      @group_not_fave = Group.create!(name: "group2", context:)
      @group_fave.add_user(@user)
      @group_not_fave.add_user(@user)
      @user.favorites.build(context: @group_fave)
      @user.save
    end

    it "returns true if a user has a course set as a favorite" do
      expect(@group_fave.favorite_for_user?(@user)).to be(true)
    end

    it "returns false if a user has not set a group to be a favorite" do
      expect(@group_not_fave.favorite_for_user?(@user)).to be(false)
    end
  end

  describe "submissions_folder" do
    it "creates the root submissions folder on demand" do
      f = @group.submissions_folder
      expect(@group.submissions_folders.where(parent_folder_id: Folder.root_folders(@group).first, name: "Submissions").first).to eq f
    end

    it "finds the existing root submissions folder" do
      f = @group.folders.build
      f.parent_folder_id = Folder.root_folders(@group).first
      f.name = "blah"
      f.submission_context_code = "root"
      f.save!
      expect(@group.submissions_folder).to eq f
    end
  end

  describe "participating_users_in_context" do
    before :once do
      context = course_model
      @group = Group.create(name: "group1", context:)
      @group.add_user(@user)
      @user.enrollments.first.deactivate
    end

    it "filter inactive users if requested" do
      users = @group.participating_users_in_context
      expect(users.length).to eq 0
    end

    it "don't filter inactive users if not requested" do
      users = @group.participating_users_in_context(include_inactive_users: true)
      expect(users.length).to eq 1
      expect(users.first.id).to eq @user.id
    end

    it "includes pending_active students when course has not started yet" do
      course_with_student(active_all: true)
      @course.start_at = 1.week.from_now
      @course.conclude_at = 2.weeks.from_now
      @course.restrict_enrollments_to_course_dates = true
      @course.save!

      group = @course.groups.create(name: "test_group")
      group.add_user(@student, "accepted")

      users = group.participating_users_in_context
      expect(users).to include(@student)
    end
  end

  describe "usage_rights_required" do
    it "returns true on course group" do
      @course.update!(usage_rights_required: true)
      expect(@group.usage_rights_required?).to be true
    end

    it "returns true on account group" do
      account = account_model
      account.settings = { "usage_rights_required" => {
        "value" => true
      } }
      group = group_model(context: account)
      expect(group.usage_rights_required?).to be true
    end
  end

  describe ".ids_by_student_by_assignment" do
    it "returns a hash of assignment_id => user_id => group_id" do
      first_student = @course.enroll_student(user_model, enrollment_state: "active").user
      second_student = @course.enroll_student(user_model, enrollment_state: "active").user

      first_group = @group
      group_category = first_group.group_category
      first_group.add_user(first_student)
      second_group = @course.groups.create!(group_category:)
      second_group.add_user(second_student)
      assignment = @course.assignments.create!(group_category:)

      aggregate_failures do
        map = Group.ids_by_student_by_assignment([first_student.id], [assignment.id])
        expect(map.dig(assignment.id, first_student.id)).to eq first_group.id
        expect(map.fetch(assignment.id)).not_to have_key(second_student.id)

        map = Group.ids_by_student_by_assignment([first_student.id, second_student.id], [assignment.id])
        expect(map.dig(assignment.id, first_student.id)).to eq first_group.id
        expect(map.dig(assignment.id, second_student.id)).to eq second_group.id

        expect(Group.ids_by_student_by_assignment([first_student.id], [])).to be_empty
      end
    end
  end

  describe "non_collaborative groups" do
    before do
      @course = Course.create!(name: "Test Course")
      @teacher = User.create!(name: "Teacher")
      @student = User.create!(name: "Student")
      teacher_in_course(course: @course, user: @teacher, active_all: true)
      student_in_course(course: @course, user: @student, active_all: true)

      @non_collaborative_category = GroupCategory.create!(name: "Non-Collaborative Category", context: @course, non_collaborative: true)
      @collaborative_category = GroupCategory.create!(name: "Collaborative Category", context: @course, non_collaborative: false)
    end

    it "can filter out collaborative and noncollaborative groups" do
      non_collaborative_group = Group.create(context: @course, group_category: @non_collaborative_category, name: "Non-Collaborative Group")
      collaborative_group = Group.create(context: @course, group_category: @collaborative_category, name: "Collaborative Group")

      expect(Group.non_collaborative).to eq [non_collaborative_group]
      expect(Group.collaborative).to include(collaborative_group)
      expect(Group.collaborative).not_to include(non_collaborative_group)
    end

    it "non_collaborative can be set on creation but cannot be changed afterwards" do
      # Set non_collaborative on creation
      group = Group.create(context: @course, group_category: @non_collaborative_category, name: "Test Group")
      expect(group).to be_valid
      expect(group.non_collaborative).to be true

      # Attempt to change non_collaborative
      group.non_collaborative = false
      group.save
      expect(group.reload.non_collaborative).to be true

      # Attempt to change non_collaborative using update
      group.update(non_collaborative: false)
      expect(group.reload.non_collaborative).to be true

      # Create a group without setting non_collaborative
      another_group = Group.create(context: @course, group_category: @collaborative_category, name: "Another Test Group")
      expect(another_group).to be_valid
      expect(another_group.non_collaborative).to be false

      # Attempt to set non_collaborative after creation
      another_group.non_collaborative = true
      another_group.save
      expect(another_group.reload.non_collaborative).to be false
    end

    it "must belong to a course" do
      course_group = Group.new(context: @course, group_category: @non_collaborative_category, name: "Course Group")
      expect(course_group).to be_valid

      account_group = Group.new(context: @account, group_category: @non_collaborative_category, name: "Account Group")
      expect(account_group).not_to be_valid
      expect(account_group.errors[:base]).to include("Non-collaborative groups must belong to a course")
    end

    it "must match the non_collaborative status of its category" do
      mismatched_group = Group.new(context: @course, name: "Mismatched Group", group_category: @collaborative_category, non_collaborative: true)
      expect(mismatched_group).not_to be_valid
      expect(mismatched_group.errors[:base]).to include("Group non_collaborative status must match its category")

      matched_group = Group.new(context: @course, name: "Matched Group", group_category: @non_collaborative_category, non_collaborative: true)
      expect(matched_group).to be_valid
    end

    it "sets non_collaborative to true if the group_category is non_collaborative" do
      group = Group.create!(name: "Non-Collaborative Group", group_category: @non_collaborative_category, context: @course)
      expect(group.non_collaborative).to be_truthy
    end

    it "sets non_collaborative to false if the group_category is collaborative" do
      group = Group.create!(name: "Collaborative Group", group_category: @collaborative_category, context: @course)
      expect(group.non_collaborative).to be_falsey
    end

    context "permissions" do
      before do
        @group = Group.create!(context: @course, group_category: @non_collaborative_category, name: "Test Group", non_collaborative: true)
        @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
        @course.account.save!
        @course.account.reload
        allow(@course).to receive(:grants_any_right?).with(@teacher, anything, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS).and_return(true)
      end

      it "grants correct permissions to default teachers in non-collaborative groups" do
        expect(@group.check_policy(@teacher)).to include(
          :read,
          :read_roster,
          :manage,
          :allow_course_admin_actions,
          :manage_students,
          :update,
          :read_as_admin,
          :read_sis,
          :view_user_logins,
          :read_email_addresses,
          :delete,
          :create
        )
      end

      it "checks update and manage permissions correctly" do
        allow(@course).to receive(:grants_right?).and_return(true)
        allow(@course).to receive(:grants_right?).with(anything, anything, :manage_tags_manage).and_return(false)

        expect(@group.check_policy(@teacher)).not_to include(:manage, :update, :allow_course_admin_actions, :manage_students)
      end

      it "checks delete permission correctly" do
        allow(@course).to receive(:grants_right?).and_return(true)
        allow(@course).to receive(:grants_right?).with(@teacher, anything, :manage_tags_delete).and_return(false)
        expect(@group.check_policy(@teacher)).not_to include(:delete)
      end

      it "checks create permission correctly" do
        allow(@course).to receive(:grants_right?).and_return(true)
        allow(@course).to receive(:grants_right?).with(@teacher, anything, :manage_tags_add).and_return(false)
        expect(@group.check_policy(@teacher)).not_to include(:create)
      end

      it "does not grant permissions to users without manage_groups or manage_groups_manage" do
        user = User.create!(name: "Random User")
        expect(@group.check_policy(user)).to be_empty
      end

      it "does not grant permissions to a student" do
        expect(@group.check_policy(@student)).to be_empty
      end

      it "does not grant permissions to a student who is a group member" do
        @group.add_user(@student)
        expect(@group.reload.check_policy(@student)).to be_empty
      end
    end

    context "differentiation tag validations" do
      before do
        @c1 = GroupCategory.where(non_collaborative: true).last
        @c2 = GroupCategory.create!(context: @course, name: "Category 2", non_collaborative: true)
        @c3 = GroupCategory.create!(context: @course, name: "Category 3", non_collaborative: true)
        @c4 = GroupCategory.create!(context: @course, name: "Category 4", non_collaborative: true)
        10.times do |i|
          Group.create!(context: @course, group_category: @c1, name: "Group #{i}", non_collaborative: true)
          Group.create!(context: @course, group_category: @c2, name: "Group #{i + 10}", non_collaborative: true)
          Group.create!(context: @course, group_category: @c3, name: "Group #{i + 20}", non_collaborative: true)
          Group.create!(context: @course, group_category: @c4, name: "Group #{i + 30}", non_collaborative: true)
        end
        @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
        @course.account.save!
        @course.account.reload
      end

      it "reaching the tag limit and removing a tag allows to create another" do
        expect(@c4.max_diff_tag_validation_count).to eq GroupCategory.MAX_DIFFERENTIATION_TAG_PER_COURSE

        Group.where(group_category: @c4).last.delete
        group = Group.create!(context: @course, group_category: @c4, name: "Group 40", non_collaborative: true)

        expect(group).to be_valid
        expect(group.errors).to be_empty
      end

      it "does not allow to create a tag variant after the limit" do
        expect(@c4.max_diff_tag_validation_count).to eq GroupCategory.MAX_DIFFERENTIATION_TAG_PER_COURSE

        Group.where(group_category: @c3).last.delete
        group = Group.create(context: @course, group_category: @c4, name: "Group 40", non_collaborative: true)

        expect(group).not_to be_valid
        expect(group.errors[:base]).to include("Variant limit reached for tag")
      end

      it "does not allow to move a tag to a tag set that has reached the variant limit" do
        # c1 already has 10 variants (the limit)
        expect(Group.active.non_collaborative.where(group_category_id: @c1.id).count).to eq Group.MAX_VARIANTS_PER_TAG_CATEGORY

        # Try to move a tag from c2 to c1
        group_to_move = Group.where(group_category: @c2).first
        group_to_move.group_category = @c1

        expect(group_to_move).not_to be_valid
        expect(group_to_move.errors[:base]).to include("Variant limit reached for tag")
      end

      it "leaves out soft deleted tags" do
        expect(@c4.max_diff_tag_validation_count).to eq GroupCategory.MAX_DIFFERENTIATION_TAG_PER_COURSE
        GroupCategory.last.update(deleted_at: Time.zone.now)
        # Each group category has 10 groups so setting a category as deleted will reduce the count by 10
        expect(@c4.max_diff_tag_validation_count).to eq 30

        tag = GroupCategory.create(context: @course, name: "Category 5", non_collaborative: true)
        expect(tag).to be_valid
        expect(tag.errors).to be_empty
      end
    end
  end

  describe "#block_content_editor_enabled?" do
    context "when context is a Course" do
      before do
        @course_context_group = Group.create!(name: "Course Group", context: @course)
      end

      it "delegates to the course's block_content_editor_enabled? method and returns true" do
        allow(@course).to receive(:block_content_editor_enabled?).and_return(true)

        expect(@course_context_group.block_content_editor_enabled?).to be true
        expect(@course).to have_received(:block_content_editor_enabled?)
      end

      it "delegates to the course's block_content_editor_enabled? method and returns false" do
        allow(@course).to receive(:block_content_editor_enabled?).and_return(false)

        expect(@course_context_group.block_content_editor_enabled?).to be false
        expect(@course).to have_received(:block_content_editor_enabled?)
      end
    end

    context "when context is not a Course" do
      before do
        @account = account_model
        @account_context_group = Group.create!(name: "Account Group", context: @account)
      end

      it "returns false" do
        expect(@account_context_group.block_content_editor_enabled?).to be false
      end

      it "does not call any methods on the context" do
        allow(@account).to receive(:block_content_editor_enabled?).and_return(true)

        expect(@account_context_group.block_content_editor_enabled?).to be false
        expect(@account).not_to have_received(:block_content_editor_enabled?)
      end
    end

    context "when context is nil" do
      before do
        @group_without_context = Group.new(name: "Group Without Context")
        @group_without_context.context = nil
      end

      it "returns false" do
        expect(@group_without_context.block_content_editor_enabled?).to be false
      end
    end
  end
end
