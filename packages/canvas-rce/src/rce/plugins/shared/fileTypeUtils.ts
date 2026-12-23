/*
 * Copyright (C) 2019 - present Instructure, Inc.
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

import {
  IconAudioLine,
  IconDocumentLine,
  IconMsExcelLine,
  IconMsPptLine,
  IconMsWordLine,
  IconPdfLine,
  IconVideoLine,
} from '@instructure/ui-icons'

type FileType = {
  'content-type'?: string
  content_type?: string
  contextId?: string
  contextType?: string
  embed?: {
    id: string
  }
  embedded_iframe_url?: string
  href?: string
  id?: string
  media_id?: string
  media_entry_id?: string
  mediaEntryId?: string
  type?: string
  url?: string
  uuid?: string
}

export function getIconFromType(type: string) {
  if (isVideo(type)) {
    return IconVideoLine
  } else if (isAudio(type)) {
    return IconAudioLine
  }
  switch (type) {
    case 'application/msword':
    case 'application/vnd.apple.pages':
    case 'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
      return IconMsWordLine
    case 'application/vnd.ms-powerpoint':
    case 'application/vnd.apple.keynote':
    case 'application/vnd.openxmlformats-officedocument.presentationml.presentation':
      return IconMsPptLine
    case 'application/pdf':
      return IconPdfLine
    case 'application/vnd.ms-excel':
    case 'application/vnd.apple.numbers':
    case 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet':
      return IconMsExcelLine
    default:
      return IconDocumentLine
  }
}

export function isImage(type: string) {
  return /^image/.test(type)
}

export function isAudioOrVideo(type: string) {
  return isVideo(type) || isAudio(type)
}

export function isVideo(type: string) {
  return /^video/.test(type)
}

export function isAudio(type: string) {
  return /^audio/.test(type)
}

export function isText(type: string) {
  return /^text/.test(type)
}

export function isIWork(filename: string) {
  return [/.pages$/i, /.key$/i, /.numbers$/i].some(regex => regex.test(filename))
}

export function getIWorkType(filename: string) {
  const tokens = filename.split('.')
  if (tokens.length <= 1) return ''
  const lastToken = tokens[tokens.length - 1].toLowerCase()
  switch (lastToken) {
    case 'pages':
      return 'application/vnd.apple.pages'
    case 'key':
      return 'application/vnd.apple.keynote'
    case 'numbers':
      return 'application/vnd.apple.numbers'
    default:
      return ''
  }
}

export function mediaPlayerURLFromFile(file: FileType, _canvasOrigin?: string) {
  const contentType = file['content-type'] || file.content_type || file.type
  if (!contentType || !isAudioOrVideo(contentType)) return undefined

  const attachmentId = file.id || file.embedded_iframe_url?.match(/\/media_attachments_iframe\/(\d+)/)?.[1]
  const type = isAudio(contentType) ? 'audio' : 'video'
  if (attachmentId && /^\d+$/.test(attachmentId)) {
    return `/media_attachments_iframe/${attachmentId}?type=${type}&embedded=true`
  }
  const mediaId = file.media_id || file.media_entry_id || file.embed?.id || file.mediaEntryId
  if (mediaId && /^[\w-]+$/.test(mediaId)) return `/media_objects_iframe/${mediaId}?type=${type}`
  return undefined
}
