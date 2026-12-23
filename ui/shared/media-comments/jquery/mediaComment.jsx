//
// Copyright (C) 2011 - present Instructure, Inc.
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
import 'jqueryui/dialog'
import {render} from '@canvas/react'
import {useScope as createI18nScope} from '@canvas/i18n'
import {showFlashError} from '@canvas/alerts'
import LocalMediaPlayer from '../LocalMediaPlayer'

const I18n = createI18nScope('jquery_media_comments')

async function createRecording(callback, onClose) {
  const [{default: UploadMedia}, translations] = await Promise.all([
    import('@instructure/canvas-media'),
    import('@canvas/upload-media-translations'),
  ])
  const container = document.body.appendChild(document.createElement('div'))
  const root = render(
    <UploadMedia
      open={true}
      tabs={{record: true, upload: true}}
      userLocale={ENV.LOCALE}
      uploadMediaTranslations={translations}
      liveRegion={() => document.getElementById('flash_screenreader_holder')}
      rcsConfig={{contextType: 'user', contextId: ENV.current_user_id}}
      onUploadComplete={(error, data) => {
        if (error) return showFlashError(I18n.t('Media upload failed'))(error)
        const {media_id, media_type, title} = data.mediaObject.media_object
        callback(media_id, media_type, title)
      }}
      onDismiss={() => {
        root.unmount()
        container.remove()
        onClose?.()
      }}
    />,
    container,
  )
}

$.fn.mediaComment = function (action, id, type, opener, attachmentId) {
  if (action === 'create') return createRecording(type, opener)
  const player = <LocalMediaPlayer media_id={id} attachment_id={attachmentId} />
  if (action === 'show_inline') {
    return this.each(function () {
      render(player, this)
    })
  }
  const dialog = $('<div>').appendTo(document.body)
  const root = render(player, dialog[0])
  dialog.dialog({
    title: I18n.t('Play Media Comment'),
    modal: true,
    width: 550,
    close() {
      root.unmount()
      dialog.remove()
      opener?.focus()
    },
  })
}