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

# Methods added to this helper will be available to all templates in the application.
module ApplicationHelper
  include TextHelper
  include HtmlTextHelper
  include LocaleSelection
  include Canvas::LockExplanation

  BYTE_UNITS = %w[B KB MB GB TB PB EB ZB YB].freeze

  def context_user_name_display(user)
    name = user.try(:short_name) || user.try(:name)
    user.try(:pronouns) ? "#{name} (#{user.pronouns})" : name
  end

  def context_user_name(context, user)
    return nil unless user
    return context_user_name_display(user) if user.respond_to?(:short_name)

    user_id = user.is_a?(User) ? user.id : user
    Rails
      .cache
      .fetch(["context_user_name", context, user_id].cache_key, { expires_in: 15.minutes }) do # rubocop:disable Lint/UselessDefaultValueArgument -- this is not an Array or Hash
        user = User.find_by(id: user_id)
        user && context_user_name_display(user)
      end
  end

  def keyboard_navigation(keys)
    # TODO: move this to JS, currently you have to know what shortcuts the JS has defined
    # making it very likely this list will not reflect the key bindings

    content_for(:keyboard_navigation) do
      tag.ul class: "navigation_list", tabindex: "-1" do
        keys.map do |hash|
          tag.li do
            tag.span(hash[:key], class: "keycode") +
              tag.span(":", class: "colon") +
              tag.span(hash[:description], class: "description")
          end
        end
      end
    end
  end

  def context_prefix(code)
    return "/{{ context_type_pluralized }}/{{ context_id }}" unless code

    split = code.split("_")
    id = split.pop
    type = split.join("_")
    "/#{type.pluralize}/#{id}"
  end

  def cached_context_short_name(code)
    return nil unless code

    @cached_context_names ||= {}
    @cached_context_names[code] ||=
      Rails
      .cache
      .fetch(["short_name_lookup", code].cache_key) do
        Context.find_by_asset_string(code).short_name
      rescue
        ""
      end
  end

  def slugify(text = "")
    text.gsub(/[^\w]/, "_").downcase
  end

  def count_if_any(count = nil)
    (count && count > 0) ? "(#{count})" : ""
  end

  # Used to generate context_specific urls, as in:
  # context_url(@context, :context_assignments_url)
  # context_url(@context, :controller => :assignments, :action => :show)
  def context_url(context, *opts)
    @context_url_lookup ||= {}
    context_name = url_helper_context_from_object(context)
    lookup = [context&.id, context_name, *opts]
    return @context_url_lookup[lookup] if @context_url_lookup[lookup]

    res = nil
    if opts.length > 1 || (opts[0].is_a? String) || (opts[0].is_a? Symbol)
      name = opts.shift.to_s
      name = name.sub("context", context_name)
      opts.unshift context.id
      opts.push({}) unless opts[-1].is_a?(Hash)
      begin
        opts[-1].delete :ajax
      rescue
        nil
      end
      opts[-1][:only_path] = true unless opts[-1][:only_path] == false
      res = send name, *opts
    elsif opts[0].is_a? Hash
      opts = opts[0]
      begin
        opts[0].delete :ajax
      rescue
        nil
      end
      opts[:only_path] = true
      opts["#{context_name}_id"] = context.id
      res = url_for opts
    else
      res = context_name.to_s + opts.to_json
    end
    @context_url_lookup[lookup] = res
  end

  def full_url(path)
    uri = URI.parse(request.url)
    uri.path = ""
    uri.query = ""
    URI.join(uri, path).to_s
  end

  def url_helper_context_from_object(context)
    (context ? context.class.url_context_class : context.class).name.underscore
  end

  # Public: Determine if the currently logged-in user is an account or site admin.
  #
  # Returns a boolean.
  def current_user_is_account_admin
    [@domain_root_account, Account.site_admin].map do |account|
      account.membership_for_user(@current_user)
    end.any?
  end

  def hidden(include_style: false)
    include_style ? "style='display:none;'".html_safe : "display: none;"
  end

  # Helper for easily checking vender/plugins/adheres_to_policy.rb
  # policies from within a view.
  def can_do(object, user, *actions)
    return false unless object

    object.grants_any_right?(user, session, *actions)
  end

  def load_scripts_async_in_order(script_urls, cors_anonymous: false)
    script_urls.map { |url| javascript_path(url) }.map do |url|
      javascript_include_tag(url, defer: true, crossorigin: cors_anonymous ? "anonymous" : nil)
    end.inject(&:<<)
  end

  # puts webpack entries and the moment & timezone files in the <head> of the document
  def include_head_js
    paths = []
    paths << active_brand_config_url("js")

    # We preemptive load these timezone/locale data files so they are ready
    # by the time our app-code runs and so webpack doesn't need to know how to load them
    paths << "/timezone/#{js_env[:TIMEZONE]}.js" if js_env[:TIMEZONE]
    paths << "/timezone/#{js_env[:CONTEXT_TIMEZONE]}.js" if js_env[:CONTEXT_TIMEZONE]
    paths << "/timezone/#{js_env[:BIGEASY_LOCALE]}.js" if js_env[:BIGEASY_LOCALE]

    # if there is a moment locale besides english set, put a script tag for it
    # so it is loaded and ready before we run any of our app code
    if js_env[:MOMENT_LOCALE] && js_env[:MOMENT_LOCALE] != "en"
      paths += ::Canvas::Cdn.registry.scripts_for(
        "moment/locale/#{js_env[:MOMENT_LOCALE]}"
      )
    end

    @script_chunks = ::Canvas::Cdn.registry.entries
    @script_chunks.uniq!

    chunk_urls = @script_chunks

    capture do
      concat load_scripts_async_in_order(paths)
      concat "\n  "
      concat load_scripts_async_in_order(chunk_urls, cors_anonymous: true)
      concat "\n"
      concat include_js_bundles
    end
  end

  def include_js_bundles
    # This is purely a performance optimization to reduce the steps of the waterfall
    # and let the browser know it needs to start downloading all of these chunks
    # even before any webpack code runs. It will put a <link rel="preload" ...>
    # for every chunk that is needed by any of the things you `js_bundle` in your rails controllers/views
    @rendered_js_bundles ||= []
    new_js_bundles = js_bundles - @rendered_js_bundles
    @rendered_js_bundles += new_js_bundles

    @rendered_preload_chunks ||= []
    @script_chunks ||= []
    preload_chunks =
      new_js_bundles.map do |(bundle, plugin, *)|
        ::Canvas::Cdn.registry.scripts_for("#{"#{plugin}-" if plugin}#{bundle}")
      end.flatten.uniq - @script_chunks - @rendered_preload_chunks # subtract out the ones we already preloaded in the <head>
    @rendered_preload_chunks += preload_chunks

    capture do
      preload_chunks.each { |url| concat preload_link_tag(url) }

      # if you look the ui/main.js, there is a function there that will
      # process anything on window.bundles and knows how to load everything it needs
      # to load that "js_bundle". And by the time that runs, the browser will have already
      # started downloading those script urls because of those preload tags above,
      # so it will not cause a new request to be made.
      #
      # preloading works similarily for window.deferredBundles only that their
      # execution is delayed until the DOM is ready.
      if new_js_bundles.present?
        concat javascript_tag new_js_bundles.map { |(bundle, plugin, defer)|
                                defer ||= defer_js_bundle?(bundle)
                                container = defer ? "window.deferredBundles" : "window.bundles"
                                "(#{container} || (#{container} = [])).push('#{"#{plugin}-" if plugin}#{bundle}');"
                              }.join("\n")
      end
    end
  end

  def defer_js_bundle?(bundle)
    @deferred_js_bundles ||= Setting.get("deferred_js_bundles", "").split(",")
    @deferred_js_bundles.include?(bundle.to_s) ||
      (@deferred_js_bundles.include?("*") && @deferred_js_bundles.exclude?("!#{bundle}"))
  end

  def include_css_bundles
    @rendered_css_bundles ||= []
    new_css_bundles = css_bundles - @rendered_css_bundles
    @rendered_css_bundles += new_css_bundles

    unless new_css_bundles.empty?
      bundles = new_css_bundles.map { |bundle| css_url_for(bundle) }
      bundles << css_url_for("disable_transitions") if disable_css_transitions?
      bundles << { media: "all" }
      bundles.filter_map { |bundle| stylesheet_link_tag(bundle) }.inject(&:<<)
    end
  end

  def disable_css_transitions?
    Rails.env.test? && ENV.fetch("DISABLE_CSS_TRANSITIONS", "1") == "1"
  end

  # this is exactly the same as our sass helper with the same name
  # see: https://www.npmjs.com/package/sass-direction
  def direction(left_or_right)
    I18n.rtl? ? { "left" => "right", "right" => "left" }[left_or_right] : left_or_right
  end

  def css_variant(opts = {})
    use_high_contrast =
      @current_user&.prefers_high_contrast? || opts[:force_high_contrast]
    use_dyslexic_font = @current_user&.prefers_dyslexic_font?
    "new_styles" + + (use_high_contrast ? "_high_contrast" : "_normal_contrast") +
      (use_dyslexic_font ? "_dyslexic" : "") +
      (I18n.rtl? ? "_rtl" : "")
  end

  def css_url_for(bundle_name, force_high_contrast: false)
    bundle_path = "bundles/#{bundle_name}"

    cache = BrandableCSS.cache_for(bundle_path, css_variant(force_high_contrast:))
    base_dir = cache[:includesNoVariables] ? "no_variables" : css_variant(force_high_contrast:)
    File.join("/dist", "brandable_css", base_dir, "#{bundle_path}-#{cache[:combinedChecksum]}.css")
  end

  def brand_variable(variable_name)
    BrandableCSS.brand_variable_value(variable_name, active_brand_config)
  end

  # returns the proper alt text for the logo
  def alt_text_for_login_logo
    possibly_customized_login_logo = brand_variable("ic-brand-Login-logo")
    default_login_logo = BrandableCSS.brand_variable_value("ic-brand-Login-logo")
    if possibly_customized_login_logo == default_login_logo
      I18n.t("Canvas by Instructure")
    else
      @domain_root_account.short_name
    end
  end

  def favicon
    possibly_customized_favicon = brand_variable("ic-brand-favicon")
    default_favicon = BrandableCSS.brand_variable_value("ic-brand-favicon")
    if possibly_customized_favicon == default_favicon
      return "favicon-green.ico" if Rails.env.development?
      return "favicon-yellow.ico" if Rails.env.test?
    end
    possibly_customized_favicon
  end

  def include_common_stylesheets
    stylesheet_link_tag css_url_for(:common), media: "all"
  end

  def include_masquerade_stylesheets
    stylesheet_link_tag css_url_for(:user_masquerade), media: "all"
  end

  def show_user_create_course_button(user, account = nil)
    return true if account&.grants_right?(user, :create_courses)

    @domain_root_account.manually_created_courses_account.grants_right?(user, :create_courses)
  end

  # Public: Create HTML for a sidebar button w/ icon.
  #
  # url - The url the button should link to.
  # img - The path to an image (e.g. 'icon.png')
  # label - The text to display on the button (should already be internationalized).
  #
  # Returns an HTML string.
  def sidebar_button(url, label, img = nil)
    link_to(url) do
      if img
        tag.i(class: "icon-#{img}") + label
      else
        label
      end
    end
  end

  def hash_get(hash, key, default = nil)
    if hash
      if !hash[key.to_s].nil?
        hash[key.to_s]
      elsif !hash[key.to_sym].nil?
        hash[key.to_sym]
      else
        default
      end
    else
      default
    end
  end

  def safe_cache_key(*args)
    key = args.cache_key
    key = Digest::SHA256.hexdigest(key) if key.length > 200
    key
  end

  def inst_env
    global_inst_object = { environment: Rails.env }

    global_inst_object[:allowMediaComments] = true if @current_user && @context.try_rescue(:allow_media_comments?)
    {
      logPageViews: !@body_class_no_headers,
      pandaPubSettings: CanvasPandaPub::Client.config.try(:slice, "push_url", "application_id")
    }.each do |key, value|
      # dont worry about keys that are nil or false because in javascript: if (INST.featureThatIsUndefined ) { //won't happen }
      global_inst_object[key] = value if value
    end

    global_inst_object
  end

  def remote_env(hash = nil)
    @remote_env ||= {}
    @remote_env.merge!(hash) if hash

    @remote_env
  end

  def nbsp
    "&nbsp;".html_safe
  end

  def inline_media_comment_link(comment = nil)
    if comment&.media_comment_id
      tag.a nbsp class: %w[instructure_inline_media_comment no-underline], data: comment.slice(:media_comment_id, :media_comment_type)
    end
  end

  def tomorrow_at_midnight
    1.day.from_now.midnight
  end

  # you should supply :all_folders to avoid a db lookup on every iteration
  def folders_as_options(folders, opts = {})
    opts[:indent_width] ||= 3
    opts[:depth] ||= 0
    opts[:options_so_far] ||= []
    if opts.key?(:all_folders)
      opts[:sub_folders] = opts.delete(:all_folders).to_a.group_by(&:parent_folder_id)
    end

    folders.each do |folder|
      indentation = nbsp * opts[:indent_width] * opts[:depth]
      indentation << "- " if opts[:depth] > 0
      opts[:options_so_far] <<
        tag.option(indentation + folder.name, value: folder.id, selected: (opts[:selected_folder_id] == folder.id))
      next unless opts[:max_depth].nil? || opts[:depth] < opts[:max_depth]

      child_folders =
        if opts[:sub_folders]
          opts[:sub_folders][folder.id] || []
        else
          folder.active_sub_folders.by_position
        end
      if child_folders.any?
        folders_as_options(child_folders, opts.merge({ depth: opts[:depth] + 1 }))
      end
    end
    opts[:options_so_far].inject(&:<<) if opts[:depth] == 0
  end

  # this little helper just allows you to do <% ot(...) %> and have it output the same as <%= t(...) %>. The upside though, is you can interpolate whole blocks of HTML, like:
  # <% ot 'some_key', 'For %{a} select %{b}', :a => capture { %>
  # <div>...</div>
  # <% }, :b => capture { %>
  # <select>...</select>
  # <% } %>
  def ot(*)
    concat(t(*))
  end

  def join_title(*parts)
    parts.join(t("#title_separator", ": "))
  end

  def cache(name = {}, options = {}, &)
    unless options && options[:no_locale]
      name = name.cache_key if name.respond_to?(:cache_key)
      name += "/#{I18n.locale}" if name.is_a?(String)
    end
    super
  end

  def show_feedback_link?
    Setting.get("show_feedback_link", "false") == "true"
  end

  def support_url
    (@domain_root_account && @domain_root_account.settings[:support_url]) ||
      Setting.get("default_support_url", nil)
  end

  def help_link_url
    support_url || "#"
  end

  def help_link_classes(additional_classes = [])
    css_classes = []
    css_classes << "support_url" if support_url
    css_classes << "help_dialog_trigger"
    css_classes.concat(additional_classes) if additional_classes
    css_classes.join(" ")
  end

  def help_link_icon
    (@domain_root_account && @domain_root_account.settings[:help_link_icon]) || "help"
  end

  def default_help_link_name
    I18n.t("Help")
  end

  def help_link_name
    (@domain_root_account && @domain_root_account.settings[:help_link_name]) ||
      default_help_link_name
  end

  def help_link_data
    { "track-category": "help system", "track-label": "help button" }
  end

  def help_link
    link_to help_link_name, help_link_url, class: help_link_classes, data: help_link_data
  end

  def active_brand_config_cache
    @active_brand_config_cache ||= {}
  end

  def active_brand_config(opts = {})
    return active_brand_config_cache[opts] if active_brand_config_cache.key?(opts)

    ignore_branding =
      (@current_user.try(:prefers_high_contrast?) && !opts[:ignore_high_contrast_preference]) ||
      opts[:force_high_contrast]
    active_brand_config_cache[opts] =
      if ignore_branding
        nil
      else
        # If the user is actively working on unapplied changes in theme editor, session[:brand_config]
        # will contain either the md5 of the thing they are working on (potentially an inherited parent
        # config) or `nil`, meaning there is no inherited config and we are working from the default brand config.
        brand_config =
          if session.key?(:brand_config)
            BrandConfig.shard(@domain_root_account.account_chain(include_site_admin: true).pluck(:shard).uniq)
                       .where(md5: session[:brand_config][:md5]).first
          else
            account = brand_config_account(opts)
            if opts[:ignore_parents]
              account.brand_config if account.branding_allowed?
            else
              account.try(:effective_brand_config)
            end
          end

        # If the account does not have a brandConfig, or they explicitly chose to start from a blank
        # slate in the theme editor, do one last check to see if we should actually use the k12 theme
        brand_config = BrandConfig.k12_config if !brand_config && k12?
        brand_config
      end
  end

  def active_brand_config_url(type, opts = {})
    path = active_brand_config(opts).try("public_#{type}_path")
    path ||=
      BrandableCSS.public_default_path(
        type,
        high_contrast: @current_user&.prefers_high_contrast? || opts[:force_high_contrast]
      )
    "#{Canvas::Cdn.config.host}/#{path}"
  end

  def brand_config_account(opts = {})
    return @brand_account if @brand_account

    @brand_account = Context.get_account(@context || @course)

    # for finding which values to show in the theme editor
    return @brand_account if opts[:ignore_parents]

    unless @brand_account
      if @current_user.present?
        # If we're not viewing a `context` with an account, like if we're on the dashboard or my
        # user profile, show the branding for the lowest account where all my enrollments are. eg:
        # if I'm at saltlakeschooldistrict.instructure.com, but I'm only enrolled in classes at
        # Highland High, show Highland's branding even on the dashboard.
        GuardRail.activate(:secondary) do
          @brand_account = BrandAccountChainResolver.new(
            user: @current_user,
            root_account: @domain_root_account
          ).resolve
        end
      end

      # If we're not logged in, or we have no enrollments anywhere in domain_root_account,
      # and we're on the dashboard at eg: saltlakeschooldistrict.instructure.com, just
      # show its branding
      @brand_account ||= @domain_root_account
    end
    @brand_account
  end

  def pseudonym_can_see_custom_assets
    # custom JS could be used to hijack user stuff.  Let's not allow
    # it to be rendered unless the pseudonym is really
    # from this account (or trusts, etc).
    return true unless @current_pseudonym

    @current_pseudonym.works_for_account?(
      brand_config_account.root_account,
      ignore_types: [:site_admin]
    )
  end

  def include_account_js
    return if params[:global_includes] == "0" || !@domain_root_account
    return unless pseudonym_can_see_custom_assets

    includes =
      if @domain_root_account.allow_global_includes? &&
         (abc = active_brand_config(ignore_high_contrast_preference: true))
        abc.css_and_js_overrides[:js_overrides]
      else
        Account.site_admin.brand_config.try(:css_and_js_overrides).try(:[], :js_overrides)
      end

    if includes.present?
      # Loading them like this puts them in the same queue as our script tags we load in
      # include_head_js. We need that because we need them to load _after_ our jquery loads.
      load_scripts_async_in_order(includes)
    end
  end

  # allows forcing account CSS off universally for a specific situation,
  # without requiring the global_includes=0 param
  def disable_account_css
    @disable_account_css = true
  end

  def disable_account_css?
    @disable_account_css || params[:global_includes] == "0" || !@domain_root_account
  end

  def include_account_css
    return if disable_account_css?
    return unless pseudonym_can_see_custom_assets

    includes =
      if @domain_root_account.allow_global_includes? &&
         (abc = active_brand_config(ignore_high_contrast_preference: true))
        abc.css_and_js_overrides[:css_overrides]
      else
        Account.site_admin.brand_config.try(:css_and_js_overrides).try(:[], :css_overrides)
      end

    stylesheet_link_tag(*(includes + [{ media: "all" }])) if includes.present?
  end

  # this should be the same as friendlyDatetime in handlebars_helpers.js
  def friendly_datetime(datetime, opts = {}, attributes = {})
    attributes[:pubdate] = true if opts[:pubdate]
    context = opts[:context]
    tag_type = opts.fetch(:tag_type, :time)
    if datetime.present?
      attributes["data-html-tooltip-title"] ||=
        context_sensitive_datetime_title(datetime, context, just_text: true)
      attributes["data-tooltip"] ||= "top"
    end

    content_tag(tag_type, attributes) { datetime_string(datetime) }
  end

  def context_sensitive_datetime_title(datetime, context, options = {})
    just_text = options.fetch(:just_text, false)
    default_text = options.fetch(:default_text, "")
    return default_text unless datetime.present?

    local_time = datetime_string(datetime)
    text = local_time
    if context.present?
      course_time = datetime_string(datetime, :event, nil, shorten_midnight: false, zone: context.time_zone)
      if course_time != local_time
        text =
          h("#{I18n.t("#helpers.local", "Local")}: #{local_time}") + tag.br + h("#{I18n.t("#helpers.course", "Course")}: #{course_time}")
      end
    end

    return text if just_text

    "data-tooltip data-html-tooltip-title=\"#{text}\"".html_safe # rubocop:disable Rails/OutputSafety -- `data-tooltip` can't be reproduced with the tag helper
  end

  # used for generating a
  # prompt for use with date pickers
  # so it doesn't need to be declared all over the place
  def datepicker_screenreader_prompt(format_input = "datetime")
    prompt_text = I18n.t("#helpers.accessible_date_prompt", "Format Like")
    format = accessible_date_format(format_input)
    "#{prompt_text} #{format}"
  end

  ACCEPTABLE_FORMAT_TYPES = %w[date time datetime].freeze

  # useful for presenting a consistent
  # date format to screenreader users across the app
  # when telling them how to fill in a datetime field
  def accessible_date_format(format = "datetime")
    unless ACCEPTABLE_FORMAT_TYPES.include?(format)
      raise ArgumentError, "format must be one of #{ACCEPTABLE_FORMAT_TYPES.join(",")}"
    end

    case format
    when "date"
      I18n.t("#helpers.accessible_date_only_format", "YYYY-MM-DD")
    when "time"
      I18n.t("#helpers.accessible_time_only_format", "hh:mm")
    else
      I18n.t("#helpers.accessible_date_format", "YYYY-MM-DD hh:mm")
    end
  end

  # render a link with a tooltip containing a summary of due dates
  def multiple_due_date_tooltip(assignment, user, opts = {})
    user ||= @current_user
    presenter = OverrideTooltipPresenter.new(assignment, user, opts)
    render "shared/vdd_tooltip", presenter:
  end

  require "digest"

  # create a checksum of an array of objects' cache_key values.
  # useful if we have a whole collection of objects that we want to turn into a
  # cache key, so that we don't make an overly-long cache key.
  # if you can avoid loading the list at all, that's even better, of course.
  def collection_cache_key(collection)
    keys = collection.map(&:cache_key)
    Digest::SHA256.hexdigest(keys.join("/"))
  end

  def add_uri_scheme_name(uri)
    no_scheme_name = !uri.match(%r{^(.+)://(.+)})
    uri = "http://" + uri if no_scheme_name
    uri
  end

  def agree_to_terms
    # may be overridden by a plugin
    @agree_to_terms ||
      I18n.t(
        "I agree to the *Acceptable Use Policy*.", wrapper: '<span class="terms_of_service_link">\1</span>'
      )
  end

  def dashboard_url(opts = {})
    return super if opts[:login_success] || opts[:become_user_id] || @domain_root_account.nil?

    custom_dashboard_url || super
  end

  def dashboard_path(opts = {})
    return super if opts[:login_success] || opts[:become_user_id] || @domain_root_account.nil?

    custom_dashboard_url || super
  end

  def custom_dashboard_url
    if ApplicationController.test_cluster_name
      url =
        @domain_root_account.settings[
          :"#{ApplicationController.test_cluster_name}_dashboard_url"
        ]
    end
    url ||= @domain_root_account.settings[:dashboard_url]
    if url.present?
      url += "?current_user_id=#{@current_user.id}" if @current_user
      url
    end
  end

  def content_for_head(string)
    (@content_for_head ||= []) << string
  end

  def add_meta_tag(tag)
    @meta_tags ||= []
    @meta_tags << tag
  end

  def include_custom_meta_tags
    js_env({ csp: csp_iframe_attribute }) if csp_enforced?

    output = []
    output = @meta_tags.map { |meta_attrs| tag.meta(**meta_attrs) } if @meta_tags.present?

    # set this if you want android users of your site to be prompted to install an android app
    # you can see an example of the one that instructure uses in InfoController#web_app_manifest
    manifest_url = Setting.get("web_app_manifest_url", "")
    output << tag.link(rel: "manifest", href: manifest_url) if manifest_url.present?

    output.inject(&:<<).presence
  end

  def csp_context_is_submission?
    csp_context
    @csp_context_is_submission
  end

  def csp_context
    @csp_context ||=
      begin
        @csp_context_is_submission = false
        attachment = @attachment || @context
        if attachment.is_a?(Attachment)
          case attachment.context_type
          when "User"
            # search for an attachment association
            submissions = Submission.referencing_linked_attachment(attachment).to_a
            ActiveRecord::Associations.preload(
              submissions,
              assignment: :context
            )
            courses = submissions.map { |submission| submission&.assignment&.course }.uniq
            if courses.length == 1
              @csp_context_is_submission = true
              courses.first
            end
          when "Submission"
            @csp_context_is_submission = true
            attachment.submission.assignment.course
          when "Course"
            attachment.course
          else
            brand_config_account
          end
        elsif @context.is_a?(Course)
          @context
        elsif @context.is_a?(Group) && @context.context.is_a?(Course)
          @context.context
        elsif @course.is_a?(Course)
          @course
        else
          brand_config_account
        end
      end
  end

  def csp_enabled?
    csp_context&.root_account&.feature_enabled?(:javascript_csp)
  end

  def csp_enforced?
    csp_enabled? && csp_context.csp_enabled?
  end

  def include_default_source_csp_directives?
    csp_context&.root_account&.feature_enabled?(:default_source_csp_logging)
  end

  def csp_report_uri
    @csp_report_uri ||=
      if include_default_source_csp_directives? && (host = DynamicSettings.find("csp-logging")[:host])
        " report-uri #{host};"
      else
        ""
      end
  end

  def default_csp_logging_directives(include_script_src: true)
    if include_default_source_csp_directives?
      # Use default-src as comprehensive fallback
      directives = "default-src 'self' 'unsafe-inline' data: blob: #{allow_list_domains};"

      if include_script_src
        directives << "script-src 'self' 'unsafe-inline' 'unsafe-eval' #{allow_list_domains};"
      end

      directives << csp_report_uri if csp_report_uri.present?
      directives.squish
    else
      ""
    end
  end

  def include_files_domain_in_csp?
    # TODO: make this configurable per-course, and depending on csp_context_is_submission?
    true
  end

  def apply_csp_header(directives)
    return unless csp_enforced? && !headers.key?("Content-Security-Policy")

    directives = directives.presence || ""
    headers["Content-Security-Policy"] = directives
  end

  def set_default_source_csp_directive_if_enabled
    return unless include_default_source_csp_directives? && csp_enabled? && csp_report_uri.present?

    # these are the default directives added for all
    # content types not represented by frames, scripts, or files
    apply_csp_header(default_csp_logging_directives)
  end

  def add_csp_for_root
    return unless response.media_type == "text/html"
    return unless csp_enabled?
    return if csp_report_uri.empty? && !csp_enforced?

    # we iframe all files from the files domain into canvas, so we always have to include the files domain here
    directives = "frame-src 'self' blob: #{allow_list_domains}; "
    directives += default_csp_logging_directives

    apply_csp_header(directives)
  end

  def add_csp_for_file
    return if csp_report_uri.empty? && !csp_enforced?

    directives = csp_iframe_attribute
    directives += default_csp_logging_directives(include_script_src: false)

    apply_csp_header(directives)
  end

  def allow_list_domains
    include_files = include_files_domain_in_csp?

    csp_context.csp_whitelisted_domains(request, include_files:).join(" ")
  end

  def csp_iframe_attribute
    if include_files_domain_in_csp?
      domains = allow_list_domains
      frame_domains = object_domains = "'self' " + domains
      script_domains = "'self' 'unsafe-eval' 'unsafe-inline' " + domains
    end
    "frame-src #{frame_domains} blob:; script-src #{script_domains}; object-src #{object_domains}; "
  end
  # Returns true if the current_path starts with the given value
  def active_path?(to_test)
    request.fullpath.start_with?(to_test)
  end

  # Determine if url is the current state for the groups sub-nav switcher
  def group_homepage_pathfinder(group)
    request.fullpath =~ %r{groups/#{group.id}}
  end

  def enable_content_view_if_requested
    @content_only = Canvas::Plugin.value_to_boolean(params[:content_only])
  end

  def enable_hide_global_nav_if_requested
    @hide_global_nav = Canvas::Plugin.value_to_boolean(params[:hide_global_nav])
  end

  def tutorials_enabled?
    @domain_root_account&.feature_enabled?(:new_user_tutorial) &&
      @current_user&.show_new_user_tutorial?
  end

  def set_tutorial_js_env
    return if @js_env && @js_env[:NEW_USER_TUTORIALS]

    is_enabled =
      @context.is_a?(Course) && tutorials_enabled? &&
      @context.grants_right?(@current_user, session, :manage)

    is_user_tutorial_enabled = @current_user&.show_new_user_tutorial?
    js_env({
             NEW_USER_TUTORIALS: { is_enabled: },
             NEW_USER_TUTORIALS_ENABLED_AT_ACCOUNT: { is_enabled: is_user_tutorial_enabled }
           })
  end

  def will_paginate(collection, options = {})
    unless options[:renderer]
      options = options.merge renderer: WillPaginateHelper::AccessibleLinkRenderer
    end
    super
  end

  def generate_access_verifier(return_url: nil, fallback_url: nil, authorization: nil)
    developer_key = @access_token&.developer_key
    AccessVerifier.generate(
      authorization:,
      user: @current_user,
      real_user: logged_in_user,
      developer_key:,
      root_account: @domain_root_account,
      oauth_host: request.host_with_port,
      return_url:,
      fallback_url:
    )
  end

  def validate_access_verifier
    AccessVerifier.validate(params)
  end

  def file_access_user
    @current_user || session&.file_access_user
  end

  def file_access_real_user
    if !@files_domain
      logged_in_user
    elsif session["file_access_real_user_id"].present?
      @file_access_real_user ||= User.where(id: session["file_access_real_user_id"]).first
    else
      file_access_user
    end
  end

  def file_access_developer_key
    if !@files_domain
      @access_token&.developer_key
    elsif session["file_access_developer_key_id"].present?
      @file_access_developer_key ||=
        DeveloperKey.where(id: session["file_access_developer_key_id"]).first
    else
      nil
    end
  end

  def file_access_root_account
    if !@files_domain
      @domain_root_account
    elsif session["file_access_root_account_id"].present?
      @file_access_root_account ||= Account.where(id: session["file_access_root_account_id"]).first
    else
      nil
    end
  end

  MAX_SEQUENCES = 10
  def context_module_sequence_items_by_asset_id(asset_id, asset_type)
    # assemble a sequence of content tags in the course
    # (break ties on module position by module id)
    tag_ids =
      @context.sequential_module_item_ids & GuardRail.activate(:secondary) do
        @context.module_items_visible_to(@current_user).reorder(nil).pluck(:id)
      end

    # find content tags to include
    tag_indices = []
    if asset_type == "ContentTag"
      tag_ids.each_with_index { |tag_id, ix| tag_indices << ix if tag_id == asset_id.to_i }
    else
      # map wiki page url to id
      if asset_type == "WikiPage"
        page = @context.wiki.find_page(asset_id)
        asset_id = page.id if page
      else
        asset_id = asset_id.to_i
      end

      # find the associated assignment id, if applicable
      if asset_type == "Quizzes::Quiz"
        asset = @context.quizzes.where(id: asset_id.to_i).first
        associated_assignment_id = asset.assignment_id if asset
      end

      # find up to MAX_SEQUENCES tags containing the object (or its associated assignment)
      matching_tag_ids =
        @context
        .context_module_tags
        .where(id: tag_ids)
        .where(content_type: asset_type, content_id: asset_id)
        .pluck(:id)
      if associated_assignment_id
        matching_tag_ids +=
          @context
          .context_module_tags
          .where(id: tag_ids)
          .where(content_type: "Assignment", content_id: associated_assignment_id)
          .pluck(:id)
      end

      if matching_tag_ids.any?
        tag_ids.each_with_index do |tag_id, ix|
          tag_indices << ix if matching_tag_ids.include?(tag_id)
        end
      end
    end

    tag_indices.sort!
    tag_indices = tag_indices[0, MAX_SEQUENCES] if tag_indices.length > MAX_SEQUENCES

    # render the result
    result = { items: [] }

    needed_tag_ids = []
    tag_indices.each do |ix|
      needed_tag_ids << tag_ids[ix]
      needed_tag_ids << tag_ids[ix - 1] if ix > 0
      needed_tag_ids << tag_ids[ix + 1] if ix < tag_ids.size - 1
    end
    needed_tags = ContentTag
                  .where(id: needed_tag_ids.uniq)
                  .preload(:context_module, content: [:current_lookup, :wiki])
                  .index_by(&:id)
    opts = { can_view_published: @context.grants_right?(@current_user, session, :read_as_admin) }

    tag_indices.each do |ix|
      hash = {
        current: module_item_json(needed_tags[tag_ids[ix]], @current_user, session, nil, nil, [], opts),
        prev: nil,
        next: nil
      }
      hash[:prev] = module_item_json(needed_tags[tag_ids[ix - 1]], @current_user, session, nil, nil, [], opts) if ix > 0
      if ix < tag_ids.size - 1
        hash[:next] = module_item_json(needed_tags[tag_ids[ix + 1]], @current_user, session, nil, nil, [], opts)
      end

      result[:items] << hash
    end
    modules = needed_tags.values.map(&:context_module).uniq
    result[:modules] = modules.map { |mod| module_json(mod, @current_user, session, nil, [], opts) }
    result
  end

  def file_access_oauth_host
    if logged_in_user && !@files_domain
      request.host_with_port
    elsif session["file_access_oauth_host"].present?
      session["file_access_oauth_host"]
    else
      nil
    end
  end

  def file_authenticator
    FileAuthenticator.new(
      user: file_access_real_user,
      acting_as: @files_domain ? file_access_user : @current_user,
      access_token: @access_token,
      # TODO: we prefer the access token when we have it, and we'll _need_ to
      # before we can implement the long term API access solution (which means
      # we'll need to stop going through the files domain). but if we don't
      # have it (we're on the files domain, and can't safely get at the token
      # itself, but can get the developer key id), we can use the developer key
      # to "fake" an access token it for the short term work around (which only
      # ends up looking at the developer key anyways)
      developer_key: file_access_developer_key,
      root_account: file_access_root_account,
      oauth_host: file_access_oauth_host
    )
  end

  def file_location_mode?
    in_app? && request.headers["X-Canvas-File-Location"] == "True"
  end

  def render_file_location(location)
    headers["X-Canvas-File-Location"] = "True"
    render json: { location:, token: file_authenticator.instfs_bearer_token }
  end

  def authenticated_url_options(attachment, options: {})
    options[:fallback_url] ||= request.original_url
    options[:tenant_auth] = attachment.instfs_tenant_auth if attachment&.instfs_tenant_auth.present?
    options
  end

  def authenticated_download_url(attachment, options: {})
    file_authenticator.download_url(attachment, options: authenticated_url_options(attachment, options:))
  end

  def authenticated_inline_url(attachment, options: {})
    file_authenticator.inline_url(attachment, options: authenticated_url_options(attachment, options:))
  end

  def authenticated_thumbnail_url(attachment, options: {})
    file_authenticator.thumbnail_url(attachment, authenticated_url_options(attachment, options:))
  end

  def thumbnail_image_url(attachment, uuid = nil, url_options = {})
    # thumbnail_image_url is used in a lot of the remaining ERBs and in the API, so rather than edit those large amount
    # of places now, we'll shim in this call to the plain_url.  When we go to remove the old thumbnail_image_url when
    # this feature is on, we can then update the method name to remove plain and we should be able to just remove this
    # method (and update call sites that pass the uuid.)
    if attachment.root_account.feature_enabled?(:file_association_access)
      thumbnail_image_plain_url(attachment, url_options)
    else
      # this thumbnail url is a route that redirects to local/s3 appropriately.
      # deferred redirect through route because it may be saved for later use
      # after a direct link to attachment.thumbnail_url would have expired
      super(attachment, uuid || attachment.uuid, url_options)
    end
  end

  def prefetch_xhr(url, id: nil, options: {})
    id ||= url

    # these are the same defaults set in js-utils/src/prefetched_xhrs.js as "defaultFetchOptions"
    # and it would be nice to combine them so that they don't have to be copied here.
    opts =
      {
        credentials: "same-origin",
        headers: {
          :Accept => "application/json+canvas-string-ids, application/json",
          "X-Requested-With" => "XMLHttpRequest"
        }
      }.deep_merge(options)
    javascript_tag "(window.prefetched_xhrs = (window.prefetched_xhrs || {}))[#{id.to_json}] = fetch(#{url.to_json}, #{opts.to_json})"
  end

  def append_default_due_time_js_env(context, hash)
    hash[:DEFAULT_DUE_TIME] = context.default_due_time if context&.default_due_time.present?
  end

  def number_to_human_size_mb(number, options = {})
    return "0 #{BYTE_UNITS[0]}" unless number.present?

    base = (options[:base] || 1000).to_f

    if number.to_i < base
      exponent = 0
    else
      max_exp = BYTE_UNITS.size - 1
      exponent = (Math.log(number) / Math.log(base)).to_i
      exponent = max_exp if exponent > max_exp
    end

    number /= base**exponent

    formatted_number = number.round(options[:precision] || 2) if options[:round]

    formatted_number ||= number.truncate(options[:precision] || 2)

    "#{formatted_number} #{BYTE_UNITS[exponent]}"
  end
end
