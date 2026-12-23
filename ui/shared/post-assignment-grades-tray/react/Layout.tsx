/*
 * Copyright (C) 2019 - present Instructure, Inc.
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

import {FormFieldGroup} from '@instructure/ui-form-field'
import {Heading} from '@instructure/ui-heading'
import {View} from '@instructure/ui-view'

import {useScope as createI18nScope} from '@canvas/i18n'

import FormContent from './FormContent'

const I18n = createI18nScope('post_assignment_grades_tray')

interface Section {
  id: string
  name: string
}

interface LayoutProps {
  sections: Section[]
  dismiss: () => void
  onPostClick: () => void
  postBySections: boolean
  postBySectionsChanged: (value: boolean) => void
  postType: string
  postTypeChanged: (value: string) => void
  postingGrades: boolean
  sectionSelectionChanged: (selected: boolean, sectionId: string) => void
  selectedSectionIds: string[]
  unpostedCount: number
  showSectionValidation?: boolean
}

export default function Layout({
  dismiss,
  onPostClick,
  postBySections,
  postBySectionsChanged,
  postType,
  postTypeChanged,
  postingGrades,
  sectionSelectionChanged,
  sections,
  selectedSectionIds,
  unpostedCount,
  showSectionValidation,
}: LayoutProps) {
  return (
    <>
      <FormFieldGroup
        description={
          <View as="div" margin="0" padding="0 medium">
            <Heading as="h3" level="h4">
              {I18n.t('Post Grades')}
            </Heading>
          </View>
        }
        label={I18n.t('Post Grades')}
      >
        <FormContent
          dismiss={dismiss}
          onPostClick={onPostClick}
          postBySections={postBySections}
          postBySectionsChanged={postBySectionsChanged}
          postType={postType}
          postTypeChanged={postTypeChanged}
          postingGrades={postingGrades}
          sectionSelectionChanged={sectionSelectionChanged}
          sections={sections}
          selectedSectionIds={selectedSectionIds}
          unpostedCount={unpostedCount}
          showSectionValidation={showSectionValidation}
        />
      </FormFieldGroup>
    </>
  )
}
