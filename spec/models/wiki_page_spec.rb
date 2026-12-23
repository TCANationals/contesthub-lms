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

describe WikiPage do
  it "sends page updated notifications" do
    course_with_teacher(active_all: true)
    Notification.create(name: "Updated Wiki Page", category: "TestImmediately")
    p = @course.wiki_pages.create(title: "some page")
    p.created_at = 3.days.ago
    p.notify_of_update = true
    p.save!
    expect(p.created_at).to be <= 3.days.ago
    p.update(body: "Awgawg")
    expect(p.messages_sent).not_to be_nil
    expect(p.messages_sent).not_to be_empty
    expect(p.messages_sent["Updated Wiki Page"]).not_to be_nil
    expect(p.messages_sent["Updated Wiki Page"]).not_to be_empty
    expect(p.messages_sent["Updated Wiki Page"].map(&:user)).to include(@user)
  end

  it "sends page updated notifications to students if active" do
    course_with_student(active_all: true)
    Notification.create(name: "Updated Wiki Page", category: "TestImmediately")
    p = @course.wiki_pages.create(title: "some page")
    p.created_at = 3.days.ago
    p.notify_of_update = true
    p.save!
    p.update(body: "Awgawg")
    expect(p.messages_sent["Updated Wiki Page"].map(&:user)).to include(@student)
  end

  it "does not send page updated notifications to students if not active" do
    course_with_student(active_all: true)
    Notification.create(name: "Updated Wiki Page", category: "TestImmediately")
    @course.update(start_at: 2.days.from_now, restrict_enrollments_to_course_dates: true)
    p = @course.wiki_pages.create(title: "some page")
    p.created_at = 3.days.ago
    p.notify_of_update = true
    p.save!
    p.update(body: "Awgawg")
    expect(p.messages_sent["Updated Wiki Page"].map(&:user)).not_to include(@student)
  end

  it "only sends page updated notifications to students assigned to the page" do
    course_with_teacher(active_all: true)
    student1 = student_in_course(active_all: true).user
    student2 = student_in_course(active_all: true).user

    Notification.create(name: "Updated Wiki Page", category: "TestImmediately")

    page = @course.wiki_pages.create!(title: "Selective Page", body: "Initial content")
    page.only_visible_to_overrides = true
    page.save!

    override = page.assignment_overrides.create!
    override.assignment_override_students.create!(user: student1)

    page.created_at = 3.days.ago
    page.save!
    page.notify_of_update = true
    page.update!(body: "Updated content")

    recipients = page.messages_sent["Updated Wiki Page"].map(&:user)
    expect(recipients).to include(student1)
    expect(recipients).not_to include(student2)
  end

  it "only sends page updated notifications to students in sections assigned to the page" do
    course_with_teacher(active_all: true)

    section1 = @course.course_sections.create!(name: "Section 1")
    section2 = @course.course_sections.create!(name: "Section 2")

    student1 = user_factory(active_all: true)
    @course.enroll_user(student1, "StudentEnrollment", section: section1, enrollment_state: "active", limit_privileges_to_course_section: true)

    student2 = user_factory(active_all: true)
    @course.enroll_user(student2, "StudentEnrollment", section: section2, enrollment_state: "active", limit_privileges_to_course_section: true)

    Notification.create(name: "Updated Wiki Page", category: "TestImmediately")

    page = @course.wiki_pages.create!(title: "Section Page", body: "Initial content")
    page.only_visible_to_overrides = true
    page.save!

    page.assignment_overrides.create!(set_type: "CourseSection", set_id: section1.id)

    page.created_at = 3.days.ago
    page.save!
    page.notify_of_update = true
    page.update!(body: "Updated content")

    # Only student1 in section1 should receive the notification
    recipients = page.messages_sent["Updated Wiki Page"].map(&:user)
    expect(recipients).to include(student1)
    expect(recipients).not_to include(student2)
  end

  describe "duplicate manages titles properly" do

    it "duplicates the page as unpublished" do
      course_with_teacher(active_all: true)
      old_wiki = wiki_page_model({ title: "Wiki Page" })
      old_wiki.workflow_state = "published"
      old_wiki.save!
      new_wiki = old_wiki.duplicate
      expect(new_wiki.new_record?).to be true
      expect(new_wiki.title).to eq "Wiki Page Copy"
      expect(new_wiki.workflow_state).to eq "unpublished"
    end
  end

  it "validates the title" do
    course_with_teacher(active_all: true)
    expect(@course.wiki_pages.new(title: "").valid?).not_to be_truthy
    expect(@course.wiki_pages.new(title: "!!!").valid?).not_to be_truthy
    expect(@course.wiki_pages.new(title: "a" * 256).valid?).not_to be_truthy
    expect(@course.wiki_pages.new(title: "asdf").valid?).to be_truthy
    expect(@course.wiki_pages.new(title: "   ").valid?).not_to be_truthy
    expect(@course.wiki_pages.new(title: " a ").valid?).to be_truthy
    expect(@course.wiki_pages.new(title: "は").valid?).to be_truthy # foreign character
  end

  it "sets as front page" do
    course_with_teacher(active_all: true)

    new_front_page = @course.wiki_pages.create!(title: "asdf")
    expect(new_front_page.set_as_front_page!).to be true

    @course.wiki.reload
    expect(@course.wiki.front_page).to eq new_front_page
  end

  it "validates that the front page is always visible" do
    course_with_teacher(active_all: true)
    @course.wiki.set_front_page_url!("front-page")
    front_page = @course.wiki.front_page
    front_page.save!
    front_page.workflow_state = "unpublished"
    expect(front_page.valid?).not_to be_truthy

    new_front_page = @course.wiki_pages.create!(title: "asdf")
    new_front_page.set_as_front_page!

    front_page.reload
    front_page.workflow_state = "unpublished"
    expect(front_page.valid?).to be_truthy

    new_front_page.reload
    new_front_page.workflow_state = "unpublished"
    expect(new_front_page.valid?).not_to be_truthy
  end

  it "does not allow the front page to be unpublished" do
    course_with_teacher(active_all: true)
    @course.wiki.set_front_page_url!("front-page")

    front_page = @course.wiki.front_page
    expect(front_page).not_to be_can_unpublish
    # the data model doesn't actually disallow this (yet)
    # front_page.workflow_state = 'unpublished'
    # front_page.should_not be_valid
  end

  it "transliterates unicode characters in the title for the url" do
    course_with_teacher(active_all: true)
    page = @course.wiki_pages.create!(title: "æ vęrÿ ßpéçïâł なまえ ¼‽")
    expect(page.url).to eq "ae-very-sspecial-namae-1-slash-4"
  end

  it "makes the url unique" do
    course_with_teacher(active_all: true)
    @course.wiki_pages.create(title: "Asdf")
    p2 = @course.wiki_pages.create(title: "Asdf")
    expect(p2.title).to eql("Asdf")
    expect(p2.url).to eql("asdf-2")
  end

  it "makes the title unique and truncate to proper length when permanent_page_links is disabled" do
    Account.site_admin.disable_feature! :permanent_page_links
    course_with_teacher(active_all: true)
    p1 = @course.wiki_pages.create!(title: "a" * WikiPage::TITLE_LENGTH)
    p2 = @course.wiki_pages.create!(title: p1.title)
    p3 = @course.wiki_pages.create!(title: p1.title)
    expect(p2.title.length).to eq WikiPage::TITLE_LENGTH
    expect(p2.title.end_with?("-2")).to be_truthy
    expect(p3.title.length).to eq WikiPage::TITLE_LENGTH
    expect(p3.title.end_with?("-3")).to be_truthy
  end

  it "won't allow you to create a duplicate title that ends in -<number> when permanent_page_links is disabled" do
    Account.site_admin.disable_feature! :permanent_page_links
    course_with_teacher(active_all: true)
    @course.wiki_pages.create!(title: "MAT-1104")
    expect { @course.wiki_pages.create!(title: "MAT-1104") }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "allows users to reuse titles if permanent_page_links is enabled" do
    Account.site_admin.enable_feature! :permanent_page_links
    course_factory(active_all: true)
    title = "Doppelgänger"
    p1 = @course.wiki_pages.create!(title:)
    p2 = @course.wiki_pages.create!(title:)
    expect(p1.title).to eq(title)
    expect(p2.title).to eq(title)
  end

  it "creates a unique url if title is taken by an existing lookup" do
    course_factory(active_all: true)
    p1 = @course.wiki_pages.create!(title: "bananas")
    p1.wiki_page_lookups.create!(slug: "apples")
    p2 = @course.wiki_pages.create!(title: "apples")
    expect(p2.title).to eq("apples")
    expect(p2.url).to eq("apples-2")
  end

  it "rescues a RecordNotUnique error and throws a 409 if create_lookup tries to create a duplicate lookup" do
    course_factory(active_all: true)
    p1 = @course.wiki_pages.create!(title: "bananas")
    p2 = @course.wiki_pages.create!(title: "bananas")
    p1.save!
    p2.update_column(:url, "bananas")
    expect { p2.create_lookup }.to raise_error("wiki page with that url already exists")
  end

  it "lets you reuse the title/url of a deleted page when permanent_page_links is disabled" do
    Account.site_admin.disable_feature! :permanent_page_links
    course_with_teacher(active_all: true)
    p1 = @course.wiki_pages.create(title: "Asdf")
    p1.workflow_state = "deleted"
    p1.save

    p2 = @course.wiki_pages.create(title: "Asdf")
    p2.reload
    expect(p2.title).to eql("Asdf")
    expect(p2.url).to eql("asdf")

    # so long as it's deleted, we don't care about uniqueness of the title/url
    expect(p1.save).to be_truthy
    expect(p1.title).to eql("Asdf")
    expect(p1.url).to eql("asdf")

    p1.workflow_state = "active"
    expect(p1.save).to be_truthy
    expect(p1.title).to eql("Asdf-2")
    expect(p1.url).to eql("asdf-2")
  end

  it "lets you reuse the title but not the url of a deleted page when PPL is on" do
    Account.site_admin.enable_feature!(:permanent_page_links)

    course_with_teacher(active_all: true)
    p1 = @course.wiki_pages.create(title: "Asdf")
    p1.workflow_state = "deleted"
    p1.save

    # doesn't delete the lookups
    expect(p1.current_lookup).not_to be_nil

    # therefore we can't reuse the url
    p2 = @course.wiki_pages.create(title: "Asdf")
    p2.reload
    expect(p2.title).to eql("Asdf")
    expect(p2.url).to eql("asdf-2")

    # p1's url does not mutate upon reinstating
    p1.workflow_state = "active"
    expect(p1.save).to be_truthy
    expect(p1.title).to eql("Asdf")
    expect(p1.url).to eql("asdf")
  end

  it "sets root_account_id on create" do
    course_with_teacher(active_all: true)
    wp = @course.wiki_pages.create!(title: "Asdf")
    expect(wp.root_account_id).to eql @course.root_account_id
  end

  it "versions attachment associations with the page" do
    course_with_teacher
    attachment_model(context: @course)
    page = @course.wiki_pages.create!(title: "meh", body: "file linke: <a href='/courses/#{@course.id}/files/#{@attachment.id}/download'>file</a>", updating_user: @teacher)
    page.reload.update(body: "meh", updating_user: @teacher)

    expect(YAML.load(page.reload.versions.find_by(number: 1).yaml)["attachment_associations"][0]).to include({
                                                                                                               attachment_id: @attachment.id,
                                                                                                               context_id: page.id,
                                                                                                               context_type: "WikiPage",
                                                                                                               root_account_id: @course.root_account_id,
                                                                                                               user_id: @teacher.id,
                                                                                                               context_concern: nil
                                                                                                             })

    expect(YAML.load(page.reload.versions.find_by(number: 2).yaml)["attachment_associations"]).to eq([])
  end

  context "unpublished" do
    before :once do
      teacher_in_course(active_all: true)
      @page = @course.wiki_pages.create(title: "some page")
      @page.workflow_state = :unpublished
      @page.save!
    end

    it "does not allow students to read" do
      student_in_course(course: @course, active_all: true)
      expect(@page.can_read_page?(@student)).to be false
    end

    it "allows teachers to read" do
      expect(@page.can_read_page?(@teacher)).to be true
    end

    context "allows account admins to read" do
      %i[manage_wiki_create manage_wiki_update manage_wiki_delete].each do |perm|
        it "with #{perm} rights" do
          account = @course.root_account
          role = custom_account_role("CustomAccountUser", account:)
          RoleOverride.manage_role_override(account, role, perm, override: true)
          admin = account_admin_user(account:, role:, active_all: true)
          expect(@page.can_read_page?(admin)).to be true
        end
      end
    end

    it "does not allow account admins to read without read_course_content permission" do
      account = @course.root_account
      role = custom_account_role("CustomAccountUser", account:)
      RoleOverride.manage_role_override(account, role, :read_course_content, enabled: false)
      admin = account_admin_user(account:, role:, active_all: true)
      expect(@page.can_read_page?(admin)).to be false
    end
  end

  context "publish_at" do
    before :once do
      course_with_teacher
      @page = @course.wiki_pages.create(title: "unpublished page", workflow_state: "unpublished")
      @course.root_account.enable_feature! :scheduled_page_publication
    end

    it "schedules a job to publish a page" do
      @page.publish_at = 1.hour.from_now
      @page.save!

      run_jobs
      expect(@page.reload).to be_unpublished

      Timecop.travel(61.minutes.from_now) do
        run_jobs
        expect(@page.reload).to be_published
        expect(@page.publish_at).not_to be_nil
      end
    end

    it "works on a newly created page" do
      new_page = @course.wiki_pages.create!(title: "test page", workflow_state: "unpublished", publish_at: 1.hour.from_now)

      Timecop.travel(61.minutes.from_now) do
        run_jobs
        expect(new_page.reload).to be_published
        expect(new_page.publish_at).not_to be_nil
      end
    end

    it "doesn't publish prematurely if the publish_at date changes" do
      @page.update publish_at: 2.hours.from_now
      @page.update publish_at: 4.hours.from_now

      Timecop.travel(3.hours.from_now) do
        run_jobs
        expect(@page.reload).to be_unpublished
      end
    end

    it "unpublishes when a future publish_at date is set" do
      @page.publish!
      mod = @course.context_modules.create! name: "the module"
      tag = mod.add_item type: "page", id: @page.id
      expect(tag).to be_published

      @page.publish_at = 1.hour.from_now
      @page.save!
      expect(@page.reload).to be_unpublished
      expect(tag.reload).to be_unpublished

      Timecop.travel(61.minutes.from_now) do
        run_jobs
        expect(@page.reload).to be_published
        expect(tag.reload).to be_published
      end
    end

    it "publishes when a past publish_at date is set" do
      @page.publish_at = 1.hour.ago
      @page.save!
      expect(@page.reload).to be_published
      expect(@page.publish_at).not_to be_nil
    end

    it "clears a publish_at date when manually publishing" do
      @page.publish_at = 1.hour.from_now
      @page.save!

      @page.publish!
      expect(@page.reload.publish_at).to be_nil
    end

    it "unpublishes if publish_at date is removed" do
      @page.publish_at = 1.hour.from_now
      @page.save!

      @page.update publish_at: nil
      expect(@page.reload).to be_unpublished
    end

    it "clears a publish_at date when manually unpublishing" do
      @page.publish_at = 1.hour.from_now
      @page.save!

      Timecop.travel(61.minutes.from_now) do
        run_jobs
        expect(@page.reload).to be_published
        expect(@page.publish_at).not_to be_nil

        new_page = WikiPage.find(@page.id)
        new_page.unpublish!
        expect(new_page.reload.publish_at).to be_nil
      end
    end

    it "doesn't publish if the FF is off" do
      @course.root_account.disable_feature! :scheduled_page_publication

      @page.publish_at = 1.hour.from_now
      @page.save!

      Timecop.travel(61.minutes.from_now) do
        run_jobs
        expect(@page.reload).to be_unpublished
      end
    end
  end

  describe "#effective_group_category_id" do
    it "returns nil" do
      course_with_teacher
      @page = @course.wiki_pages.create(title: "unpublished page", workflow_state: "unpublished")
      expect(@page.effective_group_category_id).to be_nil
    end
  end

  describe "#can_edit_page?" do
    it "is true if the user has manage_wiki_update rights" do
      course_with_teacher(active_all: true)
      page = @course.wiki_pages.create(title: "some page", editing_roles: "teachers")
      page.workflow_state = "unpublished"
      expect(page.can_edit_page?(@teacher)).to be_truthy
    end

    describe "without :manage_wiki_update rights" do
      before :once do
        course_with_teacher(active_all: true)
        course_with_ta(course: @course, active_all: true)
        @course.account.role_overrides.create!(role: teacher_role, permission: "manage_wiki_update", enabled: false)
        @course.account.role_overrides.create!(role: ta_role, permission: "manage_wiki_update", enabled: false)
      end

      it 'does not grant teachers or TAs edit rights when editing roles are "Only teachers"' do
        page = @course.wiki_pages.create(title: "some page", editing_roles: "teachers")
        page.workflow_state = "unpublished"
        expect(page.can_edit_page?(@teacher)).to be_falsey
        expect(page.can_edit_page?(@ta)).to be_falsey
      end

      it 'grants teachers and TAs edit rights when editing roles are "Teachers and students"' do
        page = @course.wiki_pages.create(title: "some page", editing_roles: "teachers,students")
        page.workflow_state = "unpublished"
        expect(page.can_edit_page?(@teacher)).to be_truthy
        expect(page.can_edit_page?(@ta)).to be_truthy
      end
    end

    it "is true for students who are in the course" do
      course_with_student(active_all: true)
      page = @course.wiki_pages.create(title: "some page", editing_roles: "students")
      student = @course.students.first
      expect(page.can_edit_page?(student)).to be_truthy
    end

    it "is true for members who are in the course" do
      course_with_designer(active_all: true)
      page = @course.wiki_pages.create(title: "some page", editing_roles: "members")
      expect(page.can_edit_page?(@designer)).to be_truthy
    end

    it "is not true for members who are in the course but not active" do
      course_with_student(active_all: true)
      page = @course.wiki_pages.create(title: "some page", editing_roles: "members")
      student = @course.students.first
      @course.enrollments.update!(workflow_state: "invited")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "creation_pending")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "deleted")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "rejected")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "completed")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "inactive")
      expect(page.can_edit_page?(student)).to be_falsey
    end

    it "is not true for users who are not in the course (if it is not public)" do
      course_factory(active_all: true)
      page = @course.wiki_pages.create(title: "some page", editing_roles: "public")
      user_factory(active_all: true)
      expect(page.can_edit_page?(@user)).to be_falsey
    end

    it "is not true for users who are not in the course (if it is public)" do
      course_factory(active_all: true)
      @course.is_public = true
      @course.save!
      page = @course.wiki_pages.create(title: "some page", editing_roles: "public")
      user_factory(active_all: true)
      expect(page.can_edit_page?(@user)).to be_falsey
    end

    it "is not true for users who are in the course but not active" do
      course_with_student(active_all: true)
      page = @course.wiki_pages.create(title: "some page", editing_roles: "public")
      student = @course.students.first
      @course.enrollments.update!(workflow_state: "invited")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "creation_pending")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "deleted")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "rejected")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "completed")
      expect(page.can_edit_page?(student)).to be_falsey
      @course.update!(workflow_state: "inactive")
      expect(page.can_edit_page?(student)).to be_falsey
    end

    context "when the page's course is concluded" do
      subject { page.can_edit_page? teacher }

      let(:editing_roles) { "" }
      let(:teacher) { course.teachers.first }

      let(:course) do
        course_with_teacher(active_all: true)
        @course.update!(workflow_state: "completed")
        @course
      end

      let(:page) do
        course.wiki_pages.create(
          title: "A Page",
          editing_roles:,
          workflow_state: "published"
        )
      end

      context "with 'teachers' as the editing role" do
        let(:editing_roles) { "teachers" }

        it "returns false for a teacher" do
          expect(subject).to be false
        end
      end

      context "with 'teachers,students' as the editing role" do
        let(:editing_roles) { "teachers,students" }

        it "returns false for a teacher" do
          expect(subject).to be false
        end
      end

      context "with 'teachers,students,public' as the editing role" do
        let(:editing_roles) { "teachers,students,public" }

        it "returns false for a teacher" do
          expect(subject).to be false
        end
      end

      context "with 'teachers,students,members' as the editing role" do
        let(:editing_roles) { "teachers,students,members" }

        it "returns false for a teacher" do
          expect(subject).to be false
        end
      end
    end

  end

  context "initialize_wiki_page" do
    context "on a course" do
      before :once do
        course_with_teacher
      end

      before do
        user_session(@user)
      end

      it "sets the front page body" do
        @course.wiki.set_front_page_url!("front-page")
        front_page = @course.wiki.front_page
        expect(front_page.body).to be_nil
        front_page.initialize_wiki_page(@teacher)
        expect(front_page.body).not_to be_empty
      end

      it "publishes the front page" do
        @course.wiki.set_front_page_url!("front-page")
        front_page = @course.wiki.front_page
        front_page.initialize_wiki_page(@teacher)
        expect(front_page).to be_published
      end

      it "does not change the URL in a wiki page link" do
        allow_any_instance_of(UserContent::HtmlRewriter).to receive(:user_can_view_content?).and_return true
        course = course_factory
        some_other_course = course_factory

        file_url = "/courses/#{some_other_course.id}/files/1"
        link_string = "<a href='#{file_url}'>link</a>"
        page = course.wiki_pages.create!(title: "New", body: "<p>#{link_string}</p>", user: @user, saving_user: @user)
        expect(page.body).to include(file_url)
      end
    end

  end

  context "set policy" do
    before :once do
      course_factory active_all: true
    end

    context "admins" do
      before :once do
        account_admin_user
        @page = @course.wiki_pages.create!(title: "Some page")
        @page.workflow_state = "active"
      end

      it "is given read rights" do
        expect(@page.grants_right?(@admin, :read)).to be_truthy
      end

      it "is given create rights" do
        expect(@page.grants_right?(@admin, :create)).to be_truthy
      end

      it "is given update rights" do
        expect(@page.grants_right?(@admin, :update)).to be_truthy
      end

      it "is given delete rights" do
        expect(@page.grants_right?(@admin, :delete)).to be_truthy
      end

      it "is given delete rights for unpublished pages" do
        @page.workflow_state = "unpublished"
        expect(@page.grants_right?(@admin, :delete)).to be_truthy
      end
    end

    context "teachers" do
      before :once do
        course_with_teacher course: @course, active_all: true
        @page = @course.wiki_pages.create!(title: "Some page")
        @page.workflow_state = "active"
      end

      it "is given read rights" do
        expect(@page.grants_right?(@teacher, :read)).to be_truthy
      end

      it "is given create rights" do
        expect(@page.grants_right?(@teacher, :create)).to be_truthy
      end

      it "is given update rights" do
        expect(@page.grants_right?(@teacher, :update)).to be_truthy
      end

      it "is given delete rights" do
        expect(@page.grants_right?(@teacher, :delete)).to be_truthy
      end

      it "is given delete rights for unpublished pages" do
        @page.workflow_state = "unpublished"
        expect(@page.grants_right?(@teacher, :delete)).to be_truthy
      end
    end

    context "students" do
      before :once do
        course_with_student course: @course, active_all: true
        @page = @course.wiki_pages.create!(title: "Some page")
        @page.workflow_state = "active"
      end

      it "is given read rights" do
        expect(@page.grants_right?(@user, :read)).to be_truthy
      end

      it "is given read rights, unless unpublished" do
        @page.workflow_state = "unpublished"
        expect(@page.grants_right?(@user, :read)).to be_falsey
      end

      it "is not given create rights" do
        expect(@page.grants_right?(@user, :create)).to be_falsey
      end

      it "is not given update rights" do
        expect(@page.grants_right?(@user, :update)).to be_falsey
      end

      it "is not given update_content rights" do
        expect(@page.grants_right?(@user, :update_content)).to be_falsey
      end

      it "is not given delete rights" do
        expect(@page.grants_right?(@user, :delete)).to be_falsey
      end

      context "with editing roles" do
        before do
          @page.editing_roles = "teachers,students"
        end

        it "is given update_content rights" do
          expect(@page.grants_right?(@user, :update_content)).to be_truthy
        end

        it "is not given create rights" do
          expect(@page.grants_right?(@user, :create)).to be_falsey
        end

        it "is not given update rights" do
          expect(@page.grants_right?(@user, :update)).to be_falsey
        end

        it "is not given delete rights" do
          expect(@page.grants_right?(@user, :delete)).to be_falsey
        end
      end

      context "with course editing roles" do
        before :once do
          @page.context.default_wiki_editing_roles = "teachers,students"
          @page.context.save!
          @page.reload
        end

        it "is given create rights" do
          expect(@page.grants_right?(@user, :create)).to be_truthy
        end

        it "is given update rights" do
          expect(@page.grants_right?(@user, :update)).to be_truthy
        end

        it "is given update_content rights" do
          expect(@page.grants_right?(@user, :update_content)).to be_truthy
        end

        it "is not given delete rights" do
          expect(@page.grants_right?(@user, :delete)).to be_falsey
        end
      end

      context "with course editing roles for teacher only page" do
        before do
          @course.default_wiki_editing_roles = "teachers,students"
          @page.editing_roles = "teachers"
        end

        it "is not given create rights" do
          expect(@page.grants_right?(@user, :create)).to be_falsey
        end

        it "is not given update rights" do
          expect(@page.grants_right?(@user, :update)).to be_falsey
        end

        it "is not given update_content rights" do
          expect(@page.grants_right?(@user, :update_content)).to be_falsey
        end

        it "is not given delete rights" do
          expect(@page.grants_right?(@user, :delete)).to be_falsey
        end
      end

      context "with course editing roles for unpublished pages" do
        before do
          @course.default_wiki_editing_roles = "teachers,students"
          @page.workflow_state = "unpublished"
        end

        it "is not given create rights" do
          expect(@page.grants_right?(@user, :create)).to be_falsey
        end

        it "is not given update rights" do
          expect(@page.grants_right?(@user, :update)).to be_falsey
        end

        it "is not given update_content rights" do
          expect(@page.grants_right?(@user, :update_content)).to be_falsey
        end

        it "is not given delete rights" do
          expect(@page.grants_right?(@user, :delete)).to be_falsey
        end
      end
    end
  end

  describe "destroy" do
    before(:once) { course_factory }


    it "destroys its content tags" do
      @page = @course.wiki_pages.create! title: "destroy me"
      @module = @course.context_modules.create!(name: "module")
      tag = @module.add_item(type: "WikiPage", title: "kill meeee", id: @page.id)
      @page.destroy
      expect(@page.reload).to be_deleted
      expect(tag.reload).to be_deleted
    end
  end

  describe "restore" do
    before(:once) { course_factory }

    it "restores to unpublished state" do
      @page = @course.wiki_pages.create! title: "dot dot dot"
      @page.update_attribute(:workflow_state, "deleted")
      @page.restore
      expect(@page.reload).to be_unpublished
    end


    it "does not restore its content tags" do
      @page = @course.wiki_pages.create! title: "dot dot dot"
      @module = @course.context_modules.create!(name: "module")
      tag = @module.add_item(type: "WikiPage", title: "dash dash dash", id: @page.id)
      @page.update_attribute(:workflow_state, "deleted")
      @page.restore
      expect(@page.reload).to be_unpublished
      expect(tag.reload).to be_deleted
    end
  end

  describe "context_module_action" do
    it "processes all content tags" do
      course_with_student active_all: true
      page = @course.wiki_pages.create! title: "teh page"
      mod1 = @course.context_modules.create name: "module1"
      tag1 = mod1.add_item type: "wiki_page", id: page.id
      mod1.completion_requirements = { tag1.id => { type: "must_view" } }
      mod1.save
      mod2 = @course.context_modules.create name: "module2"
      tag2 = mod2.add_item type: "wiki_page", id: page.id
      mod2.completion_requirements = { tag2.id => { type: "must_view" } }
      mod2.save
      page.context_module_action(@student, @course, :read)
      expect(mod1.evaluate_for(@student).requirements_met.detect { |rm| rm[:id] == tag1.id && rm[:type] == "must_view" }).not_to be_nil
      expect(mod2.evaluate_for(@student).requirements_met.detect { |rm| rm[:id] == tag2.id && rm[:type] == "must_view" }).not_to be_nil
    end
  end

  describe "locked_for?" do
    it "locks by preceding item and sequential progress" do
      course_with_student active_all: true
      page_b = @course.wiki_pages.create! title: "B"
      page_c = @course.wiki_pages.create! title: "C"
      mod = @course.context_modules.create name: "teh module"
      tag_b = mod.add_item type: "wiki_page", id: page_b.id
      mod.add_item type: "wiki_page", id: page_c.id
      mod.completion_requirements = { tag_b.id => { type: "must_view" } }
      mod.require_sequential_progress = true
      mod.save
      expect(page_c.reload).to be_locked_for @student
    end

    it "includes a future unlock date" do
      course_with_student active_all: true
      page = @course.wiki_pages.create! title: "page"
      mod = @course.context_modules.create name: "teh module", unlock_at: 1.week.from_now
      mod.add_item type: "wiki_page", id: page.id
      mod.workflow_state = "unpublished"
      mod.save!
      expect(page.reload.locked_for?(@student)[:context_module]["unlock_at"]).to eq mod.unlock_at
    end

    it "doesn't reference an expired unlock-at date" do
      course_with_student active_all: true
      page = @course.wiki_pages.create! title: "page"
      mod = @course.context_modules.create name: "teh module", unlock_at: 1.week.ago
      mod.add_item type: "wiki_page", id: page.id
      mod.workflow_state = "unpublished"
      mod.save!
      expect(page.reload.locked_for?(@student)).not_to have_key :unlock_at
    end

    context "differentiated modules" do
      before(:once) do
        course_with_student(active_all: true)
        @page = @course.wiki_pages.create!(title: "page")
      end

      shared_examples_for "locking pages" do
        it "is unlocked by default" do
          expect(learning_object.locked_for?(@student)).to be_falsey
        end

        it "is unlocked for past unlock_at date" do
          timestamp = 1.week.ago
          differentiable.update(unlock_at: timestamp)
          expect(learning_object.locked_for?(@student)).to be_falsey
        end

        it "is unlocked for future lock_at date" do
          timestamp = 1.week.from_now
          differentiable.update(lock_at: timestamp)
          expect(learning_object.locked_for?(@student)).to be_falsey
        end

        it "is locked for future unlock_at date" do
          timestamp = 1.week.from_now
          differentiable.update(unlock_at: timestamp)
          lock_info = learning_object.locked_for?(@student)
          expect(lock_info).to be_truthy
          expect(lock_info[:unlock_at]).to eq timestamp
        end

        it "is locked for past lock_at date" do
          timestamp = 1.week.ago
          differentiable.update(lock_at: timestamp)
          lock_info = learning_object.locked_for?(@student)
          expect(lock_info).to be_truthy
          expect(lock_info[:lock_at]).to eq timestamp
        end

        it "locks for unpublished module" do
          cm = @course.context_modules.create!(name: "module", workflow_state: "unpublished")
          cm.add_item(type: "wiki_page", id: @page.id)
          learning_object.update!(could_be_locked: true)
          lock_info = learning_object.locked_for?(@student)
          expect(lock_info).to be_truthy
        end

        it "locks for student with override" do
          timestamp = 1.week.from_now
          ao = differentiable.assignment_overrides.create!(unlock_at: timestamp, unlock_at_overridden: true)
          ao.assignment_override_students.create!(user: @student)
          lock_info = learning_object.locked_for?(@student)
          expect(lock_info).to be_truthy
          expect(lock_info[:unlock_at]).to eq timestamp
        end

        it "unlocks for student with override" do
          differentiable.update(lock_at: 1.week.ago)
          ao = differentiable.assignment_overrides.create!(lock_at: 1.week.from_now, lock_at_overridden: true)
          ao.assignment_override_students.create!(user: @student)
          lock_info = learning_object.locked_for?(@student)
          expect(lock_info).to be_falsey
        end

        it "is unlocked for a teacher with concluded term enrollment" do
          concluded_teacher_term = Account.default.enrollment_terms.create!(name: "concluded")
          concluded_teacher_term.set_overrides(Account.default, "TeacherEnrollment" => { start_at: "2014-12-01", end_at: "2014-12-31" })
          @course.update(enrollment_term: concluded_teacher_term)
          @course.enroll_user(@user, "TeacherEnrollment", enrollment_state: "active")

          differentiable.update(lock_at: 1.week.ago)
          lock_info = learning_object.locked_for?(@student)
          expect(lock_info).to be_truthy

          lock_info = learning_object.locked_for?(@user, check_policies: true)
          expect(lock_info).to be_falsey
        end
      end

      let(:learning_object) { @page }
      let(:differentiable) { @page }

      it_behaves_like "locking pages"
    end
  end

  describe "revised_at" do
    before(:once) do
      Timecop.freeze(1.hour.ago) do
        course_factory
        @page = @course.wiki_pages.create! title: "page"
        @old_timestamp = @page.revised_at
      end
    end

    it "changes when the page title changes" do
      @page.title = "changed"
      @page.save!
      expect(@page.reload.revised_at).to be > @old_timestamp
    end

    it "changes when the content changes" do
      @page.body = "changed"
      @page.save!
      expect(@page.reload.revised_at).to be > @old_timestamp
    end

    it "changes when the page is published" do
      @page.update!(workflow_state: "unpublished")
      @old_timestamp = @page.reload.revised_at
      expect(@page.unpublished?).to be true
      @page.publish!
      expect(@page.reload.revised_at).to be > @old_timestamp
    end

    it "doesn't change when the page is touched" do
      @page.touch
      expect(@page.updated_at).to be > @old_timestamp
      expect(@page.reload.revised_at).to eq @old_timestamp
    end
  end

  describe "visible_to_students_in_course_with_da" do
    before :once do
      @course = course_factory(active_course: true)
      @page_unassigned = wiki_page_model(title: "plain old page", course: @course)
      @page_assigned = wiki_page_model(title: "restricted page", course: @course, only_visible_to_overrides: true)
      @student1, @student2 = create_users(2, return_type: :record)

      @section = @course.course_sections.create!(name: "test section")
      student_in_section(@section, user: @student1)
      @page_assigned.assignment_overrides.create!(set: @section)

      @course.enroll_student(@student2, enrollment_state: "active")
      @course.reload
    end

    it "returns pages assigned to everyone" do
      expect(WikiPage.visible_to_students_in_course_with_da([@student2.id], [@course.id]))
        .to include @page_unassigned
    end

    it "excludes pages restricted to another section" do
      expect(WikiPage.visible_to_students_in_course_with_da([@student2.id], [@course.id]))
        .not_to include @page_assigned
    end

    it "returns pages assigned to the student’s section" do
      expect(WikiPage.visible_to_students_in_course_with_da([@student1.id], [@course.id]))
        .to include @page_assigned, @page_unassigned
    end
  end

  describe ".url_for" do
    subject { WikiPage.url_for(title) }

    let(:title) { "" }

    describe "when called with latin charactes" do
      let(:title) { "Hello, world!" }

      it { is_expected.to eq "hello-world" }
    end

    describe "when called with Katakana characters" do
      let(:title) { "グループ映画プロジェクトの概要" }

      it { is_expected.to eq "グループ映画プロジェクトの概要" }
    end

    describe "when it is called with Katakana chars mixed with others" do
      describe "when called with Katakana characters" do
        let(:title) { "グループ映画プロジェクトの概要hi" }

        it { is_expected.to eq "グループ映画プロジェクトの概要hi" }
      end
    end

    describe "when called with nil" do
      let(:title) { nil }

      it { is_expected.to be_nil }
    end

    describe "when called with empty string" do
      let(:title) { "" }

      it { is_expected.to eq "" }
    end
  end

  describe ".reinterpret_version_yaml" do
    it "replaces the unescaped media comments" do
      bad_yaml = <<~YAML
        ---
        id: 787500
        wiki_id: 15160
        title: "\\U0001F4D8\\U0001F4D5Ss10.20 | Social Studies: Warm Up - Las Cruces, New Mexico"
        body: "<p style=\\"text-align: center;\\"><a id="media_comment_m-5Ej8kqbPvbAhbBX7zWCEtynxijhqH27P" class="instructure_inline_media_comment audio_comment" data-media_comment_type="audio" data-alt="" href="/media_objects/m-5Ej8kqbPvbAhbBX7zWCEtynxijhqH27P"/></p>\\r\
        <p style=\\"text-align: center;\\"> </p>\\r\
        <p
          style=\\"text-align: center;\\"><span style=\\"font-size: 18pt;\\">Geography is the
          study of Earth and its land, water, air and people. We are concentrating on learning
          about the physical features, climate and natural resources that affect an area and
          its people.</span></p>\\r\
          center;\\"> </p>"
        user_id:#{" "}
        created_at: !ruby/object:ActiveSupport::TimeWithZone
          utc: &1 2020-11-05 20:24:57.390301492 Z
          zone: &2 !ruby/object:ActiveSupport::TimeZone
            name: Etc/UTC
          time: *1
        updated_at: !ruby/object:ActiveSupport::TimeWithZone
          utc: *1
          zone: *2
          time: *1
        url: ss10-dot-20-|-social-studies-warm-up-las-cruces-new-mexico
        protected_editing: false
        revised_at: !ruby/object:ActiveSupport::TimeWithZone
          utc: &3 2020-11-05 20:24:57.386639804 Z
          zone: *2
          time: *3
        context_id: 23167
        context_type: Course
        root_account_id: 1
      YAML
      good_yaml = WikiPage.reinterpret_version_yaml(bad_yaml)
      expect(good_yaml).to include("style=\\\"text-align: center;\\\">")
      expect(good_yaml).to include("<a id=\\\"media_comment_m-5Ej8kqbPvbAhbBX7zWCEtynxijhqH27P\\\"")
    end

    it "isn't overly greedy in matching other anchor tags" do
      bad_yaml = <<~YAML
        ---
        id: 19903
        wiki_id: 513
        title: Jason otitis media treatment
        body: "<ul>\\r\\n
                        <li\n  class=\\"distractors\\"><a class=\\"radio_link\\" href=\\"#\\">Yes</a></li>\\r\\n
                        <li class=\\"distractors\\"><a\n  class=\\"radio_link answer\\" href=\\"#\\">No</a></li>\\r\\n
                      </ul>\\r\\n</div>\\r\\n
                      <div class=\\"col-md-4\\">
                        <img\n  src=\\"/courses/348/files/102814/preview\\" alt=\\"Antibiotics\\" width=\\"100%\\"\n  height=\\"auto\\" data-api-endpoint=\\"https://dev.iheed.org/api/v1/courses/328/files/41094\\"\n  data-api-returntype=\\"File\\">
                      </div>\\r\\n
                    </div>\\r\\n
                    <div class=\\"feedback\\">\\r\\n
                      <p>Jason\n  does not need antibiotics at this time. He is not systemically unwell, he has no\n  high-risk complications and there is no discharge from his ear.</p>\\r\\n
                    </div>\\r\\n
                    <div\n  class=\\"feedback correct\\">\\r\\n<p>Correct.</p>\\r\\n</div>\\r\\n
                    <div class=\\"feedback\n  incorrect\\">\\r\\n<p>Incorrect.</p>\\r\\n</div>\\r\\n
                  </div>\\r\\n
                </div>\\r\\n<div class=\\"content-box\\">\\r\\n<div\n  class=\\"grid-row spacer center-xs\\">\\r\\n
                <div class=\\"col-md-4 text-left\\">\\r\\n<p\n  class=\\"text-info\\">Listen to the audio to hear the advice you give Laura about\n  what to do next.</p>\\r\\n</div>\\r\\n<div class=\\"col-md-4\\">
                <a id="media_comment_m-52Qmsrg9rxySvtzA6e9VdzxrB9FHZBVx" class="instructure_inline_media_comment audio_comment" href="/media_objects/m-52Qmsrg9rxySvtzA6e9VdzxrB9FHZBVx"/>"
      YAML
      good_yaml = WikiPage.reinterpret_version_yaml(bad_yaml)
      expect(good_yaml).to include("<a id=\\\"media_comment_m-52Qmsrg9rxySvtzA6e9VdzxrB9FHZBVx\\\"")
    end
  end

  describe "url" do
    before :once do
      course_factory(active_all: true)
      @page = @course.wiki_pages.create!(title: "original-name")
      @lookup = @page.wiki_page_lookups.create!(slug: "new-name")
      @page.current_lookup = @lookup
      @page.save!
    end

    context "when permanent_page_links flag is disabled" do
      before :once do
        Account.site_admin.disable_feature!(:permanent_page_links)
      end

      it "returns the page's url attribute" do
        expect(@page.url).to eq("original-name")
      end
    end

    context "when permanent_page_links flag is enabled" do
      before :once do
        Account.site_admin.enable_feature!(:permanent_page_links)
      end

      it "returns the page's current lookup's slug" do
        expect(@page.url).to eq("new-name")
      end

      it "returns the page's url attribute if current lookup is nil" do
        @page.current_lookup = nil
        @page.save!
        expect(@page.url).to eq("original-name")
      end
    end
  end

  describe "visible_ids_by_user and visible_to_user_in_courses" do
    before :once do
      @course1 = course_factory(active_all: true)
      @page1 = @course1.wiki_pages.create!(title: "page1")
      @page2 = @course1.wiki_pages.create!(title: "page2", only_visible_to_overrides: true)
      @student1 = student_in_course(active_all: true).user
      @student2 = student_in_course(active_all: true).user
    end

    def assert_visible(user, pages)
      visible_ids_by_user = WikiPage.visible_ids_by_user({ user_id: [user.id], course_id: [@course1.id] })
      visible_to_user = WikiPage.visible_to_user_in_courses(user.id, [@course1.id]).pluck(:id)
      expect(visible_ids_by_user[user.id]).to contain_exactly(*pages.map(&:id))
      expect(visible_to_user).to contain_exactly(*pages.map(&:id))
    end

    it "includes unrestricted pages by default" do
      assert_visible(@student1, [@page1])
      assert_visible(@student2, [@page1])
    end

    it "visible_ids_by_user includes pages for all students" do
      @page3 = @course1.wiki_pages.create!(title: "page3")
      visible_ids_by_user = WikiPage.visible_ids_by_user({ user_id: [@student1.id, @student2.id], course_id: [@course1.id] })
      pages_result = [@page1, @page3].map(&:id)
      expect(visible_ids_by_user[@student1.id]).to contain_exactly(*pages_result)
      expect(visible_ids_by_user[@student2.id]).to contain_exactly(*pages_result)
    end

    it "includes restricted pages if the user has an override" do
      override = @page2.assignment_overrides.create!
      override.assignment_override_students.create!(user: @student1)
      assert_visible(@student1, [@page1, @page2])
      assert_visible(@student2, [@page1])
    end

    it "includes pages after removing restrictions" do
      @page2.update!(only_visible_to_overrides: false)
      assert_visible(@student1, [@page1, @page2])
      assert_visible(@student2, [@page1, @page2])
    end

    it "does not include pages from another course" do
      course2 = course_factory(active_all: true)
      course2.wiki_pages.create!(title: "page3")
      student_in_course(course: course2, user: @student1, active_all: true)
      visible_ids_by_user = WikiPage.visible_ids_by_user({ user_id: [@student1.id], course_id: [@course1.id] })
      expect(visible_ids_by_user[@student1.id]).to contain_exactly(@page1.id)
    end

    context "differentiated modules" do
      it "excludes restricted pages without an override" do
        @page1.update!(only_visible_to_overrides: true)
        assert_visible(@student1, [])
        assert_visible(@student2, [])
      end

      it "includes restricted pages when the user has an override" do
        @page1.update!(only_visible_to_overrides: true)
        override = @page1.assignment_overrides.create!
        override.assignment_override_students.create!(user: @student1)
        assert_visible(@student1, [@page1])
        assert_visible(@student2, [])
      end

      it "includes all pages where the user has an override" do
        @page1.update!(only_visible_to_overrides: true)
        page_override = @page1.assignment_overrides.create!
        page_override.assignment_override_students.create!(user: @student1)
        page_override.assignment_override_students.create!(user: @student2)
        assignment_override = @page2.assignment_overrides.create!
        assignment_override.assignment_override_students.create!(user: @student1)
        assert_visible(@student1, [@page1, @page2])
        assert_visible(@student2, [@page1])
      end

      it "does not include pages from another course" do
        course2 = course_factory(active_all: true)
        course2.wiki_pages.create!(title: "page3")
        student_in_course(course: course2, user: @student1, active_all: true)
        assert_visible(@student1, [@page1])
      end
    end
  end

  it_behaves_like "an accessibility scannable resource" do
    let(:course) { course_model }
    let(:valid_attributes) { { title: "Test Page", course: } }
    let(:relevant_attributes_for_scan) { { body: "<p>Lorem ipsum</p>" } }
    let(:irrelevant_attributes_for_scan) { { could_be_locked: true } }
  end

end
