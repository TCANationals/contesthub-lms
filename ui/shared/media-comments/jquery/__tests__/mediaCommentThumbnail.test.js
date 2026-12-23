/*
 * Copyright (C) 2014 - present Instructure, Inc.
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
import 'jquery-migrate'
import '../mediaCommentThumbnail'

const awhile = () => new Promise(resolve => setTimeout(resolve, 2))

describe('mediaCommentThumbnail', () => {
  let $fixtures

  beforeEach(() => {
    $fixtures = document.createElement('div')
    $fixtures.id = 'fixtures'
    document.body.appendChild($fixtures)

    const mediaComment = $(`
      <a
        id="media_comment_23"
        class="instructure_inline_media_comment video_comment"
        href="/media_objects/23"
        data-author="Tom"
        data-created_at="Oct 22 at 7:10pm"
      >
        this is a media comment
      </a>
    `)
    $('#fixtures').append(mediaComment)
  })

  afterEach(() => {
    document.body.removeChild($fixtures)
  })

  it('creates screenreader text describing media comment', async () => {
    $('.instructure_inline_media_comment', '#fixtures').mediaCommentThumbnail('normal')
    await awhile()
    const screenreaderText = document.querySelector(
      '.media_comment_thumbnail .screenreader-only',
    ).innerText
    expect(screenreaderText).toBe('Play media comment by Tom from Oct 22 at 7:10pm.')
  })

  it('creates generic screenreader text if no authoring info provided', async () => {
    $('#fixtures').html('')
    $('#fixtures').append(
      $(`
      <a
        id="media_comment_23"
        class="instructure_inline_media_comment video_comment"
        href="/media_objects/23"
      >
        this is a media comment
      </a>
    `),
    )
    $('.instructure_inline_media_comment', '#fixtures').mediaCommentThumbnail('normal')
    await awhile()
    const screenreaderText = document.querySelector(
      '.media_comment_thumbnail .screenreader-only',
    ).innerText
    expect(screenreaderText).toBe('Play media comment.')
  })
})
