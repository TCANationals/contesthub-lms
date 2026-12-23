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

import './jquery/index'
import React from 'react'
import {render} from '@canvas/react'
import ready from '@instructure/ready'
import {CreateDSRModal} from '@canvas/dsr'
import {Button} from '@instructure/ui-buttons'
import {IconExportLine} from '@instructure/ui-icons'
import TerminateSessions from '@canvas/terminate-sessions/react'

ready(() => {
  const permissions = ENV.PERMISSIONS

  if (permissions?.can_manage_dsr_requests) {
    const dsrModalContainer = document.getElementById('dsr-modal-mount-point')

    if (dsrModalContainer) {
      render(
        <CreateDSRModal
          accountId={ENV.ACCOUNT_ID}
          user={{
            id: ENV.USER_ID,
            name: ENV.CONTEXT_USER_DISPLAY_NAME,
          }}
          afterSave={() => {}}
        >
          <Button renderIcon={<IconExportLine />} display="block" textAlign="start">
            Export DSR Report
          </Button>
        </CreateDSRModal>,
        dsrModalContainer,
      )
    }
  }

  const terminateSessionsContainer = document.getElementById('terminate-sessions-mount-point')
  if (terminateSessionsContainer) {
    render(
      <TerminateSessions
        user={{
          id: ENV.USER_ID!,
          name: ENV.CONTEXT_USER_DISPLAY_NAME!,
        }}
      />,
      terminateSessionsContainer,
    )
  }
})
