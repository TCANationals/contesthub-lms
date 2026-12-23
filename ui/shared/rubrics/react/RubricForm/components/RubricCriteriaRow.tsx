/*
 * Copyright (C) 2023 - present Instructure, Inc.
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

import {useCallback, useRef, useEffect} from 'react'
import {useScope as createI18nScope} from '@canvas/i18n'
import type {RubricCriterion} from '@canvas/rubrics/react/types/rubric'
import {possibleString} from '@canvas/rubrics/react/Points'
import {formatLongDescriptionHTML} from '@canvas/rubrics/react/utils'
import classnames from 'classnames'
import {Flex} from '@instructure/ui-flex'
import {Text} from '@instructure/ui-text'
import {View} from '@instructure/ui-view'
import {Pill} from '@instructure/ui-pill'
import {IconDragHandleLine} from '@instructure/ui-icons'
import {EditCriterionButton} from './EditCriterionButton'
import {DeleteCriterionButton} from './DeleteCriterionButton'
import {DuplicateCriterionButton} from './DuplicateCriterionButton'
import {Draggable} from 'react-beautiful-dnd'
import '../drag-and-drop/styles.css'
import {CriterionRowPopover} from './CriterionRowPopover'
import {RatingScaleAccordion} from './RatingScaleAccordion'
import {Heading} from '@instructure/ui-heading'

const I18n = createI18nScope('rubrics-criteria-row')

type RubricCriteriaRowProps = {
  criterion: RubricCriterion
  freeFormCriterionComments: boolean
  hidePoints: boolean
  isCompact: boolean
  isCompactRatings: boolean
  rowIndex: number
  onDeleteCriterion: () => void
  onDuplicateCriterion: () => void
  onEditCriterion: () => void
  handleMoveCriterion: (index: number, moveValue: number) => void
  criterionIndex: number
  isFirstCriterion: boolean
  isLastCriterion: boolean
  shouldFocus?: boolean
  onFocused?: () => void
}

export const RubricCriteriaRow = ({
  criterion,
  freeFormCriterionComments,
  hidePoints,
  isCompact,
  isCompactRatings,
  rowIndex,
  onDeleteCriterion,
  onDuplicateCriterion,
  onEditCriterion,
  handleMoveCriterion,
  criterionIndex,
  isFirstCriterion,
  isLastCriterion,
  shouldFocus = false,
  onFocused,
}: RubricCriteriaRowProps) => {
  const popoverRef = useRef<HTMLSpanElement>(null)

  const {description, longDescription, points, ignoreForScoring} = criterion

  const handleMoveUp = useCallback(() => {
    handleMoveCriterion(criterionIndex, -1)
  }, [handleMoveCriterion, criterionIndex])

  const handleMoveDown = useCallback(() => {
    handleMoveCriterion(criterionIndex, 1)
  }, [handleMoveCriterion, criterionIndex])

  // Focus the popover trigger button after a criterion is moved
  useEffect(() => {
    if (shouldFocus && popoverRef.current) {
      // Focus the button inside the span wrapper
      const button = popoverRef.current.querySelector('button')
      if (button) {
        button.focus()
        onFocused?.()
      }
    }
  }, [shouldFocus, onFocused])

  return (
    <Draggable draggableId={criterion.id || Date.now().toString()} index={rowIndex - 1}>
      {(provided, snapshot) => {
        return (
          <section
            ref={provided.innerRef}
            className={classnames('draggable', 'criterion-row', {
              dragging: snapshot.isDragging,
            })}
            {...provided.draggableProps}
            {...(isCompact ? provided.dragHandleProps : {})}
            data-testid="rubric-criteria-row"
          >
            {/* Row 1: Criterion details */}
            <Flex alignItems="start">
              {/* Drag handle */}
              {!isCompact && (
                <Flex.Item>
                  <View
                    className="criterion-cell criterion-cell--drag"
                    as="div"
                    role="button"
                    {...provided.dragHandleProps}
                    aria-label={I18n.t('Reorder %{criterionName} Criterion', {
                      criterionName: description,
                    })}
                    data-testid="rubric-criteria-row-drag-handle"
                  >
                    <IconDragHandleLine aria-hidden="true" />
                  </View>
                </Flex.Item>
              )}

              {/* Row index */}
              <Flex.Item>
                <View as="div" minWidth="2rem" className="criterion-cell">
                  <Text weight="bold" data-testid="rubric-criteria-row-index">
                    {rowIndex}.
                  </Text>
                </View>
              </Flex.Item>

              {/* Criterion description */}
              <Flex.Item shouldGrow shouldShrink>
                <View as="div" className="criterion-cell criterion-cell--description">
                  <View as="div" data-testid="rubric-criteria-row-description">
                    <Heading
                      margin="xxx-small 0 0 0"
                      level="h4"
                      data-testid="rubric-criteria-row-description-heading"
                    >
                      {description}
                    </Heading>
                  </View>
                  {ignoreForScoring && <Pill>{I18n.t('Reference only')}</Pill>}
                  <View as="div" data-testid="rubric-criteria-row-long-description">
                    <Text
                      dangerouslySetInnerHTML={{
                        __html: formatLongDescriptionHTML(longDescription ?? ''),
                      }}
                    />
                  </View>
                  {freeFormCriterionComments && (
                    <View
                      as="div"
                      margin="small 0 0 0"
                      data-testid="rubric-criteria-row-freeform-comment"
                    >
                      <Text>
                        {I18n.t(
                          'This area will be used by the assessor to leave comments related to this criterion.',
                        )}
                      </Text>
                    </View>
                  )}
                </View>
              </Flex.Item>

              {/* Points + actions */}
              <Flex.Item>
                <View as="div" className="criterion-cell criterion-cell--actions">
                  {!ignoreForScoring && !hidePoints && (
                    <Pill
                      color="info"
                      disabled={true}
                      themeOverride={{
                        background: 'rgb(3, 116, 181)',
                        infoColor: 'white',
                      }}
                    >
                      <Text data-testid="rubric-criteria-row-points" size="x-small">
                        {possibleString(points)}
                      </Text>
                    </Pill>
                  )}
                  <View as="span" margin={`0 0 0 ${isCompact ? 'x-small' : 'medium'}`}>
                    <CriterionRowPopover
                      ref={popoverRef}
                      isFirstIndex={isFirstCriterion}
                      isLastIndex={isLastCriterion}
                      onMoveUp={handleMoveUp}
                      onMoveDown={handleMoveDown}
                      {...(isCompact && {
                        onEditCriterion,
                        onDeleteCriterion,
                        onDuplicateCriterion,
                      })}
                    />
                  </View>
                  {!isCompact && (
                    <>
                      <View as="span" margin="0 0 0 medium">
                        <EditCriterionButton onClick={onEditCriterion} />
                      </View>
                      <View as="span" margin="0 0 0 medium">
                        <DeleteCriterionButton onClick={onDeleteCriterion} />
                      </View>
                      <View as="span" margin="0 0 0 medium">
                        <DuplicateCriterionButton onClick={onDuplicateCriterion} />
                      </View>
                    </>
                  )}
                </View>
              </Flex.Item>
            </Flex>

            {/* Row 2: Rating scale (only when not free-form comments) */}
            {!freeFormCriterionComments && !isCompactRatings && (
              <Flex alignItems="start">
                {!isCompact && (
                  <Flex.Item>
                    <View as="div" className="criterion-cell criterion-cell--drag" />
                  </Flex.Item>
                )}
                <Flex.Item>
                  <View as="div" minWidth="2rem" className="criterion-cell" />
                </Flex.Item>
                <Flex.Item shouldGrow shouldShrink>
                  <View as="div" className="criterion-cell criterion-cell--ratings">
                    <RatingScaleAccordion
                      hidePoints={hidePoints}
                      ratings={criterion.ratings}
                      criterionUseRange={criterion.criterionUseRange}
                    />
                  </View>
                </Flex.Item>
              </Flex>
            )}
          </section>
        )
      }}
    </Draggable>
  )
}
