/*
 * Copyright (C) 2013 - present Instructure, Inc.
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

import $ from 'jquery'
import ready from '@instructure/ready'
import {render} from '@canvas/react'
import LocalMediaPlayer from '@canvas/media-comments/LocalMediaPlayer'

type MediaPlayerAttributes = {
  attachment_id: string
}

ready(() => {
  function renderLocalMediaPlayer(domId: string, data: MediaPlayerAttributes) {
    $(`#${domId}`).css({
      color: 'unset',
    })
    render(
      <LocalMediaPlayer
        attachment_id={data.attachment_id}
        explicitSize={{width: 550, height: 400}}
      />,
      document.getElementById(domId)!,
    )
  }

  const domId = 'media_preview'
  const $preview = $(`#${domId}`)
  const data = $preview.data() as MediaPlayerAttributes

  renderLocalMediaPlayer(domId, data)

  if ((ENV as any)?.NEW_FILES_PREVIEW) {
    $preview.css({
      margin: '0',
      padding: '0',
      position: 'absolute',
      top: '50%',
      left: '50%',
      '-webkit-transform': 'translate(-50%, -50%)',
      transform: 'translate(-50%, -50%)',
    })
  }
})
