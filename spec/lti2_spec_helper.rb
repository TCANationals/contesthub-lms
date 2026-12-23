# frozen_string_literal: true

#
# Copyright (C) 2017 - present Instructure, Inc.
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

RSpec.shared_context "lti2_spec_helper", shared_context: :metadata do
  let(:account) { Account.create! }
  let(:course) do
    course_with_student(account:, active_all: true)
    @course
  end
  let(:student) { course.student_enrollments.first.user }
  let(:vendor_code) { "com.instructure.test" }
  let(:developer_key) { DeveloperKey.create!(name: "test_key_#{SecureRandom.hex(4)}", redirect_uri: "http://www.example.com/redirect", vendor_code:) }
  let(:product_family) do
    Lti::ProductFamily.create!(
      vendor_code:,
      product_code: "abc",
      vendor_name: "acme",
      root_account: account,
      developer_key:
    )
  end
  let(:tool_proxy_context) { account }
  let(:tool_proxy) { create_tool_proxy(tool_proxy_context) }

  def create_tool_proxy(context, overrides = {})
    tp = Lti::ToolProxy.create!(
      context:,
      guid: SecureRandom.uuid,
      shared_secret: "abc",
      product_family:,
      product_version: "1",
      workflow_state: "active",
      raw_data: {
        "enabled_capability" => overrides[:enabled_capability] || ["Security.splitSecret"],
        "security_contract" => security_contract,
        "tool_profile" => {
          "lti_version" => "LTI-2p0",
          "product_instance" => {
            "guid" => "be42ae52-23fe-48f5-a783-40ecc7ef6d5c",
            "product_info" => {
              "product_version" => "1.0",
              "product_family" => {
                "code" => "abc",
                "vendor" => {
                  "code" => "123",
                  "vendor_name" => {
                    "default_value" => "acme"
                  },
                  "description" => {
                    "default_value" => "example vendor"
                  }
                }
              },
              "description" => {
                "default_value" => "example product"
              },
              "product_name" => {
                "default_value" => "learn abc's"
              }
            }
          },
          "base_url_choice" => [
            {
              "default_base_url" => "https://www.samplelaunch.com",
              "selector" => {
                "applies_to" => [
                  "MessageHandler"
                ]
              }
            }
          ],
          "resource_handler" => [
            {
              "resource_type" => {
                "code" => "code"
              },
              "resource_name" => {
                "default_value" => "resource name",
                "key" => ""
              },
              "message" => [
                {
                  "message_type" => "message_type",
                  "path" => "https://www.samplelaunch.com/blti"
                }
              ]
            },
          ],
          "service_offered" => []
        }
      },
      lti_version: "1"
    )

    Lti::ToolProxyBinding.where(context_id: context.id,
                                context_type: context.class.to_s,
                                tool_proxy_id: tp).first_or_create!
    tp
  end

  let(:resource_handler) do
    Lti::ResourceHandler.create!(
      resource_type_code: "code",
      name: "resource name",
      tool_proxy:
    )
  end
  let(:message_handler) do
    Lti::MessageHandler.create!(
      message_type: "basic-lti-launch-request",
      launch_path: "https://www.samplelaunch.com/blti",
      resource_handler:,
      tool_proxy:
    )
  end
  let(:tool_proxy_binding) do
    Lti::ToolProxyBinding.where(context_id: tool_proxy_context,
                                context_type: tool_proxy_context.class.to_s,
                                tool_proxy_id: tool_proxy).first_or_create!
  end
  let(:tool_profile) do
    {
      "lti_version" => "LTI-2p0",
      "product_instance" => {
        "guid" => "be42ae52-23fe-48f5-a783-40ecc7ef6d5c",
        "product_info" => {
          "product_version" => "1.0",
          "product_family" => {
            "code" => "course navigation reference tool",
            "vendor" => {
              "code" => "Instructure.com",
              "vendor_name" => {
                "default_value" => "Instructure"
              },
              "description" => {
                "default_value" => "Canvas Learning Management System"
              }
            }
          },
          "description" => {
            "default_value" => "LTI 2.1 tool provider reference implementation"
          },
          "product_name" => {
            "default_value" => "course navigation reference tool"
          }
        }
      },
      "base_url_choice" => [{
        "default_base_url" => "https://tool.example.org",
        "selector" => {
          "applies_to" => ["MessageHandler"]
        }
      }],
      "resource_handler" => [{
        "resource_type" => {
          "code" => "sumbissions"
        },
        "resource_name" => {
          "default_value" => "Course Navigation Tool", "key" => ""
        },
        "message" => [{
          "message_type" => "basic-lti-launch-request",
          "path" => "/submission/index",
          "enabled_capability" => ["Canvas.placements.accountNavigation", "Canvas.placements.courseNavigation"],
          "parameter" => []
        }]
      },
                             {
                               "resource_type" => {
                                 "code" => "placements"
                               },
                               "resource_name" => {
                                 "default_value" => "Course Navigation Tool", "key" => ""
                               },
                               "message" => [{
                                 "message_type" => "basic-lti-launch-request",
                                 "path" => "/navigation",
                                 "enabled_capability" => ["Canvas.placements.userNavigation"],
                                 "parameter" => []
                               }]
                             }],
      "service_offered" => [{
        "endpoint" => "https://tool.example.org/activity",
        "action" => ["POST"],
        "@id" => "https://tool.example.org/lti/v2/services#example.Activity",
        "@type" => "RestService"
      }]
    }
  end
  let(:security_contract) do
    {
      "tp_half_shared_secret" => "shared-secret",
      "tool_service" => [
        { "service" => "vnd.Canvas.GroupIndex",
          "action" => ["GET"],
          "@type" => "RestServiceProfile" }
      ]
    }
  end
end
