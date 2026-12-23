//
// Copyright (C) 2014 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.

import $ from 'jquery'
import '@canvas/media-comments'
import LocalMediaPlayer from '@canvas/media-comments/LocalMediaPlayer'
import React from 'react'
import {render} from '@canvas/react'

$(document).ready(() => {
  function renderLocalMediaPlayer(domId, media_id) {
    render(
      React.createElement(LocalMediaPlayer, {
        media_id: media_id,
        explicitSize: {width: 480, height: 300},
      }),
      document.getElementById(domId),
    )
  }

  $('.play_media_recording_link').click(function (event) {
    event.preventDefault()
    const id = $('.media_comment_id:first').text()

    const domId = 'box_content'
    renderLocalMediaPlayer(domId, id)

    $(this).remove()
  })

  $('.play_media_recording_link').mediaCommentThumbnail()
})
