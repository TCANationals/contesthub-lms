# frozen_string_literal: true

#
# Copyright (C) 2016 - present Instructure, Inc.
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

describe CanvasSecurity::KeyStorage do
  around do |example|
    Dir.mktmpdir do |dir|
      @path = Pathname.new(dir).join("keys.yml")
      example.run
    end
  end

  let(:seed) { {} }

  before do
    @key_storage = described_class.new("services-jwt")
    allow(@key_storage).to receive(:key_path).and_return(@path)
    allow(DynamicSettings).to receive(:find).with("services-jwt", tree: :store)
                                           .and_return(DynamicSettings::PrefixProxy.new(seed))
  end

  it "persists generated keys across instances" do
    key = @key_storage.present_key
    other = described_class.new("services-jwt")
    allow(other).to receive(:key_path).and_return(@path)
    expect(other.present_key).to eq(key)
    expect(other.retrieve_keys.values.map { |jwk| jwk["kid"] }.uniq.size).to eq(3)
  end

  describe "#rotate_keys" do
    let(:seed) do
      [described_class::PAST, described_class::PRESENT, described_class::FUTURE].to_h do |name|
        [name, described_class.new_key.to_json]
      end
    end

    it "rotates configured keys and publishes the new set" do
      before = @key_storage.retrieve_keys
      expect(before.transform_values(&:to_json)).to eq(seed)
      Timecop.travel(61.minutes.from_now) do
        @key_storage.rotate_keys
        keys = @key_storage.retrieve_keys
        expect(keys[described_class::PAST]).to eq(before[described_class::PRESENT])
        expect(keys[described_class::PRESENT]).to eq(before[described_class::FUTURE])
        expect(keys[described_class::FUTURE]).not_to eq(before[described_class::FUTURE])
      end
    end

    it "does not rotate within the minimum rotation period" do
      expect { @key_storage.rotate_keys }.not_to change { @key_storage.retrieve_keys }
    end
  end

  describe "#public_keyset" do
    it "retrieve the public keys in JWK format" do
      keys = @key_storage.retrieve_keys
      expect(JSON.parse(@key_storage.public_keyset.as_json.to_json)).to eq(JSON.parse({ keys: [
        select_public_claims(JSON::JWK.new(keys[CanvasSecurity::KeyStorage::PAST])),
        select_public_claims(JSON::JWK.new(keys[CanvasSecurity::KeyStorage::PRESENT])),
        select_public_claims(JSON::JWK.new(keys[CanvasSecurity::KeyStorage::FUTURE]))
      ] }.to_json))
    end
  end

  def select_public_claims(key)
    key.slice("kty", "e", "n", "kid", "alg", "use")
  end
end
