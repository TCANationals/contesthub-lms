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
import {arrayOf, bool, func} from 'prop-types'
import {CanvasSelect} from '@canvas/instui-bindings'
import {fillAssessment} from '@canvas/rubrics/react/helpers'
import {useScope as createI18nScope} from '@canvas/i18n'
import {Rubric} from '@canvas/assignments/graphql/student/Rubric'
import {RubricAssessment} from '@canvas/assignments/graphql/student/RubricAssessment'
import {RubricAssociation} from '@canvas/assignments/graphql/student/RubricAssociation'
import RubricComponent from '@canvas/rubrics/react/Rubric'
import {Text} from '@instructure/ui-text'
import {ToggleDetails} from '@instructure/ui-toggle-details'
import {View} from '@instructure/ui-view'
import useStore from './stores/index'
import {TraditionalView} from '@canvas/rubrics/react/RubricAssessment'

const I18n = createI18nScope('assignments_2')

export default function RubricTab(props) {
  const displayedAssessment = useStore(state => state.displayedAssessment)

  const rubricAssessments =
    props.assessments?.filter(x => x.assessment_type !== 'self_assessment') ?? []

  const findAssessmentById = id => {
    return rubricAssessments.find(assessment => assessment._id === id)
  }

  const assessmentSelectorChanged = assessmentId => {
    const assessment = findAssessmentById(assessmentId)
    const filledAssessment = fillAssessment(props.rubric, assessment || {})
    useStore.setState({displayedAssessment: filledAssessment})
  }

  const rubricAssessmentData = (displayedAssessment?.data ?? []).map(data => {
    const points = data.points
    return {
      ...data,
      criterionId: data.criterion_id,
      points: typeof points === 'number' ? points : points.value,
    }
  })

  const enhancedRubricsEnabled = ENV.enhanced_rubrics_enabled
  const hidePoints = props.rubricAssociation?.hide_points

  const renderRubricPreview = () => {
    if (!props.rubric) {
      return null
    }

    const rubricCriteria = (props.rubric.criteria ?? []).map(criterion => {
      return {
        ...criterion,
        longDescription: criterion.long_description,
        criterionUseRange: criterion.criterion_use_range,
        ignoreForScoring: criterion.ignore_for_scoring,
        ratings: criterion.ratings.map(rating => {
          return {
            ...rating,
            longDescription: rating.long_description,
            points: rating.points,
            criterionId: criterion.id,
          }
        }),
      }
    })

    return enhancedRubricsEnabled ? (
      <TraditionalView
        criteria={rubricCriteria}
        hidePoints={hidePoints}
        isPreviewMode={true}
        isFreeFormCriterionComments={props.rubric.free_form_criterion_comments}
        onUpdateAssessmentData={() => {}}
        ratingOrder={props.rubric.ratingOrder}
        rubricTitle={props.rubric.title}
        rubricAssessmentData={rubricAssessmentData}
      />
    ) : (
      <RubricComponent
        rubric={props.rubric}
        rubricAssessment={displayedAssessment}
        rubricAssociation={props.rubricAssociation}
      />
    )
  }

  return (
    <div data-testid="rubric-tab">
      <View as="div" margin="none none medium" maxWidth="100%" data-testid="rubric-content-wrapper">
        <ToggleDetails
          defaultExpanded={true}
          fluidWidth={true}
          data-testid="fill-out-rubric-toggle"
          summary={<Text weight="bold">{I18n.t('View Rubric')}</Text>}
        >
          {!!rubricAssessments.length && (
            <div style={{marginBottom: '22px', width: '325px'}}>
              <CanvasSelect
                label={I18n.t('Select Grader')}
                value={displayedAssessment?._id}
                data-testid="select-grader-dropdown"
                onChange={(e, optionValue) => assessmentSelectorChanged(optionValue)}
              >
                {rubricAssessments.map((assessment, index) => (
                  <CanvasSelect.Option
                    key={assessment._id}
                    value={assessment._id}
                    id={assessment._id}
                  >
                    {I18n.t('Anonymous %{number}', {number: index + 1})}
                  </CanvasSelect.Option>
                ))}
              </CanvasSelect>
            </div>
          )}
          <View as="div" maxWidth="100%" overflowX="scroll" data-testid="rubric-preview">
            {renderRubricPreview()}
          </View>
        </ToggleDetails>
      </View>
    </div>
  )
}

RubricTab.propTypes = {
  assessments: arrayOf(RubricAssessment.shape),
  rubric: Rubric.shape,
  rubricAssociation: RubricAssociation.shape,
  rubricExpanded: bool,
  toggleRubricExpanded: func,
}
