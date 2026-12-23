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

import React from 'react'
import {useScope as createI18nScope} from '@canvas/i18n'

const I18n = createI18nScope('media_player')

type Props = {
  attachment_id?: string | number
  media_id?: string | number
  explicitSize?: {width: number | string; height: number | string}
}

export default function LocalMediaPlayer({attachment_id, media_id, explicitSize}: Props) {
  const id = String(attachment_id || media_id || '')
  if (!(attachment_id ? /^\d+$/ : /^[\w-]+$/).test(id)) return null

  const path = attachment_id ? '/media_attachments_iframe/' : '/media_objects_iframe/'
  return (
    <iframe
      title={I18n.t('Media playback')}
      src={path + id}
      allowFullScreen
      style={{border: 0, width: '100%', height: 300, ...explicitSize, maxWidth: '100%'}}
    />
  )
}
