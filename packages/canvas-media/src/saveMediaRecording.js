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

import axios from 'axios'
import FileSizeError from './shared/FileSizeError'

export const VIDEO_SIZE_OPTIONS = {height: '432px', width: '768px'}
const csrf = {
  xsrfCookieName: '_csrf_token',
  xsrfHeaderName: 'X-CSRF-Token',
  headers: {Accept: 'application/json+canvas-string-ids, application/json', 'X-Requested-With': 'XMLHttpRequest'},
}

export default async function saveMediaRecording(file, context, done, onProgress) {
  window.addEventListener('beforeunload', handleUnloadWhileUploading)
  let result
  try {
    const kind = context.contextType?.toLowerCase()
    const scope = ['course', 'group'].includes(kind)
      ? "/api/v1/" + kind + "s/" + encodeURIComponent(context.contextId)
      : '/api/v1/users/self'
    const type = file.type.split(';')[0].toLowerCase()
    const name = file.userEnteredTitle || file.name || 'recording.' + type.split('/')[1]
    if (!/^(audio|video)\//.test(type)) throw new TypeError('Expected audio or video')

    const {data: preflight} = await axios.post(scope + '/files', {
      name, size: file.size, content_type: type, on_duplicate: 'rename',
    }, csrf)
    const target = new URL(preflight.upload_url, window.location.origin)
    if (target.origin !== window.location.origin || target.pathname !== '/files_api') {
      throw new Error('Expected a local file upload endpoint')
    }
    const body = new FormData()
    for (const [key, value] of Object.entries(preflight.upload_params)) body.append(key, value)
    body.append(preflight.file_param, file.type === type ? file : file.slice(0, file.size, type), name)
    const {data: attachment} = await axios.post(target.pathname + target.search, body, {
      ...csrf,
      onUploadProgress: ({loaded, total}) => {
        if (total) onProgress?.(Math.round((loaded / total) * 100))
      },
    })
    if (!attachment.media_entry_id || !attachment.id) throw new Error('Missing media attachment')
    result = {
      uploadedFile: file,
      mediaObject: {
        embedded_iframe_url: '/media_attachments_iframe/' + attachment.id,
        media_object: {
          media_id: attachment.media_entry_id,
          media_type: attachment['content-type'].split('/')[0],
          attachment_id: attachment.id,
          context_type: kind,
          title: attachment.display_name,
        },
      },
    }
  } catch (error) {
    done(error, {uploadedFile: file})
    return
  } finally {
    window.removeEventListener('beforeunload', handleUnloadWhileUploading)
  }
  done(null, result)
}

/*
 * @media_object_id: id of the media_object we're assigning CC to
 * @subtitles: [{locale: string locale, file: JS File object}]
 * @maxBytes: The max bytes allowed for the caption file
 */
export async function saveClosedCaptions(media_object_id, subtitles, maxBytes) {
  const url = `/api/v1/media_objects/${encodeURIComponent(media_object_id)}/media_tracks`
  return executeSubtitlesRequests({subtitles, url, maxBytes})
}

/*
 * @attachmentId: id of the media attachment we're assigning CC to
 * @subtitles: [{locale: string locale, file: JS File object}]
 * @maxBytes: The max bytes allowed for the caption file
 */
export async function saveClosedCaptionsForAttachment(
  attachmentId,
  subtitles,
  maxBytes,
) {
  // read all the subtitle files' contents
  const url = `/api/v1/media_attachments/${encodeURIComponent(attachmentId)}/media_tracks`
  return executeSubtitlesRequests({subtitles, url, maxBytes})
}

function handleUnloadWhileUploading(e) {
  e.preventDefault()
  e.returnValue = ''
}

function subtitleToPromise(subtitle, maxBytes) {
  if (subtitle.isNew) {
    return new Promise((resolve, reject) => {
      if (maxBytes && subtitle.file.size > maxBytes) {
        return reject(new FileSizeError({maxBytes, actualBytes: subtitle.file.size}))
      }

      const reader = new FileReader()
      reader.onload = function (e) {
        resolve({locale: subtitle.locale, content: e.target.result})
      }
      reader.onerror = function (e) {
        e.target.abort()
        reject(e.target.error || e)
      }
      reader.readAsText(subtitle.file)
    })
  } else {
    return Promise.resolve({locale: subtitle.locale})
  }
}

async function executeSubtitlesRequests({url, subtitles, maxBytes}) {
  const tracks = await Promise.all(subtitles.map(track => subtitleToPromise(track, maxBytes)))
  return axios.put(url, tracks, csrf)
}
