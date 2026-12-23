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

import {AlertManager} from '@canvas/alerts'
import {ApolloProvider, createClient} from '@canvas/apollo-v3'
import {ErrorBoundary} from '@canvas/error-boundary'
import errorShipUrl from '@canvas/images/ErrorShip.svg'
import {GenericErrorPage} from '@canvas/generic-error-page'
import {reportError, canvasErrorPageTranslations} from '@canvas/error-page-utils'
import {QueryClientProvider} from '@tanstack/react-query'
import {queryClient} from '@canvas/query'
import React from 'react'
import {render} from '@canvas/react'
import StudentViewQuery from './components/StudentViewQuery'

const client = createClient()

export default function renderAssignmentsApp(env, elt) {
  render(
    <QueryClientProvider client={queryClient}>
      <ApolloProvider client={client}>
        <ErrorBoundary
          errorComponent={({error}) => (
            <GenericErrorPage
              imageUrl={errorShipUrl}
              onReportError={reportError}
              translations={canvasErrorPageTranslations}
              errorSubject={error.message}
              errorCategory="Assignments 2 Student Error Page"
              errorMessage={error.message}
              stack={error.stack}
            />
          )}
        >
          <AlertManager>
            <StudentViewQuery
              assignmentLid={ENV.ASSIGNMENT_ID.toString()}
              submissionID={ENV.SUBMISSION_ID?.toString()}
            />
          </AlertManager>
        </ErrorBoundary>
      </ApolloProvider>
    </QueryClientProvider>,
    elt,
  )
}
