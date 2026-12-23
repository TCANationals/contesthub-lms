/*
 * Copyright (C) 2011 - present Instructure, Inc.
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
import {render} from '@canvas/react'
import {useScope as createI18nScope} from '@canvas/i18n'
import $ from 'jquery'
import {map} from 'es-toolkit/compat'
import SyllabusBehaviors from '@canvas/syllabus/backbone/behaviors/SyllabusBehaviors'
import SyllabusCollection from './backbone/collections/SyllabusCollection'
import SyllabusAssignmentsCollection from './backbone/collections/SyllabusAssignmentsCollection'
import SyllabusView from './backbone/views/SyllabusView'
import type {SyllabusCollectionLike} from './backbone/types'
import ready from '@instructure/ready'
import {View} from '@instructure/ui-view'
import {Spinner} from '@instructure/ui-spinner'

const I18n = createI18nScope('syllabus')


ready(() => {
  const showCourseSummary = !!document.getElementById('syllabusContainer')
  const canRead = 'CAN_READ' in ENV && ENV.CAN_READ === true

  const collections: SyllabusAssignmentsCollection[] = []
  let deferreds: JQuery.Deferred<void>[] = []

  if (showCourseSummary) {
    if (canRead) {
      collections.push(new SyllabusAssignmentsCollection(ENV.context_asset_string.split('_')[1]))
    }

    // Perform a fetch on each collection
    //   The fetch continues fetching until no next link is returned
    deferreds = map(collections, collection => {
      const deferred = $.Deferred<void>()

      const error = () => deferred.reject()

      const success = () => {
        // @ts-expect-error TS7 migration
        if (collection.canFetch('next')) {
          return collection.fetch({page: 'next', success, error})
        }

        deferred.resolve()
      }

      collection.fetch({
        data: {
          // @ts-expect-error TS2339 (typescriptify) - page-specific ENV property.
          per_page: ENV.SYLLABUS_PER_PAGE || 50,
        },
        success,
        error,
      })

      return deferred
    })
  }

  // Finish early if we don't need show summary content
  if (!showCourseSummary) {
    SyllabusBehaviors.bindToEditSyllabus(false)
    return
  }

  const view = new SyllabusView({
    el: '#syllabusTableBody',
    collection: new SyllabusCollection(collections as unknown as SyllabusCollectionLike[]),
    can_read: canRead,
    is_valid_user: !!ENV.current_user_id,
  })

  // When all of the fetches have completed, render the view and bind behaviors
  $.when(...deferreds)
    .then(() => {
      view.render()
      SyllabusBehaviors.bindToSyllabus()
    })
    .fail(() => {})

  // Add the loading indicator now that the collections are fetching
  const node = document.querySelector('#loading_indicator')
  if (node instanceof HTMLElement) {
    const root = render(
      <View padding="x-small" textAlign="center" as="div" display="block">
        <Spinner delay={300} size="x-small" renderTitle={() => I18n.t('Loading')} />
      </View>,
      node,
    )

    // Cleanup on unmount
    $(window).on('beforeunload', () => {
      root.unmount()
    })
  }

  SyllabusBehaviors.bindToEditSyllabus(true)

  const syllabusRevisionsBtn = document.getElementById('syllabus_revisions_btn')
  if (syllabusRevisionsBtn instanceof HTMLButtonElement) {
    const contextInfo = ENV.context_asset_string.split('_')
    const courseId = contextInfo[0] === 'course' ? contextInfo[1] : undefined
    if (courseId) {
      import(/* webpackChunkName: "syllabus_revisions" */ '../syllabus_revisions/index').then(
        module => {
          module.initSyllabusRevisionsTray(courseId, syllabusRevisionsBtn)
        },
      )
    }
  }
})
