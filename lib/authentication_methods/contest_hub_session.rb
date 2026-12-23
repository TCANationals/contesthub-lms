# frozen_string_literal: true

require "net/http"

module AuthenticationMethods
  module ContestHubSession
    # Reserved by contestParticipantCanvasLoginId. Sessions created without a
    # grant (including restored credentials) must not look like staff sessions.
    def self.student?(login_id)
      /\Astudent\.[^@]+\.[^@]+@contesthub\.us\z/i.match?(login_id)
    end

    def self.exchange(login_id, ticket)
      handle = post("exchange", login_id, ticket)&.[]("X-ContestHub-Session")
      handle if token?(handle)
    end

    def self.active?(login_id, handle)
      post("check", login_id, handle).present?
    end

    def self.token?(value)
      value.is_a?(String) && value.match?(/\A[a-f0-9-]{36}\z/)
    end
    private_class_method :token?

    def self.post(action, login_id, token)
      host = ENV["CONTESTHUB_IDP_HOST"]
      return unless host.present? && token?(token)

      # Fixed operator-configured host, never an assertion URL. Require peer
      # and hostname verification and never forward a handle on redirects.
      http = Net::HTTP.new(host, 443, nil)
      http.use_ssl = true
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.verify_hostname = true
      http.open_timeout = http.write_timeout = http.read_timeout = 2
      response = http.post("/saml/idp/student/#{action}", { login_id:, token: }.to_json, "Content-Type" => "application/json")
      response if response.is_a?(Net::HTTPNoContent)
    rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse, Net::ProtocolError
      nil
    end
    private_class_method :post
  end
end
