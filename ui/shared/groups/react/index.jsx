/* eslint-disable jsx-a11y/anchor-is-valid */

/*
 * Copyright (C) 2014 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import React from 'react'
import createReactClass from 'create-react-class'
import $ from 'jquery'
import {useScope as createI18nScope} from '@canvas/i18n'
import {debounce} from '@instructure/debounce'
import ContextGroupCollection from '../backbone/collections/ContextGroupCollection'
import BackboneState from './mixins/BackboneState'
import PaginatedGroupList from './PaginatedGroupList'
import Filter from './Filter'
import PropTypes from 'prop-types'

const I18n = createI18nScope('student_groups')

const StudentView = createReactClass({
  displayName: 'StudentView',
  mixins: [BackboneState],
  propTypes: {
    enableEveryoneTab: PropTypes.bool,
  },

  getInitialState() {
    return {
      groupCollection: new ContextGroupCollection([], {
        course_id: ENV.course_id,
        disableCache: true,
      }),
    }
  },

  _loadMore(collection) {
    if (!collection.loadedAll && !collection.fetchingNextPage) collection.fetch({page: 'next'})
  },

  renderGroupList(groups) {
    const debouncedSetState = debounce((...args) => this.setState(...args), 500)
    return (
      <>
        <Filter
          onChange={e => {
            debouncedSetState({
              groupCollection: new ContextGroupCollection([], {
                course_id: ENV.course_id,
                filter: e.target.value,
              }),
            })
          }}
        />
        <PaginatedGroupList
          hasMore={
            !this.state.groupCollection.loadedAll && !this.state.groupCollection.fetchingNextPage
          }
          groups={groups}
          loadMore={() => this._loadMore(this.state.groupCollection)}
        />
      </>
    )
  },

  replaceHashAndFocus(tabHref) {
    const activeTab = $('#group_categories_tabs')
      .find('li')
      .filter(function () {
        return /ui-(state|tabs)-active/.test(this.className)
      })
    const activeItemHref = tabHref || activeTab.not('.static').find('a').attr('href')
    if (activeItemHref) {
      window.history.replaceState({}, document.title, activeItemHref)
    }
    if (activeTab) {
      activeTab.find('a').trigger('focus')
    }
  },

  componentDidMount() {
    requestAnimationFrame(() => {
      this.replaceHashAndFocus()
    })
    const $tabs = $('#group_categories_tabs')
    const $groupTabs = $tabs.find('li')
    $groupTabs.find('a').off()
    const oldTab = $tabs.find('li.ui-state-active')
    const newTab = $groupTabs.not('li.ui-state-active')
    $groupTabs.on('click keyup', function (event) {
      event.stopPropagation()
      const $activeItemHref = $(this).find('a').attr('href')
      window.history.replaceState({}, document.title, $activeItemHref)
      if (event.type === 'click' || event.key === 'Enter' || event.key === ' ') {
        window.location.href = $activeItemHref
        window.location.reload()
      }
      if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
        oldTab.removeClass('ui-state-active ui-tabs-active')
        newTab.addClass('ui-state-active ui-tabs-active')
        newTab.find('a').trigger('focus')
        window.location.href = newTab.find('a').attr('href')
      }
    })
  },

  render() {
    const groups = this.state.groupCollection.toJSON()
    return (
      <div>
        <h1 className="screenreader-only">{I18n.t('Groups')}</h1>
        {this.props.enableEveryoneTab ? (
          <div
            id="group_categories_tabs"
            className="ui-tabs-minimal ui-tabs ui-widget ui-widget-content ui-corner-all"
          >
            <ul className="collectionViewItems ui-tabs-nav ui-helper-reset ui-helper-clearfix ui-widget-header ui-corner-all">
              <li className="ui-state-default ui-corner-top">
                <a href={`/courses/${ENV.course_id}/users`}>{I18n.t('Everyone')}</a>
              </li>
              <li className="ui-state-default ui-corner-top ui-tabs-active ui-state-active">
                <a href="#" tabIndex="0">
                  {I18n.t('Groups')}
                </a>
              </li>
            </ul>
            <div className="roster-tab tab-panel">{this.renderGroupList(groups)}</div>
          </div>
        ) : (
          this.renderGroupList(groups)
        )}
      </div>
    )
  },
})

export default StudentView
