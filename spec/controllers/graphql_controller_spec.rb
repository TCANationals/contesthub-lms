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
#

describe GraphQLController do
  before :once do
    student_in_course(user: user_with_pseudonym)
  end

  context "graphiql" do
    it "requires a user" do
      get :graphiql
      expect(response.location).to match(%r{/login$})
    end

    it "works in production for normal users" do
      allow(Rails.env).to receive(:production?).and_return(true)
      user_session(@student)
      get :graphiql
      expect(response).to have_http_status :ok
    end

    it "works in production for site admins" do
      allow(Rails.env).to receive(:production?).and_return(true)
      site_admin_user(active_all: true)
      user_session(@user)
      get :graphiql
      expect(response).to have_http_status :ok
    end

    it "works" do
      user_session(@student)
      get :graphiql
      expect(response).to have_http_status :ok
    end
  end

  context "graphql, without a session" do
    it "does not accept client query text under an anonymous persisted operation name" do
      Account.default.enable_feature!(:graphql_persisted_queries)
      allow(controller).to receive(:in_app?).and_return(false)
      post :execute, params: { operationName: "GetModulesQuery", query: "{ __typename }" }, format: :json
      expect(response).to be_unauthorized
    end

    it "requires a user" do
      post :execute, params: { query: "{}" }, format: :json
      expect(response).to be_unauthorized
    end
  end

  context "graphql" do
    before { user_session(@student) }

    it "works" do
      post :execute, params: { query: '{ course(id: "1") { id } }' }, format: :json
      expect(response.parsed_body["errors"]).to be_blank
      expect(response.parsed_body["data"]).not_to be_blank
    end

    context "CreateSubmission" do
      before do
        Setting.set("enable_page_views", "db")
        @course = course_factory(name: "course", active_course: true)
        student_in_course(active_all: true, course: @course)
        user_session(@student)

        @assignment = @course.assignments.create!(
          name: "assignment",
          due_at: 5.days.ago,
          points_possible: 10,
          submission_types: "online_text_entry"
        )

        @test_query = <<~GQL
          mutation CreateSubmission($assignmentLid: ID!, $type: OnlineSubmissionType!, $body: String!) {
            createSubmission(input: {
              assignmentId: $assignmentLid
              submissionType: $type
              body: $body
            }) {
              submission {
                _id
                attempt
              }
              errors {
                attribute
                message
              }
            }
          }
        GQL

        @test_variables = {
          assignmentLid: @assignment.id,
          body: "<p>test</p>",
          type: "online_text_entry"
        }

        # need this for the page view to be assigned a proper request_id
        RequestContext::Generator.new(->(_env) { [200, {}, []] }).call({})
      end

      it "logs a page view for CreateSubmission" do
        expect { post :execute, params: { query: @test_query, operationName: "CreateSubmission", variables: @test_variables }, format: :json }.to change { PageView.count }.by(1)

        expect(PageView.last.participated).to be(true)
      end

      it "does not log a page view for CreateSubmission when graphql error (user has no permission)" do
        usr = user_model
        user_session(usr)

        expect { post :execute, params: { query: @test_query, operationName: "CreateSubmission", variables: @test_variables }, format: :json }.not_to change { PageView.count }
      end

      it "does not log a page view for CreateSubmission if generic graphql error" do
        allow(GraphQLTuning).to receive(:max_complexity).and_return(1)

        expect { post :execute, params: { query: @test_query, operationName: "CreateSubmission", variables: @test_variables }, format: :json }.not_to change { PageView.count }
      end
    end

    context "datadog metrics" do
      before { allow(InstStatsd::Statsd).to receive(:increment).and_call_original }

      def expect_increment(metric, tags)
        expect(InstStatsd::Statsd).to have_received(:increment).with(metric, tags:)
      end

      context "for first-party queries" do
        def mark_first_party(request)
          request.headers["GraphQL-Metrics"] = "true"
        end

        it "counts each operation and query top-level field" do
          mark_first_party(request)
          test_query = <<~GQL
            query GetStuff {
              course(id: "1") { name }
              assignment(id: "1") { name }
              legacyNode(type: User, id: "1") {
                ... on User { email }
              }
            }
          GQL
          post :execute, params: { query: test_query }, format: :json
          expect_increment("graphql.operation.count", operation_name: "GetStuff")
          expect_increment("graphql.query.count", operation_name: "GetStuff", field: "course")
          expect_increment("graphql.query.count", operation_name: "GetStuff", field: "assignment")
          expect_increment("graphql.query.count", operation_name: "GetStuff", field: "legacyNode")
        end

        it "counts unnamed operations" do
          mark_first_party(request)
          test_query = <<~GQL
            query {
              course(id: "1") { name }
              assignment(id: "1") { name }
            }
          GQL
          post :execute, params: { query: test_query }, format: :json
          expect_increment("graphql.operation.count", operation_name: "unnamed")
          expect_increment("graphql.query.count", operation_name: "unnamed", field: "course")
          expect_increment("graphql.query.count", operation_name: "unnamed", field: "assignment")
        end

        it "counts each mutation top-level field" do
          mark_first_party(request)
          test_query = <<~GQL
            mutation {
              createAssignment(input: {courseId: "1", name: "Do my bidding"}) {
                assignment { name }
              }
              updateAssignment(input: {id: "1", name: "Do it good"}) {
                assignment { name }
              }
            }
          GQL
          post :execute, params: { query: test_query }, format: :json
          expect_increment("graphql.operation.count", operation_name: "unnamed")
          expect_increment("graphql.mutation.count", operation_name: "unnamed", field: "createAssignment")
          expect_increment("graphql.mutation.count", operation_name: "unnamed", field: "updateAssignment")
        end
      end

      context "for third-party queries" do
        it "names all operations '3rdparty' and omits hashes" do
          test_query = <<~GQL
            query GetStuff {
              course(id: "1") { name }
            }
          GQL
          post :execute, params: { query: test_query }, format: :json
          expect_increment("graphql.operation.count", operation_name: "3rdparty")
          expect_increment("graphql.query.count", operation_name: "3rdparty", field: "course")
        end
      end
    end

    context "get_context" do
      context "on creating submissions" do
        before do
          @course = Course.create!
          @assignment = @course.assignments.create!
        end

        it "sets context based on the course" do
          params = { operationName: "CreateSubmission", variables: { assignmentLid: @assignment.id } }
          expect { post :execute, params:, format: :json }.to change { subject.context }.from(nil).to(@course)
        end
      end

      context "on other operations" do
        it "does not change the context" do
          params = { operationName: "CreateAssignment" }
          expect { post :execute, params:, format: :json }.not_to change { subject.context }
        end
      end

      context "on invalid context objects" do
        before do
          allow(subject).to receive(:subject) { instance_double(ActiveRecord::Relation, pick: ["User", 1]) }
        end

        it "raises an exception" do
          post :execute, format: :json
          expect(response).to have_http_status(:internal_server_error)
          expect(ErrorReport.last.message).to eq("Can not handle User in GraphQL context")
        end
      end
    end

    it "logs statsd metrics with correct complexity and operation name" do
      allow(GraphQLTuning).to receive(:max_complexity).and_return(1)
      allow(InstStatsd::Statsd).to receive(:distributed_increment)
      allow(InstStatsd::Statsd).to receive(:gauge)
      allow(controller).to receive(:operation_name).and_return("MyQuery")

      post :execute, params: { query: '{ course(id: "1") { id, name } }' }, format: :json

      expect(InstStatsd::Statsd).to have_received(:distributed_increment).with(
        "graphql.errors.exceeds_max_complexity.count",
        tags: { operation_name: "MyQuery" }
      )
      expect(InstStatsd::Statsd).to have_received(:gauge).with(
        "graphql.errors.exceeds_max_complexity.compexity",
        3,
        tags: { operation_name: "MyQuery" }
      )
    end
  end

  describe "#execute error handling" do
    before do
      # Mock the schema execution to return custom error results
      allow_any_instance_of(GraphQLController).to receive(:execute_on) { mocked_result }
      user_session(@student)
    end

    context "when root errors are present" do
      let(:mocked_result) { { "errors" => [{ "message" => "Root error" }] } }

      it "returns root errors in the response" do
        post :execute, params: { query: "{ dummy }" }, format: :json
        expect(response.parsed_body["errors"]).to eq([{ "message" => "Root error" }])
      end
    end

    context "when nested data errors are present and no root errors" do
      let(:mocked_result) do
        {
          "data" => {
            "foo" => { "errors" => [{ "message" => "Nested error" }] },
            "bar" => { "errors" => [] },
            "baz" => { "value" => 1 },
            "qux" => "",
            "quux" => nil,
            "corge" => { "errors" => nil }
          }
        }
      end

      it "returns nested data errors in the response" do
        post :execute, params: { query: "{ dummy }" }, format: :json
        # The controller currently just renders the result, so errors will be in the data structure
        expect(response.parsed_body["data"]["foo"]["errors"]).to eq([{ "message" => "Nested error" }])
      end
    end
  end
end
