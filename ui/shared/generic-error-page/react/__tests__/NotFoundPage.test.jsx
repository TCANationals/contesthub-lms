/*
 * Copyright (C) 2018 - present Instructure, Inc.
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
import {render} from '@testing-library/react'
import {NotFoundPage} from '../index'
import {canvasNotFoundTranslations} from '@canvas/error-page-utils'

describe('NotFoundPage', () => {
  it('renders the supplied artwork and localized message', () => {
    const {getByRole, getByText} = render(
      <NotFoundPage
        artwork={<img alt="Empty planet" />}
        title={canvasNotFoundTranslations.title()}
        description={canvasNotFoundTranslations.description()}
      />,
    )

    expect(getByRole('img', {name: 'Empty planet'})).toBeInTheDocument()
    expect(getByRole('heading', {name: 'Whoops... Looks like nothing is here!'})).toBeInTheDocument()
    expect(getByText("We couldn't find that page!")).toBeInTheDocument()
  })
})
