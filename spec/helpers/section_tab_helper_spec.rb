# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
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

describe SectionTabHelper do
  before do
    stub_const("SectionTabHelperSpec", Class.new { include SectionTabHelper })
  end

  let_once(:course) { course_model }

  describe "AvailableSectionTabs" do
    let_once(:current_user) { course.users.first }
    let_once(:domain_root_account) { LoadAccount.default_domain_root_account }
    before do
      user_session(current_user)
    end

    describe "#to_a" do
      context "when context !tabs_available" do
        let(:available_section_tabs) do
          SectionTabHelperSpec::AvailableSectionTabs.new(
            Object.new, current_user, domain_root_account, session
          )
        end

        it "returns an empty array" do
          a = available_section_tabs.to_a
          expect(a).to be_a Array
          expect(a).to be_empty
        end
      end

      context "when context has tabs_available" do
        let(:bad_tab) { { label: "bad tab" } }
        before do
          tabs = Course.default_tabs + [bad_tab]
          allow(course).to receive(:tabs_available).and_return(tabs)
        end

        let(:available_section_tabs) do
          SectionTabHelperSpec::AvailableSectionTabs.new(
            course, current_user, domain_root_account, session
          )
        end

        it "returns a non-empty array" do
          expect(available_section_tabs.to_a).to be_a Array
          expect(available_section_tabs.to_a).not_to be_empty
        end

        it "excludes tabs without label & href elements" do
          expect(available_section_tabs.to_a).not_to include(bad_tab)
        end

        context "and Accessibility Checker is available" do
          before do
            allow(course).to receive(:tabs_available).and_call_original
            account_admin_user_with_role_changes(role_changes: { manage_courses: true })
          end

          let(:available_section_tabs) do
            SectionTabHelperSpec::AvailableSectionTabs.new(
              course, current_user, course.account, session
            )
          end

          it "uncaches tabs when a11y_checker account-level FF is updated" do
            enable_cache do
              expect(course).to receive(:tabs_available).twice.and_call_original
              course.account.disable_feature!(:a11y_checker)
              course.set_feature_flag!(:a11y_checker_eap, "on")

              tabs_without_a11y = available_section_tabs.to_a
              a11y_tab = tabs_without_a11y.find { |tab| tab[:id] == Course::TAB_ACCESSIBILITY }
              expect(a11y_tab).to be_nil
              course.remove_instance_variable(:@tabs_available) if course.instance_variable_defined?(:@tabs_available)

              course.account.enable_feature!(:a11y_checker)
              tabs_with_a11y = available_section_tabs.to_a
              a11y_tab = tabs_with_a11y.find { |tab| tab[:id] == Course::TAB_ACCESSIBILITY }
              expect(a11y_tab).not_to be_nil
            end
          end

          it "uncaches tabs when a11y_checker_eap course-level FF is updated" do
            enable_cache do
              expect(course).to receive(:tabs_available).twice.and_call_original
              course.account.enable_feature!(:a11y_checker)
              course.set_feature_flag!(:a11y_checker_eap, "off")

              tabs_without_a11y = available_section_tabs.to_a
              a11y_tab = tabs_without_a11y.find { |tab| tab[:id] == Course::TAB_ACCESSIBILITY }
              expect(a11y_tab).to be_nil
              course.remove_instance_variable(:@tabs_available) if course.instance_variable_defined?(:@tabs_available)

              course.set_feature_flag!(:a11y_checker_eap, "on")
              tabs_with_a11y = available_section_tabs.to_a
              a11y_tab = tabs_with_a11y.find { |tab| tab[:id] == Course::TAB_ACCESSIBILITY }
              expect(a11y_tab).not_to be_nil
            end
          end
        end

        context "template course" do
          let_once(:template_current_user) { account_admin_user }
          let_once(:template_course) { Course.create!(account: domain_root_account, template: true) }
          let(:tabs_available) do
            SectionTabHelperSpec::AvailableSectionTabs.new(
              template_course, template_current_user, domain_root_account, session
            )
          end

          it "does not include TAB_PEOPLE if template?" do
            template_course.update!(template: true)
            expect(tabs_available.to_a.pluck(:id)).not_to include(Course::TAB_PEOPLE)
          end
        end

        context "and tabs include TAB_FILES" do
          let(:available_section_tabs) do
            SectionTabHelperSpec::AvailableSectionTabs.new(
              course, @student, domain_root_account, session
            )
          end

          before do
            course_with_student({ course: @course })
            allow(course).to receive(:tabs_available).and_return(Course.default_tabs)
          end

          it "includes TAB_FILES if limited access for students is disabled on account" do
            expect(available_section_tabs.to_a.pluck(:id)).to include(Course::TAB_FILES)
          end

          it "includes TAB_FILES if limited access for students is enabled on account and context is not a Course" do
            available_section_tabs = SectionTabHelperSpec::AvailableSectionTabs.new(
              domain_root_account, account_admin_user, domain_root_account, session
            )
            expect(available_section_tabs.to_a.pluck(:id)).to include(Course::TAB_FILES)
          end

          it "does not include TAB_FILES if limited access for students is enabled on account and context is a Course" do
            course.account.root_account.enable_feature!(:allow_limited_access_for_students)
            course.account.settings[:enable_limited_access_for_students] = true
            course.account.save!
            expect(available_section_tabs.to_a.pluck(:id)).not_to include(Course::TAB_FILES)
          end
        end
      end
    end
  end

  describe "SectionTabTag" do
    # has screenreader
    let_once(:tab_assignments) do
      Course.default_tabs.find do |tab|
        tab[:id] == Course::TAB_ASSIGNMENTS
      end
    end
    # does not have screenreader
    let_once(:tab_pages) do
      Course.default_tabs.find do |tab|
        tab[:id] == Course::TAB_PAGES
      end
    end
    let(:new_window_tab) do
      {
        id: 1,
        label: "my_tab",
        css_class: "my_class",
        href: :course_assignment_path,
        external: true,
        target: "_blank",
        args: [1, 1]
      }
    end

    describe "#a_classes" do
      it "is an array including tab css_class" do
        tag = SectionTabHelperSpec::SectionTabTag.new(
          tab_assignments, course
        )
        expect(tag.a_classes).to be_a Array
        expect(tag.a_classes).to include tab_assignments[:css_class]
        expect(tag.a_classes).not_to include "active"
      end

      it "includes `active` class if tab is active" do
        tag = SectionTabHelperSpec::SectionTabTag.new(
          tab_assignments, course, tab_assignments[:css_class]
        )

        expect(tag.a_classes).to include "active"
      end
    end

    describe "#a_attributes" do
      it "includes keys href & class" do
        tag = SectionTabHelperSpec::SectionTabTag.new(
          tab_pages, course
        )

        expect(tag.a_attributes.keys).to include(:href, :class)
      end

      it "includes a target if tab has the target attribute" do
        tag = SectionTabHelperSpec::SectionTabTag.new(new_window_tab, course)
        expect(tag.a_attributes[:target]).to eq "_blank"
      end

      it "does not include aria-current if tab is not active" do
        tag = SectionTabHelperSpec::SectionTabTag.new(new_window_tab, course)
        expect(tag.a_attributes[:"aria-current"]).to be_nil
      end

      it "includes aria-current if tab is active" do
        tag = SectionTabHelperSpec::SectionTabTag.new(new_window_tab, course, new_window_tab[:css_class])
        expect(tag.a_attributes[:"aria-current"]).to eq "page"
      end

      it "includes rel='noopener noreferrer' for nav menu link tabs" do
        nav_menu_link_tab = new_window_tab.merge(
          id: "nav_menu_link_123",
          href: :nav_menu_link_url,
          args: ["https://example.com"],
          external: true
        )
        tag = SectionTabHelperSpec::SectionTabTag.new(nav_menu_link_tab, course)
        expect(tag.a_attributes[:rel]).to eq "noopener noreferrer"
      end

      it "uses tab id for external link a_id" do
        external_tab = new_window_tab.merge(
          id: "nav_menu_link_123",
          external: true
        )
        tag = SectionTabHelperSpec::SectionTabTag.new(external_tab, course)
        expect(tag.a_attributes[:id]).to eq "nav_menu_link_123-link"
      end
      it "uses label-based id for non-external tabs" do
        regular_tab = tab_assignments.merge(label: "My Assignments")
        tag = SectionTabHelperSpec::SectionTabTag.new(regular_tab, course)
        expect(tag.a_attributes[:id]).to eq "my-assignments-link"
      end
    end

    describe "#a_tag" do
      context "when tab is not hidden" do
        let(:string) do
          SectionTabHelperSpec::SectionTabTag.new(
            tab_assignments, course
          ).a_tag
        end
        let(:html) { Nokogiri::HTML5.fragment(string).children[0] }

        it "is an a tag" do
          expect(html.name).to eq "a"
        end

        it "includes text from tab label" do
          expect(html.text).to eq tab_assignments[:label]
        end

        it "does not include icon indicating it is off" do
          icon = html.xpath("i")
          expect(icon).to be_empty
        end

        it "has an id with the label" do
          expect(html.attributes["id"].value).to eq "#{tab_assignments[:label].downcase}-link"
        end
      end

      context "when tab is unused" do
        let(:string) do
          SectionTabHelperSpec::SectionTabTag.new(
            tab_assignments.merge(hidden_unused: true), course
          ).a_tag
        end
        let(:html) { Nokogiri::HTML5.fragment(string).children[0] }

        it "has a tooltip" do
          expect(html.attributes).to include("data-tooltip")
          expect(html.attributes).to include("data-html-tooltip-title")
          expect(html.attributes["data-html-tooltip-title"].value).to eq "No content. Not visible to students"
        end

        it "includes icon indicating it is not visible to students" do
          icon = html.xpath('i[contains(@class, "nav-icon")]')[0]
          expect(icon.attributes["class"].value).to include("icon-off")
        end
      end

      context "when tab is hidden" do
        let(:string) do
          SectionTabHelperSpec::SectionTabTag.new(
            tab_assignments.merge(hidden: true), course
          ).a_tag
        end
        let(:html) { Nokogiri::HTML5.fragment(string).children[0] }

        it "has a tooltip" do
          expect(html.attributes).to include("data-tooltip")
          expect(html.attributes).to include("data-html-tooltip-title")
          expect(html.attributes["data-html-tooltip-title"].value).to eq "Disabled. Not visible to students"
        end

        it "includes icon indicating it is not visible to students" do
          icon = html.xpath('i[contains(@class, "nav-icon")]')[0]
          expect(icon.attributes["class"].value).to include("icon-off")
        end
      end

      context "when tab is neither hidden nor unused" do
        let(:string) do
          SectionTabHelperSpec::SectionTabTag.new(
            tab_assignments.merge, course
          ).a_tag
        end
        let(:html) { Nokogiri::HTML5.fragment(string).children[0] }

        it "does not have a title attribute" do
          expect(html.attributes).not_to include("title")
        end
      end

      context "new tabs" do
        let(:string) do
          SectionTabHelperSpec::SectionTabTag.new(
            tab_assignments.merge, course
          ).a_tag
        end

        it "includes a new-tab-indicator span for new tabs" do
          stub_const("SectionTabHelper::SectionTabTag::NEW_TABS", %w[assignments])
          expect(string).to include("new-tab-indicator")
        end

        it "does not include the new-tab-indicator for tabs not marked as new" do
          stub_const("SectionTabHelper::SectionTabTag::NEW_TABS", %w[other_stuff])
          expect(string).not_to include("new-tab-indicator")
        end
      end

      context "when tab is a nav menu link" do
        let(:nav_menu_link_tab) do
          NavMenuLinkTabs.make_tab(
            id: "nav_menu_link_123",
            label: "External Resource",
            url: "https://example.com",
            link_context_type: "course"
          )
        end
        let(:string) do
          SectionTabHelperSpec::SectionTabTag.new(nav_menu_link_tab, course).a_tag
        end
        let(:html) { Nokogiri::HTML5.fragment(string).children[0] }

        it "includes external link icon" do
          icon = html.xpath('i[contains(@class, "icon-external-link")]')[0]
          expect(icon).not_to be_nil
          expect(icon.attributes["aria-hidden"].value).to eq "true"
          expect(icon.attributes["role"].value).to eq "presentation"
        end

        it "has rel='noopener noreferrer' attribute" do
          expect(html.attributes["rel"].value).to eq "noopener noreferrer"
        end

        it "has target='_blank' attribute" do
          expect(html.attributes["target"].value).to eq "_blank"
        end
      end
    end

    describe "#li_classes" do
      it "returns an array including element `section`" do
        tag = SectionTabHelperSpec::SectionTabTag.new(
          tab_assignments, course
        )
        expect(tag.li_classes).to be_a Array
        expect(tag.li_classes).to include("section")
      end

      it "includes `section-hidden` if tab is hidden" do
        tag = SectionTabHelperSpec::SectionTabTag.new(
          tab_assignments.merge(hidden: true), course
        )

        expect(tag.li_classes).to include("section-hidden")
      end
    end

    describe "#to_html" do
      let(:string) do
        SectionTabHelperSpec::SectionTabTag.new(
          tab_assignments, course
        ).to_html
      end
      let(:html) { Nokogiri::HTML5.fragment(string).children[0] }

      it "is an li tag" do
        expect(html.name).to eq "li"
      end

      it "includes a nested a tag" do
        expect(html.children.any? do |child|
          child.name == "a"
        end).to be_truthy
      end
    end
  end
end
