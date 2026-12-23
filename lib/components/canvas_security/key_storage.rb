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

require "tempfile"

module CanvasSecurity
  class KeyStorage
    PAST = "jwk-past.json"
    PRESENT = "jwk-present.json"
    FUTURE = "jwk-future.json"
    MAX_CACHE_AGE = 10.days.to_i
    MIN_ROTATION_PERIOD = 1.hour

    class << self
      def max_cache_age
        Setting.get("public_jwk_cache_age_in_seconds", MAX_CACHE_AGE)
      end

      def new_key
        CanvasSecurity::RSAKeyPair.new.to_jwk.merge("kty" => "RSA")
      end
    end

    def initialize(prefix)
      @prefix = prefix
    end

    def retrieve_keys
      keys = read_keys || update_keys
      keys.transform_values { |jwk| JSON::JWK.new(jwk) }
    end

    # Do not rotate keys unless this much time has passed since last rotation.
    # Prevents accidental multiple rotation if the job to rotate has been
    # enqueued multiple times.
    def min_rotation_period
      MIN_ROTATION_PERIOD
    end

    # Rotate the keys
    #   The present key becomes the past key; the future key becomes
    #   present; and a newly generated key becomes the future one
    def rotate_keys
      update_keys(rotate: true)
      nil
    end

    # Retrieve the public keys in JWK format
    #
    # @return [Array] The array of public keys in JWK format
    def public_keyset
      JSON::JWK::Set.new(retrieve_keys.values.compact.map do |private_jwk|
        public_jwk = private_jwk.to_key.public_key.to_jwk
        public_jwk.merge(private_jwk.slice("alg", "use", "kid"))
      end)
    end

    # Retrieve the present key
    #
    # @return [JSON::JWK] the present private key
    def present_key
      JSON::JWK.new((read_keys || update_keys).fetch(PRESENT))
    end

    delegate :max_cache_age, to: :class

    private

    def key_path
      directory = ENV.fetch("CANVAS_KEY_DIRECTORY") { Rails.root.join("config") }
      Pathname.new(directory).join("#{@prefix}.#{Rails.env}.yml")
    end

    def read_keys
      path = key_path
      return JSON.parse(File.read(path)) if File.exist?(path)

      settings = DynamicSettings.find(@prefix, tree: :store)
      return unless settings[PRESENT].present?

      [PAST, PRESENT, FUTURE].to_h { |name| [name, JSON.parse(settings[name])] }
    end

    # Serialize writers and publish the entire keyset in one rename so readers
    # never observe a partially initialized or partially rotated set.
    def update_keys(rotate: false)
      path = key_path
      File.open("#{path}.cached", "a", 0o600) do |lock|
        lock.flock(File::LOCK_EX)
        keys = read_keys
        if keys
          return keys unless rotate

          kid_time = JWKKeyPair.time_from_kid(keys.fetch(FUTURE).fetch("kid"))
          return keys if Time.zone.now - kid_time < min_rotation_period.to_i

          keys[PAST] = keys[PRESENT]
          keys[PRESENT] = keys[FUTURE]
          keys[FUTURE] = KeyStorage.new_key
        else
          keys = [PAST, PRESENT, FUTURE].to_h { |name| [name, KeyStorage.new_key] }
        end

        Tempfile.create(["jwt-keys", ".yml"], path.dirname) do |file|
          file.write(JSON.generate(keys))
          file.close
          File.rename(file.path, path)
        end
        keys
      end
    end
  end
end
