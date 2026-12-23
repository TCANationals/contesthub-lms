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

load_cache_config = lambda do
  stores = {}
  Switchman::DatabaseServer.all.each do |db|
    cluster = db.id
    seen = Set.new
    while (config = Canvas.cache_store_config_for(cluster)).is_a?(String)
      raise ArgumentError, "Circular cache store link: #{cluster}" unless seen.add?(cluster)

      cluster = config
    end
    stores[cluster] ||= Canvas.lookup_cache_store(config, cluster) if config.present?
    stores[db.id] = stores[cluster] if stores[cluster]
    db.instance_variable_set(:@cache_store, nil)
  end
  stores[Rails.env] ||= ActiveSupport::Cache.lookup_store(:null_store)
  Switchman.config[:cache_map] = stores
end

Autoextend.hook("ActiveSupport::Cache::RedisCacheStore",
                "ActiveSupport::Cache::SafeRedisRaceCondition",
                method: :prepend)

load_cache_config.call
Canvas::Reloader.on_reload(&load_cache_config)

ActiveSupport::Notifications.subscribe("cache_generate.active_support") do |_name, start, finish, _id, _options|
  elapsed_time = finish - start
  # used by Redis::Client#log_request_response added in lib/canvas/redis.rb
  Thread.current[:last_cache_generate] = elapsed_time
end
