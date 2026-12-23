/*
 * Copyright (C) 2025 - present Instructure, Inc.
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

import {render, screen, fireEvent} from '@testing-library/react'
import {TraditionalViewCriterionRating} from '../TraditionalViewCriterionRating'
import type {RubricRating} from '../../types/rubric'

describe('TraditionalViewCriterionRating', () => {
  const defaultRating: RubricRating = {
    id: 'rating-1',
    description: 'Excellent',
    longDescription: 'Outstanding work',
    points: 10,
  }

  const defaultProps = {
    criterionId: 'criterion-1',
    hidePoints: false,
    index: 0,
    isHovered: false,
    isLastRating: false,
    isPreviewMode: false,
    isSelected: false,
    isSelfAssessmentSelected: false,
    rating: defaultRating,
    ratingCellMinWidth: '150px',
    elementRef: vi.fn(),
    onClickRating: vi.fn(),
    setHoveredRatingIndex: vi.fn(),
  }

  afterEach(() => {
    vi.clearAllMocks()
  })

  describe('rendering', () => {
    it('should render rating description', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} />)
      expect(screen.getByText('Excellent')).toBeInTheDocument()
    })

    it('should render rating long description', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} />)
      expect(screen.getByText('Outstanding work')).toBeInTheDocument()
    })

    it('should render rating points', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} />)
      expect(
        screen.getByTestId('traditional-criterion-criterion-1-ratings-0-points'),
      ).toHaveTextContent('10 pts')
    })

    it('should hide points when hidePoints is true', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} hidePoints={true} />)
      expect(
        screen.getByTestId('traditional-criterion-criterion-1-ratings-0-points'),
      ).toHaveTextContent('')
    })

    it('should render with button testid', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} />)
      expect(screen.getByTestId('traditional-criterion-criterion-1-ratings-0')).toBeInTheDocument()
    })
  })

  describe('points display', () => {
    it('should display points range when min is provided', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} min={5} />)
      expect(
        screen.getByTestId('traditional-criterion-criterion-1-ratings-0-points'),
      ).toHaveTextContent('10 to >5 pts')
    })

    it('should display single point value when min is not provided', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} />)
      expect(
        screen.getByTestId('traditional-criterion-criterion-1-ratings-0-points'),
      ).toHaveTextContent('10 pts')
    })
  })

  describe('selection indicator', () => {
    it('should show selection triangle when isSelected is true', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} isSelected={true} />)
      expect(
        screen.getByTestId('traditional-criterion-criterion-1-ratings-0-selected'),
      ).toBeInTheDocument()
    })

    it('should not show selection triangle when isSelected is false', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} />)
      expect(
        screen.queryByTestId('traditional-criterion-criterion-1-ratings-0-selected'),
      ).not.toBeInTheDocument()
    })

    it('should show dashed border when isSelfAssessmentSelected is true', () => {
      const {container} = render(
        <TraditionalViewCriterionRating {...defaultProps} isSelfAssessmentSelected={true} />,
      )
      const dashedBorder = container.querySelector('[style*="border: 2px dashed"]')
      expect(dashedBorder).toBeInTheDocument()
    })
  })

  describe('preview mode', () => {
    it('should disable button when isPreviewMode is true', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} isPreviewMode={true} />)
      const button = screen.getByTestId('traditional-criterion-criterion-1-ratings-0')
      expect(button).toBeDisabled()
    })

    it('should enable button when isPreviewMode is false', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} isPreviewMode={false} />)
      const button = screen.getByTestId('traditional-criterion-criterion-1-ratings-0')
      expect(button).not.toBeDisabled()
    })

    it('should not set hover index when hovering in preview mode', () => {
      const setHoveredRatingIndex = vi.fn()
      render(
        <TraditionalViewCriterionRating
          {...defaultProps}
          isPreviewMode={true}
          setHoveredRatingIndex={setHoveredRatingIndex}
        />,
      )
      const button = screen.getByTestId('traditional-criterion-criterion-1-ratings-0')
      fireEvent.mouseOver(button)
      expect(setHoveredRatingIndex).toHaveBeenCalledWith(-1)
    })
  })

  describe('interactions', () => {
    it('should call onClickRating when button is clicked', () => {
      const onClickRating = vi.fn()
      render(<TraditionalViewCriterionRating {...defaultProps} onClickRating={onClickRating} />)
      const button = screen.getByTestId('traditional-criterion-criterion-1-ratings-0')
      fireEvent.click(button)
      expect(onClickRating).toHaveBeenCalledWith('rating-1')
    })

    it('should call setHoveredRatingIndex on mouse over', () => {
      const setHoveredRatingIndex = vi.fn()
      render(
        <TraditionalViewCriterionRating
          {...defaultProps}
          setHoveredRatingIndex={setHoveredRatingIndex}
        />,
      )
      const button = screen.getByTestId('traditional-criterion-criterion-1-ratings-0')
      fireEvent.mouseOver(button)
      expect(setHoveredRatingIndex).toHaveBeenCalledWith(0)
    })

    it('should call setHoveredRatingIndex with undefined on mouse out', () => {
      const setHoveredRatingIndex = vi.fn()
      render(
        <TraditionalViewCriterionRating
          {...defaultProps}
          setHoveredRatingIndex={setHoveredRatingIndex}
        />,
      )
      const button = screen.getByTestId('traditional-criterion-criterion-1-ratings-0')
      fireEvent.mouseOut(button)
      expect(setHoveredRatingIndex).toHaveBeenCalledWith(undefined)
    })

    it('should call elementRef with element', () => {
      const elementRef = vi.fn()
      render(<TraditionalViewCriterionRating {...defaultProps} elementRef={elementRef} />)
      expect(elementRef).toHaveBeenCalled()
    })
  })

  describe('screen reader content', () => {
    it('should announce when rating is selected', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} isSelected={true} />)
      expect(screen.getByText('Selected')).toBeInTheDocument()
    })

    it('should announce when rating is self-assessment selected', () => {
      render(<TraditionalViewCriterionRating {...defaultProps} isSelfAssessmentSelected={true} />)
      expect(screen.getByText('Self Assessment')).toBeInTheDocument()
    })

    it('should announce both when both selected', () => {
      render(
        <TraditionalViewCriterionRating
          {...defaultProps}
          isSelected={true}
          isSelfAssessmentSelected={true}
        />,
      )
      expect(screen.getByText('Selected and Self Assessment')).toBeInTheDocument()
    })
  })
})
